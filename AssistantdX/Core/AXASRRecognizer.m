#import "AXASRRecognizer.h"
#import "AXLog.h"
#import "AXModels.h"

#include <mach/mach_time.h>
#include <pthread.h>
#include <sys/sysctl.h>
#include <sys/time.h>

#include "axasr.h"
#include "pieces.h"
#include "vad.h"

#define AX_LOG(...) AXLogWrite(@"[AX/ASR] " __VA_ARGS__)

#define AX_ASR_RATE 16000
#define AX_ASR_MAX_SAMPLES (AX_ASR_RATE * 32)
#define AX_ASR_MAX_JOBS 256

enum { AXASRJobEarly, AXASRJobCut, AXASRJobForced };

static double AXASRNow(void)
{
    static double k;
    if (!k) {
        mach_timebase_info_data_t tb;
        mach_timebase_info(&tb);
        k = (double)tb.numer / tb.denom / 1e6;
    }

    return (double)mach_absolute_time() * k;
}

@interface AXASRUtterance : NSObject {
@public
    float* pcm;
    long n;
    axasr_vad vad;
    BOOL streaming;
    BOOL late;
    unsigned generation;
    BOOL clipped;
    long fed;
    long specAt;
    int jobs;
    int cancel[AX_ASR_MAX_JOBS];
    double startedAt;
    axasr_pieces_opts pieceOpts;
    volatile long pieceStart;
    volatile int cutsPending;
    volatile int dropped;
    long prevCandidate;
    int lastEarly;
    axasr_stream* stream;
    char* specText;
    long specDone;
    double specMs;
    axasr_pieces* pieces;
    int* specPath;
    int specFrames;
    long specStart;
}
@end

@implementation AXASRUtterance

- (instancetype)init
{
    if ((self = [super init])) {
        pcm = calloc(AX_ASR_MAX_SAMPLES, sizeof(float));
        axasr_vad_init(&vad);
        specAt = -1;
        specDone = -1;
        prevCandidate = -1;
        lastEarly = -1;
        axasr_pieces_defaults(&pieceOpts);
        startedAt = AXASRNow();
    }

    return self;
}

- (void)dealloc
{
    if (stream) {
        axasr_stream_free(stream);
    }

    free(specText);
    free(specPath);
    axasr_pieces_free(pieces);
    free(pcm);
    [super dealloc];
}

@end

@implementation AXASRRecognizer {
    pthread_mutex_t _lock;
    pthread_cond_t _loaded;
    axasr* _engine;
    NSString* _language;
    NSString* _enginePath;
    unsigned _generation;
    BOOL _loading;
    AXRecognizerLoadOutcome _outcome;
    dispatch_queue_t _work;
    void (^_handler)(NSString*, id);
    AXASRUtterance* _utt;
    BOOL _inFlight;
}

+ (instancetype)sharedInstance
{
    static AXASRRecognizer* shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        shared = [[AXASRRecognizer alloc] init];
    });
    return shared;
}

- (instancetype)init
{
    if ((self = [super init])) {
        pthread_mutex_init(&_lock, NULL);
        pthread_cond_init(&_loaded, NULL);
        _work = dispatch_queue_create("com.skyglow.assistantx.asr", DISPATCH_QUEUE_SERIAL);
        _outcome = AXRecognizerLoadOutcomeNeverAttempted;
    }

    return self;
}

static int AXASRCores(void)
{
    int n = 1;
    size_t len = sizeof n;
    if (sysctlbyname("hw.ncpu", &n, &len, NULL, 0) != 0 || n < 1) {
        n = 1;
    }

    return n;
}

static NSString* AXASRModelPath(NSString* language)
{
    const char* override = getenv("AXASR_MODEL");
    if (override && *override) {
        return @(override);
    }

    return AXModelPathForLanguage(language);
}

- (void)load:(NSString*)path language:(NSString*)language generation:(unsigned)generation
{
    AXRecognizerLoadOutcome outcome;
    axasr* engine = NULL;
    double t0 = AXASRNow();
    const char* override = getenv("AXASR_MODEL");
    if (!path) {
        AX_LOG(@"no speech model for %@", language);
        outcome = AXRecognizerLoadOutcomeNoModel;
    } else if (!(override && *override) && AXModelStateOfPath(path) != AXModelStateReady) {
        AX_LOG(@"%@ not used (unchecked or changed since its check)", path.lastPathComponent);
        outcome = AXRecognizerLoadOutcomeUnchecked;
    } else {
        const char* err = NULL;
        engine = axasr_open(path.fileSystemRepresentation, &err);
        if (!engine) {
            AX_LOG(@"can't load %@: %s", path, err ? err : "unknown error");
            outcome = AXRecognizerLoadOutcomeFailedInitError;
        } else {
            int threads = AXASRCores() >= 2 ? 2 : 1;
            axasr_set_threads(engine, threads);
            double touch = axasr_touch(engine);
            AX_LOG(@"loaded %@ for %@ (%.1f MB, %s, %d threads) in %.0f ms "
                   @"(%.0f ms reading it in)",
                   path.lastPathComponent, language, axasr_model_bytes(engine) / 1048576.0,
                   axasr_can_stream(engine) ? "streaming" : "whole utterance", threads, AXASRNow() - t0, touch);
            outcome = AXRecognizerLoadOutcomeLoaded;
        }
    }

    pthread_mutex_lock(&_lock);
    BOOL current = _generation == generation;
    if (current) {
        _engine = engine;
        _outcome = outcome;
        _loading = NO;
    }

    pthread_cond_broadcast(&_loaded);
    pthread_mutex_unlock(&_lock);
    if (!current && engine) {
        dispatch_async(_work, ^{
            axasr_close(engine);
        });
    }
}

- (unsigned)useLanguage:(NSString*)language
{
    NSString* path = AXASRModelPath(language);
    pthread_mutex_lock(&_lock);
    BOOL same = (path == _enginePath || [path isEqualToString:_enginePath]) &&
                (_engine || _loading || _outcome != AXRecognizerLoadOutcomeNeverAttempted);
    if (same && !_engine && !_loading) {
        same = NO;
    }

    axasr* old = NULL;
    if (!same) {
        old = _engine;
        _engine = NULL;
        [_enginePath release];
        _enginePath = [path copy];
        [_language release];
        _language = [language copy];
        _generation++;
        _outcome = AXRecognizerLoadOutcomeNeverAttempted;
        _loading = YES;
    }

    unsigned generation = _generation;
    pthread_mutex_unlock(&_lock);
    if (old) {
        dispatch_async(_work, ^{
            axasr_close(old);
        });
    }

    if (!same) {
        NSString *p = [[path copy] autorelease], *l = [[language copy] autorelease];
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
            @autoreleasepool {
                [self load:p language:l generation:generation];
            }
        });
    }

    return generation;
}

- (void)loadLanguage:(NSString*)language
{
    [self useLanguage:language];
}

- (axasr*)engineFor:(unsigned)generation waiting:(NSTimeInterval)timeout
{
    pthread_mutex_lock(&_lock);
    if (_loading && timeout > 0) {
        struct timespec deadline;
        struct timeval now;
        gettimeofday(&now, NULL);
        deadline.tv_sec = now.tv_sec + (time_t)timeout;
        deadline.tv_nsec = now.tv_usec * 1000;
        while (_loading && _generation == generation && pthread_cond_timedwait(&_loaded, &_lock, &deadline) == 0) {
        }
    }

    axasr* engine = _generation == generation ? _engine : NULL;
    pthread_mutex_unlock(&_lock);
    return engine;
}

- (BOOL)loadFailedFor:(unsigned)generation
{
    pthread_mutex_lock(&_lock);
    BOOL failed = _generation == generation && !_engine && !_loading &&
                  _outcome != AXRecognizerLoadOutcomeNeverAttempted && _outcome != AXRecognizerLoadOutcomeLoaded;
    pthread_mutex_unlock(&_lock);
    return failed;
}

- (AXRecognizerLoadOutcome)lastLoadOutcome
{
    pthread_mutex_lock(&_lock);
    AXRecognizerLoadOutcome outcome = _outcome;
    pthread_mutex_unlock(&_lock);
    return outcome;
}

- (void)setDeferredDecodeHandler:(void (^)(NSString*, id))handler
{
    void (^copy)(NSString*, id) = [handler copy];
    dispatch_async(_work, ^{
        [_handler release];
        _handler = copy;
    });
}

- (BOOL)deferredDecodeInFlight
{
    return _inFlight;
}

- (BOOL)startUtteranceInLanguage:(NSString*)language
{
    [self dropUtterance];
    _inFlight = NO;
    AXASRUtterance* u = [[AXASRUtterance alloc] init];
    if (!u->pcm) {
        [u release];
        return NO;
    }

    u->generation = [self useLanguage:language];
    axasr* engine = [self engineFor:u->generation waiting:0];
    if (!engine) {
        u->late = YES;
    } else {
        u->streaming = axasr_can_stream(engine);
    }

    _utt = u;
    if (!u->late) {
        BOOL streaming = u->streaming;
        dispatch_async(_work, ^{
            @autoreleasepool {
                double ms = axasr_touch(engine);
                if (ms > 400) {
                    AX_LOG(@"model paged back in (%.0f ms)", ms);
                }

                if (streaming) {
                    u->stream = axasr_stream_begin(engine);
                }
            }
        });
    }

    return YES;
}

- (void)processSamples:(const int16_t*)samples count:(NSUInteger)count
{
    AXASRUtterance* u = _utt;
    if (!u || count == 0) {
        return;
    }

    long room = AX_ASR_MAX_SAMPLES - u->n;
    if ((long)count > room) {
        if (!u->clipped) {
            AX_LOG(@"utterance truncated at the buffer size");
        }

        u->clipped = YES;
        count = room > 0 ? (NSUInteger)room : 0;
        if (count == 0) {
            return;
        }
    }

    float* dst = u->pcm + u->n;
    for (NSUInteger i = 0; i < count; i++) {
        dst[i] = samples[i] / 32768.0f;
    }
    u->n += (long)count;

    int changed = axasr_vad_feed(&u->vad, dst, (int)count);
    long candidate = u->vad.candidate;
    if (u->streaming) {
        long upto = candidate >= 0 ? candidate : u->n;
        if (upto > u->fed) {
            long from = u->fed;
            u->fed = upto;
            dispatch_async(_work, ^{
                if (u->stream) {
                    axasr_stream_feed(u->stream, u->pcm + from, (int)(upto - from));
                }
            });
        }

        if (changed && candidate >= 0) {
            u->specAt = candidate;
            dispatch_async(_work, ^{
                if (!u->stream) {
                    return;
                }

                double t0 = AXASRNow();
                char* text = axasr_stream_peek(u->stream, NULL);
                free(u->specText);
                u->specText = text;
                u->specDone = candidate;
                u->specMs = AXASRNow() - t0;
            });
        }

        return;
    }

    if (changed) {
        long prev = u->prevCandidate;
        u->prevCandidate = candidate;
        if (candidate >= 0) {
            u->specAt = candidate;
            [self queueJob:AXASRJobEarly end:candidate for:u];
        } else {
            u->specAt = -1;
            if (prev >= 0 && prev - u->pieceStart >= (long)u->pieceOpts.min_piece_ms * 16) {
                __sync_fetch_and_add(&u->cutsPending, 1);
                [self queueJob:AXASRJobCut end:prev for:u];
            } else if (u->lastEarly >= 0) {
                u->cancel[u->lastEarly] = 1;
            }
        }
    }

    if (candidate < 0 && u->cutsPending == 0 && u->n - u->pieceStart >= (long)u->pieceOpts.window_ms * 16) {
        __sync_fetch_and_add(&u->cutsPending, 1);
        [self queueJob:AXASRJobForced end:u->n for:u];
    }
}

- (void)queueJob:(int)kind end:(long)end for:(AXASRUtterance *)u
{
    BOOL cut = kind != AXASRJobEarly;
    if (u->jobs >= AX_ASR_MAX_JOBS) {
        if (cut) {
            __sync_fetch_and_sub(&u->cutsPending, 1);
        }

        return;
    }

    int job = u->jobs++;
    if (!cut) {
        u->lastEarly = job;
    }

    BOOL late = u->late;
    dispatch_async(_work, ^{
        @autoreleasepool {
            axasr* engine =
                (u->dropped || u->cancel[job]) ? NULL : [self engineFor:u->generation waiting:late ? 60.0 : 0];
            if (!engine || u->dropped || u->cancel[job]) {
                if (cut) {
                    __sync_fetch_and_sub(&u->cutsPending, 1);
                }

                return;
            }

            if (!u->pieces) {
                u->pieces = axasr_pieces_new(engine, &u->pieceOpts);
            }

            long start = axasr_pieces_start(u->pieces);
            int *path = NULL, frames = 0;
            double t0 = AXASRNow();
            if (kind == AXASRJobCut && u->specPath && u->specDone == end && u->specStart == start) {
                path = u->specPath;
                frames = u->specFrames;
                u->specPath = NULL;
            } else if (end > start) {
                frames = axasr_transcribe_path(engine, u->pcm + start, (int)(end - start), NULL,
                                               cut ? NULL : &u->cancel[job], &path);
            }

            if (frames < 0) {
                return;
            }

            if (kind == AXASRJobEarly) {
                free(u->specPath);
                u->specPath = path;
                u->specFrames = frames;
                u->specStart = start;
                u->specDone = end;
                u->specMs = AXASRNow() - t0;
                return;
            }

            long next = axasr_pieces_cut(u->pieces, end, path, frames, kind == AXASRJobForced);
            free(path);
            u->pieceStart = next;
            __sync_fetch_and_sub(&u->cutsPending, 1);
        }
    });
}

static NSString* AXASRText(char* text)
{
    if (!text) {
        return nil;
    }

    NSString* s = [[[NSString alloc] initWithUTF8String:text] autorelease];
    free(text);
    s = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return s.length > 0 ? s : nil;
}

- (NSString*)endUtteranceWithContext:(id)context
{
    AXASRUtterance* u = _utt;
    _utt = nil;
    _inFlight = NO;
    if (!u) {
        return nil;
    }

    if (!context) {
        [self finishDropping:u];
        [u release];
        return nil;
    }

    if (u->late && [self loadFailedFor:u->generation]) {
        [u release];
        return nil;
    }

    long n = u->n, candidate = u->vad.candidate;
    BOOL early = candidate >= 0 && candidate == u->specAt;
    double endedAt = AXASRNow();
    id ctx = context;
    _inFlight = YES;
    dispatch_async(_work, ^{
        @autoreleasepool {
            axasr* engine = [self engineFor:u->generation waiting:u->late ? 60.0 : 0];
            char* text = NULL;
            NSString* how;
            double t0 = AXASRNow();
            if (!engine) {
                how = @"no model";
            } else if (u->streaming && early && u->specDone == candidate) {
                text = u->specText;
                u->specText = NULL;
                how =
                    [NSString stringWithFormat:@"peek at %.2f s (%.0f ms)", candidate / (double)AX_ASR_RATE, u->specMs];
            } else if (!u->streaming) {
                if (!u->pieces) {
                    u->pieces = axasr_pieces_new(engine, &u->pieceOpts);
                }

                long start = axasr_pieces_start(u->pieces);
                int cuts = axasr_pieces_cuts(u->pieces);
                if (early && u->specPath && u->specDone == candidate && u->specStart == start) {
                    text = axasr_pieces_finish(u->pieces, u->specPath, u->specFrames);
                    how = [NSString stringWithFormat:@"early decode at %.2f s (%.0f ms)",
                                                     candidate / (double)AX_ASR_RATE, u->specMs];
                } else {
                    int* path = NULL;
                    int frames =
                        n > start ? axasr_transcribe_path(engine, u->pcm + start, (int)(n - start), NULL, NULL, &path)
                                  : 0;
                    text = axasr_pieces_finish(u->pieces, path, frames > 0 ? frames : 0);
                    free(path);
                    how = start > 0 ? @"last piece"
                          : u->late ? @"whole utterance, after the model loaded"
                                    : @"whole utterance";
                }

                if (cuts > 0) {
                    how = [how stringByAppendingFormat:@"; %d cut%s, the last at %.2f s", cuts, cuts == 1 ? "" : "s",
                                                       start / (double)AX_ASR_RATE];
                }
            } else if (u->streaming && u->stream) {
                if (n > u->fed) {
                    axasr_stream_feed(u->stream, u->pcm + u->fed, (int)(n - u->fed));
                }

                text = axasr_stream_finish(u->stream, NULL);
                u->stream = NULL;
                how = @"stream finished";
            } else {
                text = axasr_transcribe(engine, u->pcm, (int)n, NULL);
                how = u->late ? @"whole utterance, after the model loaded" : @"whole utterance";
            }

            if (u->stream) {
                axasr_stream_free(u->stream);
                u->stream = NULL;
            }

            NSString* hyp = AXASRText(text);
            double now = AXASRNow();
            AX_LOG(@"%.2f s of audio, answer %.0f ms after the end of speech "
                   @"(%@, %.0f ms local, %d VAD candidates, %d dropped)",
                   n / (double)AX_ASR_RATE, now - endedAt, how, now - t0, u->vad.candidates, u->vad.dropped);
            void (^handler)(NSString*, id) = _handler;
            if (handler) {
                handler(hyp, ctx);
            }

            [u release];
        }
    });
    return nil;
}

- (void)finishDropping:(AXASRUtterance*)u
{
    u->dropped = 1;
    for (int i = 0; i < u->jobs; i++) {
        u->cancel[i] = 1;
    }
    [u retain];
    dispatch_async(_work, ^{
        if (u->stream) {
            axasr_stream_free(u->stream);
            u->stream = NULL;
        }

        [u release];
    });
}

- (void)dropUtterance
{
    AXASRUtterance* u = _utt;
    if (!u) {
        return;
    }

    _utt = nil;
    [self finishDropping:u];
    [u release];
}

@end
