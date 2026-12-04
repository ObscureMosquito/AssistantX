#import <Foundation/Foundation.h>
#import "AXLog.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <pthread.h>

#import "AXInject.h"
#import "AXAceSynth.h"
#import "AXIntent.h"
#import "AXIntentRegistry.h"
#import "AXDisambiguation.h"
#import "AXNumbers.h"
#import "AXPersonality.h"
#import "AXPhrases.h"
#import "AXLanguage.h"
#import "../Server/AXServer.h"
#import "../Server/AXTransport.h"
#import "../Plugin/AXPluginLoader.h"

#define AX_LOG(...) AXLogWrite(@"[AX/Inject] " __VA_ARGS__)

static NSString* gCurrentRefId = nil;
static NSString* gShownText = nil;
static NSArray* gPendingConfirmCmds = nil;
static NSArray* gPendingDenyCmds = nil;
static NSString* gPendingPromptRefId = nil;
static NSString* gPendingConfirmText = nil;
static NSString* gPendingDenyText = nil;
static id gPendingPrompt = nil;
static pthread_mutex_t gStateLock = PTHREAD_MUTEX_INITIALIZER;

static void AXStoreCurrentRefId(NSString* refId)
{
    pthread_mutex_lock(&gStateLock);
    [gCurrentRefId release];
    gCurrentRefId = [refId copy];
    pthread_mutex_unlock(&gStateLock);
}

NSString* AXInjectCurrentSpeechRefId(void)
{
    pthread_mutex_lock(&gStateLock);
    NSString* result = [[gCurrentRefId retain] autorelease];
    pthread_mutex_unlock(&gStateLock);
    return result;
}

static void AXStoreShownText(NSString* text)
{
    pthread_mutex_lock(&gStateLock);
    [gShownText release];
    gShownText = [text copy];
    pthread_mutex_unlock(&gStateLock);
}

NSString* AXInjectShownText(void)
{
    pthread_mutex_lock(&gStateLock);
    NSString* result = [[gShownText retain] autorelease];
    pthread_mutex_unlock(&gStateLock);
    return result;
}

static NSString* AXCleanHypothesis(NSString* raw)
{
    if (raw.length == 0) {
        return nil;
    }

    NSArray* parts = [raw componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableArray* out = [NSMutableArray array];
    for (NSString* p in parts) {
        if (p.length > 0) {
            [out addObject:p];
        }
    }
    return out.count > 0 ? [out componentsJoinedByString:@" "] : nil;
}

static NSString* AXShownText(NSString* display, NSString* language)
{
    if (display.length == 0) {
        return display;
    }

    char* digits = ax_numbers_to_digits(display.UTF8String, language.UTF8String);
    if (!digits) {
        return display;
    }

    NSString* out = [NSString stringWithUTF8String:digits];
    free(digits);
    return out.length > 0 ? out : display;
}

static NSString* AXIntentText(NSString* display)
{
    if (display.length == 0) {
        return nil;
    }

    NSString* lower = [[display lowercaseString] stringByReplacingOccurrencesOfString:@"\u2019" withString:@"'"];
    if (AXLanguageMatch(@[ @"en" ], AXServerLanguage())) {
        lower = [[lower stringByReplacingOccurrencesOfString:@"a.m."
                                                  withString:@"am"] stringByReplacingOccurrencesOfString:@"p.m."
                                                                                              withString:@"pm"];
    }

    NSUInteger n = lower.length;
    unichar* in = (unichar*)malloc(sizeof(unichar) * (n + 1));
    unichar* out = (unichar*)malloc(sizeof(unichar) * (n + 1));
    [lower getCharacters:in range:NSMakeRange(0, n)];
    NSCharacterSet* word = [NSCharacterSet alphanumericCharacterSet];
    NSUInteger m = 0;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = in[i];
        BOOL prevWord = i > 0 && [word characterIsMember:in[i - 1]];
        BOOL nextWord = i + 1 < n && [word characterIsMember:in[i + 1]];
        BOOL prevDigit = i > 0 && in[i - 1] >= '0' && in[i - 1] <= '9';
        BOOL nextDigit = i + 1 < n && in[i + 1] >= '0' && in[i + 1] <= '9';
        if ([word characterIsMember:c]) {
            out[m++] = c;
        } else if (c == '\'' && prevWord && nextWord) {
            out[m++] = c;
        } else if ((c == ':' || c == '.') && prevDigit && nextDigit) {
            out[m++] = c;
        } else {
            out[m++] = ' ';
        }
    }
    NSString* flat = [NSString stringWithCharacters:out length:m];
    free(in);
    free(out);
    return AXCleanHypothesis(flat);
}

void AXInjectArmConfirmation(NSArray* confirmCommands, NSArray* denyCommands, NSString* confirmText, NSString* denyText,
                             NSString* promptRefId, id prompt)
{
    pthread_mutex_lock(&gStateLock);
    [gPendingConfirmCmds release];
    gPendingConfirmCmds = [confirmCommands copy];
    [gPendingDenyCmds release];
    gPendingDenyCmds = [denyCommands copy];
    [gPendingPromptRefId release];
    gPendingPromptRefId = [promptRefId copy];
    [gPendingConfirmText release];
    gPendingConfirmText = [confirmText copy];
    [gPendingDenyText release];
    gPendingDenyText = [denyText copy];
    [gPendingPrompt release];
    gPendingPrompt = [prompt retain];
    pthread_mutex_unlock(&gStateLock);
    AX_LOG(@"armed confirmation: %lu confirm, %lu deny, promptRefId=%@", (unsigned long)confirmCommands.count,
           (unsigned long)denyCommands.count, promptRefId);
}

void AXInjectClearConfirmation(void)
{
    pthread_mutex_lock(&gStateLock);
    [gPendingConfirmCmds release];
    gPendingConfirmCmds = nil;
    [gPendingDenyCmds release];
    gPendingDenyCmds = nil;
    [gPendingPromptRefId release];
    gPendingPromptRefId = nil;
    [gPendingConfirmText release];
    gPendingConfirmText = nil;
    [gPendingDenyText release];
    gPendingDenyText = nil;
    [gPendingPrompt release];
    gPendingPrompt = nil;
    pthread_mutex_unlock(&gStateLock);
}

NSString* AXInjectTakeSentPromptRefId(id object)
{
    if (!object) {
        return nil;
    }

    NSString* refId = nil;
    pthread_mutex_lock(&gStateLock);
    if (object == gPendingPrompt) {
        refId = [[gPendingPromptRefId retain] autorelease];
        [gPendingPrompt release];
        gPendingPrompt = nil;
    }

    pthread_mutex_unlock(&gStateLock);
    return refId;
}

static BOOL AXSaysLabel(NSString* text, NSString* label)
{
    NSString* words = AXPhrasesNormalize(label);
    if (words.length == 0) {
        return NO;
    }

    NSString* said = [NSString stringWithFormat:@" %@ ", AXPhrasesNormalize(text)];
    NSRange r = [said rangeOfString:[NSString stringWithFormat:@" %@ ", words]];
    if (r.location == NSNotFound) {
        return NO;
    }

    NSString* rest = [[said stringByReplacingCharactersInRange:r withString:@" "]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    return rest.length == 0 || AXUnderstands(@"core.label.around", rest);
}

static BOOL AXFireConfirmationBranch(NSArray* commands, NSString* answerRefId)
{
    BOOL completes = NO;
    for (id cmd in commands) {
        BOOL isCompletion = [NSStringFromClass([cmd class]) isEqualToString:@"SARequestCompleted"];
        if (isCompletion) {
            NSArray* callbacks = nil;
            @try {
                callbacks = [cmd valueForKey:@"callbacks"];
            } @catch (NSException* e) {
            }
            if (callbacks.count == 0) {
                continue;
            }

            completes = YES;
        }

        @try {
            [cmd setValue:answerRefId forKey:@"refId"];
        } @catch (NSException* e) {
            AX_LOG(@"cannot move %@ to request %@: %@", NSStringFromClass([cmd class]), answerRefId, e.reason);
        }
        AXInjectAceObject(cmd);
    }
    return completes;
}

static BOOL AXBranchShowsSomething(NSArray* commands)
{
    for (id cmd in commands) {
        NSString* className = NSStringFromClass([cmd class]);
        if ([className hasPrefix:@"SAUI"]) {
            return YES;
        }

        if ([className isEqualToString:@"SARequestCompleted"]) {
            NSArray* callbacks = nil;
            @try {
                callbacks = [cmd valueForKey:@"callbacks"];
            } @catch (NSException* e) {
            }
            if (callbacks.count > 0) {
                return YES;
            }
        }
    }
    return NO;
}

static void AXCompleteBranch(NSArray* commands, NSString* answerRefId)
{
    if (!AXBranchShowsSomething(commands)) {
        id ok = AXSynthAddViewsWithUtterance(@"OK.", answerRefId);
        if (ok) {
            @try {
                [ok setValue:@"Completion" forKey:@"dialogPhase"];
            } @catch (NSException* e) {
            }
            AXInjectAceObject(ok);
        }
    }

    if (!AXFireConfirmationBranch(commands, answerRefId)) {
        id rc = AXSynthRequestCompleted(answerRefId);
        if (rc) {
            AXInjectAceObject(rc);
        }
    }
}

static BOOL AXInjectResolveConfirmationTap(NSString* utterance, NSString* answerRefId)
{
    pthread_mutex_lock(&gStateLock);
    BOOL armed = (gPendingConfirmCmds != nil) || (gPendingDenyCmds != nil);
    BOOL isYes = armed && [utterance isEqualToString:gPendingConfirmText];
    BOOL isNo = armed && !isYes && [utterance isEqualToString:gPendingDenyText];
    NSArray* commands = [[(isYes ? gPendingConfirmCmds : gPendingDenyCmds) retain] autorelease];
    pthread_mutex_unlock(&gStateLock);
    if (!isYes && !isNo) {
        return NO;
    }

    AX_LOG(@"confirmation button \"%@\" (%@) in request %@", utterance, isYes ? @"yes" : @"no", answerRefId);
    AXInjectClearConfirmation();
    AXCompleteBranch(commands, answerRefId);
    return YES;
}

static BOOL AXInjectResolveSpokenConfirmation(NSString* text, NSString* display, BOOL userBubble)
{
    pthread_mutex_lock(&gStateLock);
    BOOL armed = (gPendingConfirmCmds != nil) || (gPendingDenyCmds != nil);
    NSArray* confirmCmds = [[gPendingConfirmCmds retain] autorelease];
    NSArray* denyCmds = [[gPendingDenyCmds retain] autorelease];
    NSString* confirmText = [[gPendingConfirmText retain] autorelease];
    NSString* denyText = [[gPendingDenyText retain] autorelease];
    pthread_mutex_unlock(&gStateLock);
    if (!armed) {
        return NO;
    }

    BOOL isYes = AXSaysLabel(text, confirmText);
    BOOL isNo = !isYes && AXSaysLabel(text, denyText);
    if (!isYes && !isNo) {
        isYes = AXUnderstands(@"core.yes", text);
        isNo = !isYes && AXUnderstands(@"core.no", text);
    }

    AXInjectClearConfirmation();
    if (!isYes && !isNo) {
        AX_LOG(@"\"%@\" is neither yes nor no, prompt closed", text);
        return NO;
    }

    NSString* refId = AXInjectCurrentSpeechRefId();
    id sr = userBubble ? AXSynthSpeechRecognized(display ?: text, refId) : nil;
    if (sr) {
        AXInjectAceObject(sr);
    }

    NSArray* branch = isYes ? confirmCmds : denyCmds;
    AX_LOG(@"confirmation resolved %@, running %lu commands", isYes ? @"YES" : @"NO", (unsigned long)branch.count);
    AXCompleteBranch(branch, refId);
    return YES;
}

static void AXInjectSayServerFailed(NSString* refId)
{
    if (refId.length == 0 || !AXTransportTakeServerFailure()) {
        return;
    }

    id notice = AXSayAddViews(@"core.server_down", @"The server is not responding. This device is answering.", refId);
    if (notice) {
        AXInjectAceObject(notice);
    }
}

static BOOL AXInjectRespondToTextFrom(NSString* clean, NSString* display, NSString* refId, BOOL userBubble,
                                      NSSet* onlyPlugins);

static void AXInjectRespondToText(NSString* clean, NSString* display, NSString* refId, BOOL userBubble)
{
    AXInjectRespondToTextFrom(clean, display, refId, userBubble, nil);
}

static BOOL AXInjectRespondToTextFrom(NSString* clean, NSString* display, NSString* refId, BOOL userBubble,
                                      NSSet* onlyPlugins)
{
    if (userBubble) {
        id sr = AXSynthSpeechRecognized(display ?: clean, refId);
        if (sr) {
            AXInjectAceObject(sr);
        }
    }

    AXLanguageProblem problem;
    if (!onlyPlugins && !AXSiriLanguageUsable(&problem)) {
        AX_LOG(@"Siri's language %@ unusable here (%ld)", AXServerLanguage(), (long)problem);
        id views = AXLanguageProblemAddViews(problem, refId);
        if (views) {
            AXInjectAceObject(views);
        }

        id rc = AXSynthRequestCompleted(refId);
        if (rc) {
            AXInjectAceObject(rc);
        }

        return YES;
    }

    AXPluginLoaderWaitUntilLoaded(8.0);
    id matched = nil;
    AXStoreShownText(display ?: clean);
    id addViews = [[AXIntentRegistry sharedRegistry] responseForText:clean refId:refId matchedIntent:&matched
                                                         onlyPlugins:onlyPlugins
                                                            language:AXServerLanguage()];
    AXStoreShownText(nil);
    if (!addViews && onlyPlugins) {
        return NO;
    }

    AXInjectSayServerFailed(refId);

    if (addViews == AXDeferredResponseSentinel()) {
        AX_LOG(@"intent %@ deferred its response", NSStringFromClass([matched class]));
        return YES;
    }

    if (!addViews) {
        addViews = AXSayAddViews(@"fallback", @"I'm not sure how to help with that yet.", refId);
    }

    AXAfterSpeaking after = AXSynthAfterSpeaking(addViews);
    if (matched && [AXIntentRegistry listenAfterResponseForIntent:matched]) {
        after |= AXAfterSpeakingListen;
    }

    if (matched && [AXIntentRegistry dismissAfterResponseForIntent:matched]) {
        after |= AXAfterSpeakingClose;
    }

    if (addViews && (after & AXAfterSpeakingListen)) {
        NSArray* views = nil;
        @try {
            views = [addViews valueForKey:@"views"];
        } @catch (NSException* e) {
        }
        for (id view in views) {
            if ([NSStringFromClass([view class]) isEqualToString:@"SAUIAssistantUtteranceView"]) {
                @try {
                    [view setValue:@YES forKey:@"listenAfterSpeaking"];
                    [addViews setValue:views forKey:@"views"];
                } @catch (NSException* e) {
                    AX_LOG(@"listenAfterSpeaking KVC failed: %@", e.reason);
                }
                break;
            }
        }
    }

    if (addViews && (after & AXAfterSpeakingClose)) {
        id close = AXSynthCloseAssistant(refId);
        id afterSpeaking = close ? AXSynthResultCallback(0, @[ close ]) : nil;
        if (afterSpeaking) {
            @try {
                [addViews setValue:@[ afterSpeaking ] forKey:@"callbacks"];
            } @catch (NSException* e) {
                AX_LOG(@"SAUIAddViews setCallbacks failed: %@", e.reason);
            }
        }

        id show = AXSynthResultCallback(0, @[ addViews ]);
        id chain = show ? AXSynthRequestCompletedWithCallbacks(refId, @[ show ]) : nil;
        if (chain) {
            AXInjectAceObject(chain);
            return YES;
        }

        AX_LOG(@"close-after-speaking chain unavailable, answering without closing");
    }

    if (addViews && !AXDisambiguationPending()) {
        @try {
            if (![addViews valueForKey:@"dialogPhase"]) {
                [addViews setValue:@"Completion" forKey:@"dialogPhase"];
            }
        } @catch (NSException* e) {
        }
    }

    if (addViews) {
        AXInjectAceObject(addViews);
    }

    id rc = AXSynthRequestCompleted(refId);
    if (rc) {
        AXInjectAceObject(rc);
    }

    return YES;
}

static void AXInjectDeliver(NSString* hyp)
{
    NSString* display = AXCleanHypothesis(hyp);
    NSString* clean = AXIntentText(display);
    display = AXShownText(display, AXServerLanguage());
    NSString* refId = AXInjectCurrentSpeechRefId();
    if (refId.length == 0) {
        return;
    }

    if (clean.length == 0) {
        AXInjectSayServerFailed(refId);
        id addViews = AXSayAddViews(@"core.not_heard", @"Sorry, I didn't catch that.", refId);
        if (addViews) {
            AXInjectAceObject(addViews);
        }

        id rc = AXSynthRequestCompleted(refId);
        if (rc) {
            AXInjectAceObject(rc);
        }

        return;
    }

    AX_LOG(@"answering \"%@\" in request %@", clean, refId);
    if (AXInjectResolveSpokenConfirmation(clean, display, YES)) {
        return;
    }

    if (AXDisambiguationTryResolve(clean, display, refId, YES)) {
        return;
    }

    AXInjectRespondToText(clean, display, refId, YES);
}

BOOL AXInjectAwaitsAnswer(void)
{
    pthread_mutex_lock(&gStateLock);
    BOOL prompt = gPendingConfirmCmds != nil || gPendingDenyCmds != nil;
    pthread_mutex_unlock(&gStateLock);
    return prompt || AXDisambiguationPending();
}

BOOL AXInjectAnswerRecognized(NSString* text, NSString* refId, NSSet* onlyPlugins)
{
    if (refId.length == 0) {
        return NO;
    }

    NSString* display = AXCleanHypothesis(text);
    char* words = display.length > 0 ? ax_digits_to_words(display.UTF8String, AXServerLanguage().UTF8String) : NULL;
    NSString* spoken = words ? [NSString stringWithUTF8String:words] : nil;
    free(words);
    NSString* clean = AXIntentText(spoken ?: display);
    if (clean.length == 0) {
        if (onlyPlugins) {
            return NO;
        }

        AXStoreCurrentRefId(refId);
        AX_LOG(@"\"%@\" has no words, answered as not heard", text);
        AXInjectSayServerFailed(refId);
        id addViews = AXSayAddViews(@"core.not_heard", @"Sorry, I didn't catch that.", refId);
        if (addViews) {
            AXInjectAceObject(addViews);
        }

        id rc = AXSynthRequestCompleted(refId);
        if (rc) {
            AXInjectAceObject(rc);
        }

        return YES;
    }

    AXStoreCurrentRefId(refId);
    AX_LOG(@"answering the given \"%@\" in request %@%@", clean, refId,
           onlyPlugins ? @" if a plugin set to answer here takes it" : @"");
    if (AXInjectResolveSpokenConfirmation(clean, display, NO)) {
        return YES;
    }

    if (AXDisambiguationTryResolve(clean, display, refId, NO)) {
        return YES;
    }

    return AXInjectRespondToTextFrom(clean, display, refId, NO, onlyPlugins);
}

void AXInjectDeliverPick(NSString* resolution, NSString* visibleText, NSString* refId, BOOL showUserBubble)
{
    if (resolution.length == 0 || refId.length == 0) {
        return;
    }

    if (showUserBubble) {
        id sr = AXSynthSpeechRecognized(visibleText ?: resolution, refId);
        if (sr) {
            AXInjectAceObject(sr);
        }
    }

    AX_LOG(@"delivering pick \"%@\" in request %@", resolution, refId);
    AXInjectRespondToText(resolution, nil, refId, NO);
}

void AXInjectAnswerSpeech(NSString* hyp, NSString* refId)
{
    if (refId.length == 0) {
        return;
    }

    AXStoreCurrentRefId(refId);
    AXInjectDeliver(hyp);
}

void AXInjectAnswerDictation(NSString* hyp, NSString* refId, NSString* language)
{
    if (refId.length == 0) {
        return;
    }

    NSString* display = AXShownText(AXCleanHypothesis(hyp), language ?: AXServerLanguage());
    if (display.length > 0) {
        id sr = AXSynthSpeechRecognized(display, refId);
        if (sr) {
            AXInjectAceObject(sr);
        }
    }

    id rc = AXSynthRequestCompleted(refId);
    if (rc) {
        AXInjectAceObject(rc);
    }
}

void AXInjectAnswerRequest(NSString* utterance, NSString* refId)
{
    if (utterance.length == 0 || refId.length == 0) {
        return;
    }

    AXStoreCurrentRefId(refId);
    if (AXInjectResolveConfirmationTap(utterance, refId)) {
        return;
    }

    BOOL handled = AXDisambiguationPending() && AXDisambiguationTryResolve(utterance, nil, refId, NO);
    if (handled) {
        return;
    }

    if (AXInjectIsToken(utterance)) {
        AXInjectRespondToText(AXIntentText(AXCleanHypothesis(utterance)), nil, refId, NO);
        return;
    }

    AXInjectDeliver(utterance);
}

BOOL AXInjectIsToken(NSString* utterance)
{
    NSString* clean = AXIntentText(AXCleanHypothesis(utterance));
    return clean.length > 0 && [[AXIntentRegistry sharedRegistry] claimsToken:clean];
}

// BasicAceContext doesn't register SAResultCallback for objects built in-process
%group AXBasicAceContextHook

%hook BasicAceContext

- (id)init
{
    self = %orig;
    if (!self) {
        return nil;
    }

    Class cb = objc_getClass("SAResultCallback");
    if (!cb) {
        return self;
    }

    if (![self respondsToSelector:@selector(addClass:forCommand:inGroup:)]) {
        return self;
    }

    @try {
        ((void (*)(id, SEL, Class, NSString*, NSString*))objc_msgSend)(self, @selector(addClass:forCommand:inGroup:),
                                                                       cb, @"ResultCallback", @"com.apple.ace.system");
    } @catch (NSException* e) {
        AX_LOG(@"failed to register SAResultCallback with BasicAceContext: %@", e.reason);
    }
    return self;
}

%end

%end

void AXInjectInstall(void)
{
    %init(AXBasicAceContextHook);
}
