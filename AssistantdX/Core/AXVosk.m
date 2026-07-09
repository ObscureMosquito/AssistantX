#import "AXVosk.h"
#import "../Plugin/AXGrammarComposer.h"
#import <vosk_api.h>
#import <pthread.h>

#define AX_LOG(...) NSLog(@"[AX/Vosk] " __VA_ARGS__)

#define AX_VOSK_MODEL_DIR \
    @"/Library/Application Support/AssistantX/vosk-model"

// Cap the cold-init buffer at ~10 s of 16 kHz mono int16 to bound growth.
#define AX_PENDING_BUFFER_MAX_SAMPLES (16000 * 10)

/* Pull "text" out of vosk's final-result JSON. The value is a flat string
 * with backslash escapes; no JSON library needed. */
static void AXVoskExtractText(const char *json, char *out, size_t cap)
{
    out[0] = 0;
    if (!json) return;
    const char *k = strstr(json, "\"text\"");
    if (!k) return;
    const char *q = strchr(k + 6, '"');
    if (!q) return;
    q++;
    size_t o = 0;
    while (*q && *q != '"' && o + 1 < cap) {
        if (*q == '\\' && q[1]) q++;
        out[o++] = *q++;
    }
    out[o] = 0;
}

/* Grammar decodes emit "[unk]" (as "unk") for out-of-grammar stretches.
 * Intents pattern-match plain text, so strip unk tokens; a hyp that was
 * ONLY unk collapses to nil = "didn't catch that". */
static NSString *AXVoskCleanHypothesis(NSString *hyp)
{
    if (hyp.length == 0) return nil;
    NSArray *words = [hyp componentsSeparatedByCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:words.count];
    for (NSString *w in words) {
        if (w.length == 0) continue;
        if ([w isEqualToString:@"unk"] || [w isEqualToString:@"[unk]"]) continue;
        [kept addObject:w];
    }
    if (kept.count == 0) return nil;
    NSString *joined = [kept componentsJoinedByString:@" "];
    if (![joined isEqualToString:hyp]) {
        AX_LOG(@"cleaned hyp: \"%@\" -> \"%@\"", hyp, joined);
    }
    return joined;
}

@implementation AXVosk {
    VoskModel               *_model;
    VoskRecognizer          *_rec;
    pthread_mutex_t          _lock;
    pthread_cond_t           _loadedCond;
    BOOL                     _loaded;
    BOOL                     _loading;
    BOOL                     _uttActive;
    BOOL                     _deferredDecodeInFlight;
    AXRecognizerLoadOutcome  _lastLoadOutcome;
    NSMutableData           *_pendingAudio;
    void                   (^_deferredDecodeHandler)(NSString *);
}

+ (instancetype)sharedInstance {
    static AXVosk *instance = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[AXVosk alloc] init]; });
    return instance;
}

- (instancetype)init {
    if ((self = [super init])) {
        pthread_mutex_init(&_lock, NULL);
        pthread_cond_init(&_loadedCond, NULL);
        _pendingAudio = [[NSMutableData alloc] init];
    }
    return self;
}

- (void)setDeferredDecodeHandler:(void (^)(NSString *))handler {
    pthread_mutex_lock(&_lock);
    void (^old)(NSString *) = _deferredDecodeHandler;
    _deferredDecodeHandler = [handler copy];
    pthread_mutex_unlock(&_lock);
    [old release];
}

- (BOOL)deferredDecodeInFlight {
    pthread_mutex_lock(&_lock);
    BOOL v = _deferredDecodeInFlight;
    pthread_mutex_unlock(&_lock);
    return v;
}

- (AXRecognizerLoadOutcome)lastLoadOutcome {
    pthread_mutex_lock(&_lock);
    AXRecognizerLoadOutcome v = _lastLoadOutcome;
    pthread_mutex_unlock(&_lock);
    return v;
}

/* Called with _lock held; drops it around the slow load. */
- (BOOL)_ensureLoadedLocked {
    if (_loaded) return YES;
    if (_loading) {
        while (_loading) {
            pthread_cond_wait(&_loadedCond, &_lock);
        }
        return _loaded;
    }
    _loading = YES;

    NSString *modelDir = AX_VOSK_MODEL_DIR;
    NSString *grammarPath = [AXGrammarComposer activeGrammarPath];
    NSFileManager *fm = [NSFileManager defaultManager];

    if (![fm fileExistsAtPath:modelDir]) {
        AX_LOG(@"vosk model missing at %@", modelDir);
        _lastLoadOutcome = AXRecognizerLoadOutcomeFailedFilesMissing;
        _loading = NO;
        pthread_cond_broadcast(&_loadedCond);
        return NO;
    }
    NSString *grammar = grammarPath
        ? [NSString stringWithContentsOfFile:grammarPath
                                    encoding:NSUTF8StringEncoding
                                       error:NULL]
        : nil;
    if (grammar.length == 0) {
        AX_LOG(@"no composed grammar (no enabled plugins?); cannot load");
        _lastLoadOutcome = AXRecognizerLoadOutcomeFailedFilesMissing;
        _loading = NO;
        pthread_cond_broadcast(&_loadedCond);
        return NO;
    }

    pthread_mutex_unlock(&_lock);
    NSDate *t0 = [NSDate date];
    vosk_set_log_level(-1);
    VoskModel *model = vosk_model_new([modelDir fileSystemRepresentation]);
    VoskRecognizer *rec = NULL;
    if (model) {
        rec = vosk_recognizer_new_grm(model, 16000.0f, [grammar UTF8String]);
        if (!rec) {
            vosk_model_free(model);
            model = NULL;
        }
    }
    double initMs = -[t0 timeIntervalSinceNow] * 1000.0;
    pthread_mutex_lock(&_lock);

    if (!model || !rec) {
        AX_LOG(@"vosk init failed (model=%p rec=%p)", model, rec);
        _lastLoadOutcome = AXRecognizerLoadOutcomeFailedInitError;
        _loading = NO;
        pthread_cond_broadcast(&_loadedCond);
        return NO;
    }
    _model           = model;
    _rec             = rec;
    _loaded          = YES;
    _lastLoadOutcome = AXRecognizerLoadOutcomeLoaded;
    _loading         = NO;
    pthread_cond_broadcast(&_loadedCond);
    AX_LOG(@"loaded in %.0f ms (grammar %lu bytes)",
           initMs, (unsigned long)grammar.length);
    return YES;
}

- (BOOL)ensureLoaded {
    pthread_mutex_lock(&_lock);
    BOOL ok = [self _ensureLoadedLocked];
    pthread_mutex_unlock(&_lock);
    return ok;
}

- (BOOL)startUtterance {
    pthread_mutex_lock(&_lock);
    [_pendingAudio setLength:0];
    _uttActive = YES;

    if (_loaded) {
        vosk_recognizer_reset(_rec);
        AX_LOG(@"utterance started (loaded)");
    } else {
        AX_LOG(@"utterance started (deferred: recognizer still loading)");
        if (!_loading) {
            dispatch_async(dispatch_get_global_queue(
                DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                pthread_mutex_lock(&_lock);
                [self _ensureLoadedLocked];
                pthread_mutex_unlock(&_lock);
            });
        }
    }
    pthread_mutex_unlock(&_lock);
    return YES;
}

- (void)processSamples:(const int16_t *)samples count:(NSUInteger)count {
    if (!samples || count == 0) return;
    pthread_mutex_lock(&_lock);
    if (!_uttActive) {
        pthread_mutex_unlock(&_lock);
        return;
    }
    if (_loaded) {
        if (_pendingAudio.length > 0) {
            vosk_recognizer_accept_waveform_s(_rec,
                (const int16_t *)[_pendingAudio bytes],
                (int)(_pendingAudio.length / sizeof(int16_t)));
            AX_LOG(@"streamed: drained %lu buffered samples",
                   (unsigned long)(_pendingAudio.length / sizeof(int16_t)));
            [_pendingAudio setLength:0];
        }
        vosk_recognizer_accept_waveform_s(_rec, samples, (int)count);
    } else {
        NSUInteger have = _pendingAudio.length / sizeof(int16_t);
        if (have < AX_PENDING_BUFFER_MAX_SAMPLES) {
            NSUInteger room = AX_PENDING_BUFFER_MAX_SAMPLES - have;
            NSUInteger take = MIN(count, room);
            [_pendingAudio appendBytes:samples length:take * sizeof(int16_t)];
        }
    }
    pthread_mutex_unlock(&_lock);
}

/* Called with _lock held and _loaded == YES. */
- (NSString *)_finishDecodeLocked {
    NSDate *t0 = [NSDate date];
    if (_pendingAudio.length > 0) {
        vosk_recognizer_accept_waveform_s(_rec,
            (const int16_t *)[_pendingAudio bytes],
            (int)(_pendingAudio.length / sizeof(int16_t)));
        AX_LOG(@"drained %lu buffered samples for decode",
               (unsigned long)(_pendingAudio.length / sizeof(int16_t)));
        [_pendingAudio setLength:0];
    }
    const char *json = vosk_recognizer_final_result(_rec);
    char text[4096];
    AXVoskExtractText(json, text, sizeof text);
    vosk_recognizer_reset(_rec);
    NSString *result = AXVoskCleanHypothesis(
        [NSString stringWithUTF8String:text]);
    AX_LOG(@"decoded in %.1f ms: hyp=\"%@\"",
           -[t0 timeIntervalSinceNow] * 1000.0, result ?: @"(null)");
    return result;
}

- (NSString *)endUtterance {
    pthread_mutex_lock(&_lock);
    if (!_uttActive) {
        pthread_mutex_unlock(&_lock);
        return nil;
    }
    _uttActive = NO;

    if (_loaded) {
        NSString *result = [self _finishDecodeLocked];
        pthread_mutex_unlock(&_lock);
        return result;
    }

    NSData *snapshot = [_pendingAudio copy];
    [_pendingAudio setLength:0];
    _deferredDecodeInFlight = YES;
    AX_LOG(@"endUtterance: deferring decode (%lu samples buffered)",
           (unsigned long)(snapshot.length / sizeof(int16_t)));
    pthread_mutex_unlock(&_lock);

    dispatch_async(dispatch_get_global_queue(
        DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        pthread_mutex_lock(&_lock);
        while (_loading) {
            pthread_cond_wait(&_loadedCond, &_lock);
        }

        NSString *deferredHyp = nil;
        if (_loaded && snapshot.length > 0) {
            NSDate *t0 = [NSDate date];
            vosk_recognizer_reset(_rec);
            vosk_recognizer_accept_waveform_s(_rec,
                (const int16_t *)[snapshot bytes],
                (int)(snapshot.length / sizeof(int16_t)));
            const char *json = vosk_recognizer_final_result(_rec);
            char text[4096];
            AXVoskExtractText(json, text, sizeof text);
            vosk_recognizer_reset(_rec);
            deferredHyp = AXVoskCleanHypothesis(
                [NSString stringWithUTF8String:text]);
            AX_LOG(@"deferred decode done in %.1f ms: hyp=\"%@\"",
                   -[t0 timeIntervalSinceNow] * 1000.0,
                   deferredHyp ?: @"(null)");
        } else {
            AX_LOG(@"deferred decode aborted (loaded=%d snapshot=%lu bytes)",
                   _loaded, (unsigned long)snapshot.length);
        }

        _deferredDecodeInFlight = NO;
        void (^handler)(NSString *) = [_deferredDecodeHandler retain];
        pthread_mutex_unlock(&_lock);

        if (handler) {
            handler(deferredHyp);
            [handler release];
        }
        [snapshot release];
    });

    return nil;
}

- (void)dealloc {
    pthread_mutex_lock(&_lock);
    if (_rec) vosk_recognizer_free(_rec);
    if (_model) vosk_model_free(_model);
    pthread_mutex_unlock(&_lock);
    pthread_mutex_destroy(&_lock);
    pthread_cond_destroy(&_loadedCond);
    [_pendingAudio release];
    [_deferredDecodeHandler release];
    [super dealloc];
}

@end
