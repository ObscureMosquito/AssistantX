#import <Foundation/Foundation.h>
#import <substrate.h>
#import <objc/runtime.h>
#import <pthread.h>

#import "AXInject.h"
#import "AXAceSynth.h"
#import "AXConfig.h"
#import "AXIntent.h"
#import "AXIntentRegistry.h"
#import "AXReplyRouter.h"

#define AX_LOG(...) NSLog(@"[AX/Inject] " __VA_ARGS__)

@interface AFSpeechToken : NSObject
- (void)setText:(NSString *)text;
- (void)setRemoveSpaceBefore:(BOOL)val;
- (void)setRemoveSpaceAfter:(BOOL)val;
- (void)setConfidenceScore:(int)val;
- (void)setStartTime:(double)val;
- (void)setEndTime:(double)val;
@end

@interface AFSpeechInterpretation : NSObject
- (void)setTokens:(NSArray *)tokens;
@end

@interface AFSpeechPhrase : NSObject
- (void)setInterpretations:(NSArray *)interps;
- (void)setIsLowConfidence:(id)val;
@end

static NSString *      gPendingHypothesis    = nil;
static NSString *      gArmedOfflineHyp      = nil;
static BOOL            gOfflineArmed         = NO;
static NSString *      gCurrentSpeechRefId   = nil;
static NSArray *       gPendingConfirmCmds   = nil;
static NSArray *       gPendingDenyCmds      = nil;
static NSString *      gPendingPromptRefId   = nil;
static pthread_mutex_t gStateLock            = PTHREAD_MUTEX_INITIALIZER;

void AXInjectStorePendingHypothesis(NSString *text) {
    pthread_mutex_lock(&gStateLock);
    [gPendingHypothesis release];
    gPendingHypothesis = [text copy];
    pthread_mutex_unlock(&gStateLock);
    AX_LOG(@"stashed hypothesis: %@", text ?: @"(nil)");
}

static NSString *AXInjectTakePendingHypothesis(void) {
    pthread_mutex_lock(&gStateLock);
    NSString *result = [gPendingHypothesis autorelease];
    gPendingHypothesis = nil;
    pthread_mutex_unlock(&gStateLock);
    return result;
}

void AXInjectArmOfflineDelivery(NSString *hyp) {
    pthread_mutex_lock(&gStateLock);
    [gArmedOfflineHyp release];
    gArmedOfflineHyp = [hyp copy];  // nil is OK: empty hypothesis = failure
    gOfflineArmed    = YES;
    pthread_mutex_unlock(&gStateLock);
    AX_LOG(@"armed offline delivery: hyp=%@", hyp ?: @"(nil)");
}

BOOL AXInjectHasArmedOffline(void) {
    pthread_mutex_lock(&gStateLock);
    BOOL armed = gOfflineArmed;
    pthread_mutex_unlock(&gStateLock);
    return armed;
}

void AXInjectFireArmedOffline(void) {
    pthread_mutex_lock(&gStateLock);
    if (!gOfflineArmed) {
        pthread_mutex_unlock(&gStateLock);
        return;
    }
    NSString *hyp = [gArmedOfflineHyp autorelease];
    gArmedOfflineHyp = nil;
    gOfflineArmed    = NO;
    pthread_mutex_unlock(&gStateLock);
    AXInjectDeliverOffline(hyp);
}

static void AXStoreSpeechRefId(NSString *refId) {
    pthread_mutex_lock(&gStateLock);
    [gCurrentSpeechRefId release];
    gCurrentSpeechRefId = [refId copy];
    pthread_mutex_unlock(&gStateLock);
}

NSString *AXInjectCurrentSpeechRefId(void) {
    pthread_mutex_lock(&gStateLock);
    NSString *result = [[gCurrentSpeechRefId retain] autorelease];
    pthread_mutex_unlock(&gStateLock);
    return result;
}

static NSString *AXCleanHypothesis(NSString *raw) {
    if (raw.length == 0) return nil;
    NSArray *parts = [raw componentsSeparatedByCharactersInSet:
                            [NSCharacterSet whitespaceCharacterSet]];
    NSMutableArray *out = [NSMutableArray array];
    NSString *prev = nil;
    for (NSString *p in parts) {
        if (p.length == 0) continue;
        if (prev && [prev isEqualToString:p]) continue;
        [out addObject:p];
        prev = p;
    }
    return out.count > 0 ? [out componentsJoinedByString:@" "] : nil;
}

static NSArray *AXBuildAFPhrasesFromText(NSString *text) {
    NSArray *words = [text componentsSeparatedByCharactersInSet:
                            [NSCharacterSet whitespaceCharacterSet]];
    Class TokenC  = objc_getClass("AFSpeechToken");
    Class IntC    = objc_getClass("AFSpeechInterpretation");
    Class PhraseC = objc_getClass("AFSpeechPhrase");
    if (!TokenC || !IntC || !PhraseC) {
        AX_LOG(@"AFSpeech* classes not available");
        return nil;
    }

    NSMutableArray *tokens = [NSMutableArray array];
    BOOL first = YES;
    for (NSString *word in words) {
        if (word.length == 0) continue;
        AFSpeechToken *tok = [[[TokenC alloc] init] autorelease];
        [tok setText:word];
        [tok setRemoveSpaceBefore:first];
        [tok setRemoveSpaceAfter:NO];
        [tok setConfidenceScore:100];
        [tok setStartTime:0.0];
        [tok setEndTime:0.0];
        [tokens addObject:tok];
        first = NO;
    }
    if (tokens.count == 0) return nil;

    AFSpeechInterpretation *interp = [[[IntC alloc] init] autorelease];
    [interp setTokens:tokens];

    AFSpeechPhrase *phrase = [[[PhraseC alloc] init] autorelease];
    [phrase setInterpretations:@[ interp ]];
    [phrase setIsLowConfidence:nil];

    return @[ phrase ];
}

void AXInjectArmConfirmation(NSArray *confirmCommands,
                              NSArray *denyCommands,
                              NSString *promptRefId) {
    pthread_mutex_lock(&gStateLock);
    [gPendingConfirmCmds release]; gPendingConfirmCmds = [confirmCommands copy];
    [gPendingDenyCmds release];    gPendingDenyCmds    = [denyCommands copy];
    [gPendingPromptRefId release]; gPendingPromptRefId = [promptRefId copy];
    pthread_mutex_unlock(&gStateLock);
    AX_LOG(@"armed confirmation: %lu confirm, %lu deny, promptRefId=%@",
           (unsigned long)confirmCommands.count,
           (unsigned long)denyCommands.count,
           promptRefId);
}

void AXInjectClearConfirmation(void) {
    pthread_mutex_lock(&gStateLock);
    [gPendingConfirmCmds release]; gPendingConfirmCmds = nil;
    [gPendingDenyCmds release];    gPendingDenyCmds    = nil;
    [gPendingPromptRefId release]; gPendingPromptRefId = nil;
    pthread_mutex_unlock(&gStateLock);
}

static BOOL AXTextContainsAnyToken(NSString *lower, NSArray *tokens) {
    NSArray *words = [lower componentsSeparatedByCharactersInSet:
                            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSSet *wordSet = [NSSet setWithArray:words];
    for (NSString *t in tokens) {
        if ([t rangeOfString:@" "].location == NSNotFound) {
            if ([wordSet containsObject:t]) return YES;
        } else if ([lower rangeOfString:t].location != NSNotFound) {
            return YES;
        }
    }
    return NO;
}

static BOOL AXIsAffirmative(NSString *text) {
    static NSArray *tokens = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        tokens = [@[ @"yes", @"yeah", @"yep", @"yup", @"sure",
                      @"okay", @"ok", @"replace", @"go ahead",
                      @"do it", @"please do" ] retain];
    });
    return AXTextContainsAnyToken([text lowercaseString], tokens);
}

static BOOL AXIsNegative(NSString *text) {
    static NSArray *tokens = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        tokens = [@[ @"no", @"nope", @"nah", @"keep", @"cancel",
                      @"never mind", @"nevermind",
                      @"don't", @"do not", @"forget" ] retain];
    });
    return AXTextContainsAnyToken([text lowercaseString], tokens);
}

static void AXFireConfirmationCommands(NSArray *commands) {
    for (id cmd in commands) AXInjectAceObject(cmd);
}

BOOL AXInjectMaybeResolveConfirmation(NSString *text) {
    pthread_mutex_lock(&gStateLock);
    BOOL armed = (gPendingConfirmCmds != nil) || (gPendingDenyCmds != nil);
    NSArray  *confirmCmds = [[gPendingConfirmCmds retain] autorelease];
    NSArray  *denyCmds    = [[gPendingDenyCmds    retain] autorelease];
    NSString *promptRefId = [[gPendingPromptRefId retain] autorelease];
    pthread_mutex_unlock(&gStateLock);
    if (!armed) return NO;

    BOOL isYes = AXIsAffirmative(text);
    BOOL isNo  = AXIsNegative(text);

    if (!isYes && !isNo) {
        AX_LOG(@"confirmation armed but \"%@\" matched neither side; "
               @"closing prompt refId=%@", text, promptRefId);
        if (promptRefId.length > 0) {
            id rc = AXSynthRequestCompleted(promptRefId);
            if (rc) AXInjectAceObject(rc);
        }
        AXInjectClearConfirmation();
        return NO;
    }

    NSString *speechRefId = AXInjectCurrentSpeechRefId();
    id sr = AXSynthSpeechRecognized(text, speechRefId);
    if (sr) AXInjectAceObject(sr);

    if (isYes) {
        AX_LOG(@"confirmation resolved YES; firing %lu commands",
               (unsigned long)confirmCmds.count);
        AXFireConfirmationCommands(confirmCmds);
    } else {
        AX_LOG(@"confirmation resolved NO; firing %lu commands",
               (unsigned long)denyCmds.count);
        AXFireConfirmationCommands(denyCmds);
    }

    id rc = AXSynthRequestCompleted(speechRefId);
    if (rc) AXInjectAceObject(rc);

    AXInjectClearConfirmation();
    return YES;
}

void AXInjectDeliverOffline(NSString *hyp) {
    NSString *clean = AXCleanHypothesis(hyp);
    if (clean.length == 0) {
        return;
    }
    NSString *refId = AXInjectCurrentSpeechRefId();
    if (!refId) {
        AX_LOG(@"no captured speech refId; cannot inject");
        return;
    }

    AX_LOG(@"offline delivery for: \"%@\" refId=%@", clean, refId);

    if (AXInjectMaybeResolveConfirmation(clean)) {
        return;
    }

    id sr = AXSynthSpeechRecognized(clean, refId);
    if (sr) AXInjectAceObject(sr);

    id<AXIntent> matched = nil;
    id addViews = [[AXIntentRegistry sharedRegistry]
                        responseForText:clean
                                  refId:refId
                          matchedIntent:&matched];

    if (addViews == AXDeferredResponseSentinel()) {
        AX_LOG(@"intent %@ deferred response; awaiting plugin reply",
               NSStringFromClass([matched class]));
        return;
    }

    if (!addViews) {
        addViews = AXSynthAddViewsWithUtterance(
            @"I'm not sure how to help with that yet.", refId);
    }

    if (addViews && matched
        && [AXIntentRegistry listenAfterResponseForIntent:matched]) {
        NSArray *views = nil;
        @try { views = [addViews valueForKey:@"views"]; }
        @catch (NSException *e) {}
        BOOL mutated = NO;
        for (id view in views) {
            if ([NSStringFromClass([view class])
                    isEqualToString:@"SAUIAssistantUtteranceView"]) {
                @try {
                    [view setValue:@YES forKey:@"listenAfterSpeaking"];
                    mutated = YES;
                } @catch (NSException *e) {
                    AX_LOG(@"listenAfterSpeaking KVC failed: %@", e.reason);
                }
                break;
            }
        }
        if (mutated) {
            @try {
                [addViews setValue:views forKey:@"views"];
                AX_LOG(@"armed listen-after-TTS on utterance");
            } @catch (NSException *e) {
                AX_LOG(@"setViews: after listenAfter mutation failed: %@", e.reason);
            }
        }
    }

    if (addViews && matched
        && [AXIntentRegistry dismissAfterResponseForIntent:matched]) {
        id close = AXSynthCloseAssistant(refId);
        if (close) {
            id addViewsCb = AXSynthResultCallback(0, @[ close ]);
            if (addViewsCb) {
                @try {
                    [addViews setValue:@[ addViewsCb ] forKey:@"callbacks"];
                } @catch (NSException *e) {
                    AX_LOG(@"SAUIAddViews setCallbacks failed: %@", e.reason);
                }
            }
            id reqCb = AXSynthResultCallback(0, @[ addViews ]);
            id rcWithChain = reqCb
                ? AXSynthRequestCompletedWithCallbacks(refId, @[ reqCb ])
                : nil;
            if (rcWithChain) {
                AX_LOG(@"injecting SARequestCompleted with callback chain "
                       @"-> AddViews -> SAUICloseAssistant");
                AXInjectAceObject(rcWithChain);
                return;
            }
            AX_LOG(@"could not build callback chain; falling back to direct inject");
        }
    }

    if (addViews) AXInjectAceObject(addViews);

    id rc = AXSynthRequestCompleted(refId);
    if (rc) AXInjectAceObject(rc);
}

%group AXSASRecognitionHook

%hook SASRecognition

- (NSArray *)afSpeechTokenPhrases {
    NSString *raw = AXInjectTakePendingHypothesis();
    NSString *hyp = AXCleanHypothesis(raw);
    if (hyp.length > 0) {
        @try {
            NSArray *substitute = AXBuildAFPhrasesFromText(hyp);
            if (substitute) {
                AX_LOG(@"substituted afSpeechTokenPhrases with: \"%@\"", hyp);
                return substitute;
            }
        } @catch (NSException *e) {
            AX_LOG(@"afSpeechTokenPhrases substitution threw %@: %@",
                   e.name, e.reason);
        }
    }
    return %orig;
}

%end

%end


%group AXBasicAceContextHook

%hook BasicAceContext

- (id)init {
    self = %orig;
    if (!self) return nil;
    Class cb = objc_getClass("SAResultCallback");
    if (!cb) return self;
    if (![self respondsToSelector:@selector(addClass:forCommand:inGroup:)]) {
        return self;
    }
    @try {
        ((void (*)(id, SEL, Class, NSString *, NSString *))objc_msgSend)(
            self, @selector(addClass:forCommand:inGroup:),
            cb, @"ResultCallback", @"com.apple.ace.system");
    } @catch (NSException *e) {
        AX_LOG(@"failed to register SAResultCallback with BasicAceContext: %@",
               e.reason);
    }
    return self;
}

%end

%end

void AXInjectBeginOfflineSession(void) {
    CFUUIDRef uuid = CFUUIDCreate(NULL);
    NSString *refId = [(NSString *)CFUUIDCreateString(NULL, uuid) autorelease];
    CFRelease(uuid);
    AXStoreSpeechRefId(refId);
    AXMarkRequestOutstanding(refId);
    AX_LOG(@"begin offline session: minted refId=%@", refId);
}

%group AXSpeechRecordingDidEndHook

%hook ADClientConnection

- (void)adSpeechRecordingDidEnd {
    %orig;
    if (AXInjectHasArmedOffline()) {
        AX_LOG(@"adSpeechRecordingDidEnd %%orig returned; firing armed offline delivery");
        AXInjectFireArmedOffline();
    }
}

%end

%end


%group AXOfflineConnectionStub

%hook ADCommandCenter

- (char)_refIdIsSpeechStart:(id)refId {
    NSString *current = AXInjectCurrentSpeechRefId();
    if (current && [refId isKindOfClass:[NSString class]] &&
        [(NSString *)refId isEqualToString:current]) {
        return 1;
    }
    return %orig;
}

- (void)_sendRequestToServer:(id)cmd {
    if (!kAXOfflineMode) { %orig; return; }
    if (!cmd) return;

    NSString *cmdClass = NSStringFromClass([cmd class]);
    AX_LOG(@"server-loopback: %@ via session ingress", cmdClass);

    NSString *cmdRefId = nil;
    @try { cmdRefId = [cmd valueForKey:@"refId"]; } @catch (NSException *e) {}
    if (cmdRefId.length > 0) {
        @try {
            ((void (*)(id, SEL, id))objc_msgSend)(
                self, @selector(_addOutstandingRequestId:), cmdRefId);
        } @catch (NSException *e) {
            AX_LOG(@"_addOutstandingRequestId: threw on %@: %@",
                   cmdClass, e.reason);
        }
    }

    id session = nil;
    @try { session = [self valueForKey:@"_session"]; }
    @catch (NSException *e) {
        AX_LOG(@"server-loopback: _session ivar threw: %@", e.reason);
        return;
    }
    if (!session) {
        AX_LOG(@"server-loopback: no active session; dropping %@", cmdClass);
        return;
    }
    if (![session respondsToSelector:@selector(handleCommand:)]) {
        AX_LOG(@"server-loopback: session can't handleCommand:; dropping %@",
               cmdClass);
        return;
    }

    ((void (*)(id, SEL, id))objc_msgSend)(
        session, @selector(handleCommand:), cmd);
}

- (void)_startSpeechCorrectionWithText:(id)text
                  forCorrectionContext:(id)correctionContext
                              delegate:(id)delegate
{
    AX_LOG(@"_startSpeechCorrectionWithText: \"%@\"",
           [text isKindOfClass:[NSString class]] ? text : @"(non-string)");

    @try {
        ((void (*)(id, SEL, id))objc_msgSend)(
            self, @selector(_replaceRequestDelegate:), delegate);
    } @catch (NSException *e) {
        AX_LOG(@"_replaceRequestDelegate: threw: %@", e.reason);
    }
    AXInjectBeginOfflineSession();

    if ([text isKindOfClass:[NSString class]]) {
        AXInjectDeliverOffline((NSString *)text);
    }
}

- (void)_handleServiceReply:(id)reply
                    inverse:(id)inverse
                      error:(id)error
                 forCommand:(id)command
                    service:(id)service
{
    %orig;

    BOOL claimed = AXReplyRouterDispatch(reply, error, command);
    if (!claimed && command) {
        AX_LOG(@"_handleServiceReply: no handler for cmd=%@",
               NSStringFromClass([command class]));
    }
}

%end

%hook ADAceConnection

- (void)startWithAceHost:(id)aceHost
            languageCode:(id)languageCode
                 timeout:(double)timeout
              preferWWAN:(char)preferWWAN
{
    AX_LOG(@"radio-silence: stubbing out startWithAceHost: (no TLS, no socket)");
    @try {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(
            self, @selector(_setConnected:), YES);
    } @catch (NSException *e) {
        AX_LOG(@"_setConnected: threw: %@", e.reason);
    }
}

- (char)isConnected {
    if (kAXOfflineMode) return 1;
    return %orig;
}

%end

%end

%group AXADAceConnectionHook

%hook ADAceConnection

- (char)sendCommand:(id)cmd error:(NSError **)error {
    @autoreleasepool {
        NSString *className = NSStringFromClass([cmd class]);

        if (kAXOfflineMode) {
            AX_LOG(@"radio-silence: dropping %@", className);
            if (error) *error = nil;
            return 1;
        }

        if ([className hasPrefix:@"SASStartSpeech"]) {
            NSString *aceId = nil;
            @try {
                aceId = [cmd valueForKey:@"aceId"];
            } @catch (NSException *e) {
                if ([cmd respondsToSelector:@selector(aceId)]) {
                    aceId = ((NSString *(*)(id, SEL))objc_msgSend)(
                        cmd, @selector(aceId));
                }
            }
            if (aceId) {
                AXStoreSpeechRefId(aceId);
                AX_LOG(@"captured speech aceId=%@ (%@)", aceId, className);
            }
        }
    }
    return %orig;
}

%end

%end

void AXInjectInstall(void) {
    %init(AXADAceConnectionHook);
    %init(AXSpeechRecordingDidEndHook);
    if (kAXOfflineMode) {
        %init(AXOfflineConnectionStub);
        %init(AXBasicAceContextHook);
    } else {
        %init(AXSASRecognitionHook);
    }
    AX_LOG(@"injection hooks installed (offlineMode=%d)", (int)kAXOfflineMode);
}
