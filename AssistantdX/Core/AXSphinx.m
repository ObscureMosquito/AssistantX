#import "AXSphinx.h"
#import "../Plugin/AXModelComposer.h"
#import <pocketsphinx.h>
#import <pthread.h>
#import <mach/mach.h>
#import <fcntl.h>
#import <sys/mman.h>
#import <sys/stat.h>
#import <unistd.h>

#define AX_LOG(...) NSLog(@"[AX/Sphinx] " __VA_ARGS__)

#define AX_MODEL_BASE @"/Library/Application Support/AssistantX"

// Free the decoder after this idle window; reload costs ~330 ms on A5 but frees memory :)
#define AX_IDLE_TEARDOWN_SECONDS 20.0

// Cap the cold-init buffer at ~10 s of 16 kHz mono int16 to bound growth.
#define AX_PENDING_BUFFER_MAX_SAMPLES (16000 * 10)

@implementation AXSphinx {
    ps_decoder_t       *_ps;
    ps_config_t        *_config;
    pthread_mutex_t     _lock;
    pthread_cond_t      _loadedCond;
    BOOL                _loaded;
    BOOL                _loading;
    BOOL                _uttActive;
    BOOL                _psUttStarted;
    BOOL                _deferredDecodeInFlight;
    AXSphinxLoadOutcome _lastLoadOutcome;
    NSMutableData      *_pendingAudio;
    dispatch_source_t   _idleTimer;
    dispatch_queue_t    _idleQueue;
    void              (^_deferredDecodeHandler)(NSString *);
}

@synthesize deferredDecodeInFlight = _deferredDecodeInFlight;

- (void)setDeferredDecodeHandler:(void (^)(NSString *))handler {
    pthread_mutex_lock(&_lock);
    void (^old)(NSString *) = _deferredDecodeHandler;
    _deferredDecodeHandler = [handler copy];
    pthread_mutex_unlock(&_lock);
    [old release];
}

- (void (^)(NSString *))deferredDecodeHandler {
    pthread_mutex_lock(&_lock);
    void (^h)(NSString *) = [[_deferredDecodeHandler retain] autorelease];
    pthread_mutex_unlock(&_lock);
    return h;
}

+ (instancetype)sharedInstance {
    static AXSphinx *instance = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[AXSphinx alloc] init]; });
    return instance;
}

- (instancetype)init {
    if ((self = [super init])) {
        pthread_mutex_init(&_lock, NULL);
        pthread_cond_init(&_loadedCond, NULL);
        _pendingAudio = [[NSMutableData alloc] init];
        _idleQueue = dispatch_queue_create("com.skyglow.ax.sphinx.idle",
                                           DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (void)_teardownLocked {
    if (!_loaded) return;
    if (_psUttStarted) {
        ps_end_utt(_ps);
        _psUttStarted = NO;
    }
    _uttActive = NO;
    if (_ps) {
        ps_free(_ps);
        _ps = NULL;
    }
    if (_config) {
        ps_config_free(_config);
        _config = NULL;
    }
    _loaded = NO;
    [_pendingAudio setLength:0];

    struct mach_task_basic_info info;
    mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
    if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO,
                  (task_info_t)&info, &count) == KERN_SUCCESS) {
        AX_LOG(@"torn down after idle (RSS now %llu KB)",
               (unsigned long long)(info.resident_size / 1024));
    } else {
        AX_LOG(@"torn down after idle");
    }
}

- (void)_cancelIdleTimerLocked {
    if (_idleTimer) {
        dispatch_source_cancel(_idleTimer);
        _idleTimer = NULL;
    }
}

- (void)_armIdleTimerLocked {
    [self _cancelIdleTimerLocked];
    _idleTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
                                        _idleQueue);
    dispatch_source_set_timer(_idleTimer,
        dispatch_time(DISPATCH_TIME_NOW,
                      (int64_t)(AX_IDLE_TEARDOWN_SECONDS * NSEC_PER_SEC)),
        DISPATCH_TIME_FOREVER, 0);
    AXSphinx *uself = self;
    dispatch_source_set_event_handler(_idleTimer, ^{
        pthread_mutex_lock(&uself->_lock);
        if (!uself->_uttActive) {
            [uself _teardownLocked];
        }
        [uself _cancelIdleTimerLocked];
        pthread_mutex_unlock(&uself->_lock);
    });
    dispatch_resume(_idleTimer);
}

static void AXPrefetchFile(NSString *path) {
    const char *cpath = [path fileSystemRepresentation];
    int fd = open(cpath, O_RDONLY);
    if (fd < 0) return;
    struct stat st;
    if (fstat(fd, &st) == 0 && st.st_size > 0) {
        void *map = mmap(NULL, (size_t)st.st_size, PROT_READ,
                         MAP_SHARED, fd, 0);
        if (map != MAP_FAILED) {
            madvise(map, (size_t)st.st_size, MADV_WILLNEED);
            munmap(map, (size_t)st.st_size);
        }
    }
    close(fd);
}

static NSString *AXJoinWords(NSArray *words, NSUInteger endExclusive) {
    if (endExclusive == 0 || endExclusive > words.count) return nil;
    NSRange r = NSMakeRange(0, endExclusive);
    return [[words subarrayWithRange:r] componentsJoinedByString:@" "];
}

static BOOL AXIsDurationUnit(NSString *word) {
    return [word isEqualToString:@"second"] ||
           [word isEqualToString:@"seconds"] ||
           [word isEqualToString:@"minute"] ||
           [word isEqualToString:@"minutes"] ||
           [word isEqualToString:@"hour"] ||
           [word isEqualToString:@"hours"];
}

static BOOL AXIsNumberWord(NSString *word) {
    static NSSet *numbers = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        numbers = [[NSSet alloc] initWithObjects:
            @"one", @"two", @"three", @"four", @"five", @"six", @"seven",
            @"eight", @"nine", @"ten", @"eleven", @"twelve", @"thirteen",
            @"fourteen", @"fifteen", @"sixteen", @"seventeen", @"eighteen",
            @"nineteen", @"twenty", @"thirty", @"forty", @"fifty",
            @"sixty", @"hundred", nil];
    });
    return [numbers containsObject:word];
}

static BOOL AXTailLooksLikeNoise(NSArray *words, NSUInteger start) {
    static NSSet *noiseWords = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        noiseWords = [[NSSet alloc] initWithObjects:
            @"a", @"are", @"o", @"oh", @"uh", @"um", @"up", nil];
    });
    if (start >= words.count) return NO;
    for (NSUInteger i = start; i < words.count; i++) {
        if (![noiseWords containsObject:words[i]]) return NO;
    }
    return YES;
}

static NSString *AXCleanHypothesis(NSString *hyp) {
    if (hyp.length == 0) return hyp;

    NSString *lower = [[hyp lowercaseString] stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (lower.length == 0) return nil;

    static NSArray *terminalPhrases = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        terminalPhrases = [[NSArray alloc] initWithObjects:
            @"thank you", @"okay bye", @"never mind", @"goodbye", @"hello",
            @"hi", @"bye", @"thanks", @"yes", @"yeah", @"yep", @"sure",
            @"okay", @"no", @"nope", nil];
    });

    for (NSString *phrase in terminalPhrases) {
        if ([lower isEqualToString:phrase] ||
            [lower hasPrefix:[phrase stringByAppendingString:@" "]]) {
            if (![lower isEqualToString:phrase]) {
                AX_LOG(@"cleaned hyp: \"%@\" -> \"%@\"", hyp, phrase);
            }
            return phrase;
        }
    }

    NSArray *words = [lower componentsSeparatedByCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSUInteger lastDurationUnit = NSNotFound;
    for (NSUInteger i = 1; i < words.count; i++) {
        NSString *word = words[i];
        NSString *prev = words[i - 1];
        if (AXIsDurationUnit(word) && AXIsNumberWord(prev)) {
            lastDurationUnit = i;
        }
    }
    if (lastDurationUnit != NSNotFound &&
        lastDurationUnit + 1 < words.count &&
        AXTailLooksLikeNoise(words, lastDurationUnit + 1)) {
        NSString *trimmed = AXJoinWords(words, lastDurationUnit + 1);
        if (trimmed.length > 0) {
            AX_LOG(@"trimmed duration tail: \"%@\" -> \"%@\"", hyp, trimmed);
            return trimmed;
        }
    }

    return lower;
}

- (BOOL)_ensureLoadedLocked {
    if (_loaded) return YES;
    if (_loading) {
        while (_loading) {
            pthread_cond_wait(&_loadedCond, &_lock);
        }
        return _loaded;
    }
    _loading = YES;

    NSString *hmm  = [AX_MODEL_BASE stringByAppendingPathComponent:@"en-us"];
    NSString *dict = [AXModelComposer activeDictionaryPath];
    NSString *lm   = [AXModelComposer activeLanguageModelPath];
    NSString *jsgf = [AX_MODEL_BASE stringByAppendingPathComponent:@"grammar.jsgf"];
    NSString *kws  = [AX_MODEL_BASE stringByAppendingPathComponent:@"keywords.list"];

    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:hmm] || ![fm fileExistsAtPath:dict]) {
        AX_LOG(@"model files missing under %@ (hmm=%d dict=%d)",
               AX_MODEL_BASE,
               [fm fileExistsAtPath:hmm],
               [fm fileExistsAtPath:dict]);
        _lastLoadOutcome = AXSphinxLoadOutcomeFailedFilesMissing;
        _loading = NO;
        pthread_cond_broadcast(&_loadedCond);
        return NO;
    }

    BOOL useLM   = [fm fileExistsAtPath:lm];
    BOOL useJSGF = !useLM && [fm fileExistsAtPath:jsgf];
    BOOL useKWS  = !useLM && !useJSGF && [fm fileExistsAtPath:kws];
    if (!useLM && !useJSGF && !useKWS) {
        AX_LOG(@"no assistant.lm, grammar.jsgf, or keywords.list under %@; cannot load",
               AX_MODEL_BASE);
        _lastLoadOutcome = AXSphinxLoadOutcomeFailedFilesMissing;
        _loading = NO;
        pthread_cond_broadcast(&_loadedCond);
        return NO;
    }

    pthread_mutex_unlock(&_lock);
    NSDate *t0 = [NSDate date];
    AXPrefetchFile([hmm stringByAppendingPathComponent:@"means"]);
    AXPrefetchFile([hmm stringByAppendingPathComponent:@"variances"]);
    AXPrefetchFile([hmm stringByAppendingPathComponent:@"sendump"]);
    AXPrefetchFile([hmm stringByAppendingPathComponent:@"mdef"]);
    AXPrefetchFile(dict);
    if (useLM) AXPrefetchFile(lm);
    if (useJSGF) AXPrefetchFile(jsgf);

    ps_config_t *cfg = ps_config_init(NULL);
    if (!cfg) {
        pthread_mutex_lock(&_lock);
        AX_LOG(@"ps_config_init returned NULL");
        _lastLoadOutcome = AXSphinxLoadOutcomeFailedInitError;
        _loading = NO;
        pthread_cond_broadcast(&_loadedCond);
        return NO;
    }

    ps_config_set_str(cfg, "hmm",      [hmm  fileSystemRepresentation]);
    ps_config_set_str(cfg, "dict",     [dict fileSystemRepresentation]);
    ps_config_set_str(cfg, "loglevel", "WARN");
    ps_config_set_str(cfg, "logfn", "/tmp/axsphinx.log");

    if (useLM) {
        ps_config_set_str(cfg, "lm", [lm fileSystemRepresentation]);
    } else if (useJSGF) {
        ps_config_set_str(cfg, "jsgf", [jsgf fileSystemRepresentation]);
    } else {
        ps_config_set_str(cfg, "kws", [kws fileSystemRepresentation]);
    }

    ps_config_set_str(cfg, "bestpath", "no");
    ps_config_set_str(cfg, "fwdflat",  "no");
    ps_config_set_float(cfg, "beam",   1e-40);
    ps_config_set_float(cfg, "wbeam",  1e-30);
    ps_config_set_float(cfg, "pbeam",  1e-30);
    if (useLM || useJSGF) {
        ps_config_set_int(cfg, "topn", 3);
        ps_config_set_int(cfg, "ds",   1);
        ps_config_set_float(cfg, "wip", 0.65);
        ps_config_set_float(cfg, "lw",  6.5);
    } else {
        ps_config_set_int(cfg, "topn", 2);
        ps_config_set_int(cfg, "ds",   2);
    }

    ps_config_set_str(cfg, "agc", "max");   
    ps_config_set_str(cfg, "cmn", "batch");

    ps_decoder_t *psNew = ps_init(cfg);
    double initMs = -[t0 timeIntervalSinceNow] * 1000.0;
    pthread_mutex_lock(&_lock);

    if (!psNew) {
        AX_LOG(@"ps_init failed");
        ps_config_free(cfg);
        _lastLoadOutcome = AXSphinxLoadOutcomeFailedInitError;
        _loading = NO;
        pthread_cond_broadcast(&_loadedCond);
        return NO;
    }
    _ps              = psNew;
    _config          = cfg;
    _loaded          = YES;
    _lastLoadOutcome = AXSphinxLoadOutcomeLoaded;
    _loading         = NO;
    pthread_cond_broadcast(&_loadedCond);
    const char *mode = useLM ? "LM" : (useJSGF ? "JSGF" : "KWS");
    AX_LOG(@"loaded in %.1f ms (mode=%s)", initMs, mode);
    return YES;
}

- (AXSphinxLoadOutcome)lastLoadOutcome {
    pthread_mutex_lock(&_lock);
    AXSphinxLoadOutcome v = _lastLoadOutcome;
    pthread_mutex_unlock(&_lock);
    return v;
}

- (BOOL)ensureLoaded {
    pthread_mutex_lock(&_lock);
    BOOL ok = [self _ensureLoadedLocked];
    pthread_mutex_unlock(&_lock);
    return ok;
}

- (BOOL)startUtterance {
    pthread_mutex_lock(&_lock);
    [self _cancelIdleTimerLocked];

    [_pendingAudio setLength:0];
    _uttActive    = YES;
    _psUttStarted = NO;

    if (_loaded) {
        ps_start_utt(_ps);
        _psUttStarted = YES;
        AX_LOG(@"utterance started (loaded)");
    } else {
        AX_LOG(@"utterance started (deferred: decoder still loading)");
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
        if (!_psUttStarted) {
            ps_start_utt(_ps);
            _psUttStarted = YES;
            if (_pendingAudio.length > 0) {
                ps_process_raw(_ps,
                               (const int16_t *)[_pendingAudio bytes],
                               _pendingAudio.length / sizeof(int16_t),
                               0, 0);
                AX_LOG(@"streamed: drained %lu buffered samples",
                       (unsigned long)(_pendingAudio.length / sizeof(int16_t)));
                [_pendingAudio setLength:0];
            }
        }
        ps_process_raw(_ps, samples, count, 0, 0);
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

- (NSString *)_finishDecodeLocked {
    if (!_loaded) return nil;
    NSDate *t0 = [NSDate date];
    if (!_psUttStarted) {
        ps_start_utt(_ps);
        _psUttStarted = YES;
    }
    if (_pendingAudio.length > 0) {
        ps_process_raw(_ps,
                       (const int16_t *)[_pendingAudio bytes],
                       _pendingAudio.length / sizeof(int16_t),
                       0, 0);
        AX_LOG(@"drained %lu buffered samples for decode",
               (unsigned long)(_pendingAudio.length / sizeof(int16_t)));
        [_pendingAudio setLength:0];
    }
    ps_end_utt(_ps);
    _psUttStarted = NO;
    int32_t score = 0;
    const char *hyp = ps_get_hyp(_ps, &score);
    NSString *result = hyp ? AXCleanHypothesis([NSString stringWithUTF8String:hyp]) : nil;
    AX_LOG(@"decoded in %.1f ms: hyp=\"%@\" score=%d",
           -[t0 timeIntervalSinceNow] * 1000.0, result ?: @"(null)", score);
    return result;
}

- (NSString *)endUtterance {
    pthread_mutex_lock(&_lock);
    if (!_uttActive) {
        [self _armIdleTimerLocked];
        pthread_mutex_unlock(&_lock);
        return nil;
    }
    _uttActive = NO;

    if (_loaded) {
        NSString *result = [self _finishDecodeLocked];
        [self _armIdleTimerLocked];
        pthread_mutex_unlock(&_lock);
        return result;
    }

    NSData *snapshot = [_pendingAudio copy];
    [_pendingAudio setLength:0];
    _deferredDecodeInFlight = YES;
    AX_LOG(@"endUtterance: deferring decode (%lu samples buffered)",
           (unsigned long)(snapshot.length / sizeof(int16_t)));

    [self _armIdleTimerLocked];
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
            ps_start_utt(_ps);
            ps_process_raw(_ps,
                           (const int16_t *)[snapshot bytes],
                           snapshot.length / sizeof(int16_t),
                           0, 0);
            ps_end_utt(_ps);
            int32_t score = 0;
            const char *hyp = ps_get_hyp(_ps, &score);
            if (hyp) {
                deferredHyp = AXCleanHypothesis([NSString stringWithUTF8String:hyp]);
            }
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
    [self _cancelIdleTimerLocked];
    [self _teardownLocked];
    pthread_mutex_unlock(&_lock);
    pthread_mutex_destroy(&_lock);
    pthread_cond_destroy(&_loadedCond);
    [_pendingAudio release];
    [_deferredDecodeHandler release];
    [super dealloc];
}

@end
