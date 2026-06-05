#import "AXTimerIntent.h"
#import "AXTimerSynth.h"
#import "AssistantXPluginSDK.h"
#import <pthread.h>

#define AX_LOG(...) NSLog(@"[AX/TimerIntent] " __VA_ARGS__)

@interface NSObject (AXAceObjectAccessorsTimerIntent)
- (NSString *)encodedClassName;
- (id)propertyForKey:(NSString *)key;
@end

static const NSInteger AX_TIMER_MIN_SECONDS = 10;
static const NSInteger AX_TIMER_MAX_SECONDS = (24 * 3600) - 1;  // 23:59:59
static BOOL              gWaitingForDuration = NO;
static pthread_mutex_t   gWaitLock           = PTHREAD_MUTEX_INITIALIZER;

static BOOL AXTakeWaitingForDuration(void) {
    pthread_mutex_lock(&gWaitLock);
    BOOL was = gWaitingForDuration;
    gWaitingForDuration = NO;
    pthread_mutex_unlock(&gWaitLock);
    return was;
}

static BOOL AXIsWaitingForDuration(void) {
    pthread_mutex_lock(&gWaitLock);
    BOOL was = gWaitingForDuration;
    pthread_mutex_unlock(&gWaitLock);
    return was;
}

static void AXSetWaitingForDuration(BOOL v) {
    pthread_mutex_lock(&gWaitLock);
    gWaitingForDuration = v;
    pthread_mutex_unlock(&gWaitLock);
}

static NSInteger        gPendingSetSeconds = 0;
static NSString *       gPendingSetRefId   = nil;
static pthread_mutex_t  gPendingSetLock    = PTHREAD_MUTEX_INITIALIZER;

static void AXArmPendingSet(NSInteger seconds, NSString *refId) {
    pthread_mutex_lock(&gPendingSetLock);
    gPendingSetSeconds = seconds;
    [gPendingSetRefId release];
    gPendingSetRefId = [refId copy];
    pthread_mutex_unlock(&gPendingSetLock);
    AX_LOG(@"armed pending set: %ld seconds, refId=%@", (long)seconds, refId);
}

static BOOL AXConsumePendingSet(NSInteger *outSeconds, NSString **outRefId) {
    pthread_mutex_lock(&gPendingSetLock);
    BOOL armed = (gPendingSetRefId != nil);
    if (outSeconds) *outSeconds = gPendingSetSeconds;
    if (outRefId)   *outRefId   = [[gPendingSetRefId retain] autorelease];
    gPendingSetSeconds = 0;
    [gPendingSetRefId release];
    gPendingSetRefId = nil;
    pthread_mutex_unlock(&gPendingSetLock);
    return armed;
}

@implementation AXTimerIntent

- (NSInteger)priority { return 15; }

// YES only in the prompt branch, so the mic reopens for the duration follow-up.
- (BOOL)listenAfterResponse { return AXIsWaitingForDuration(); }

static NSDictionary *AXWordToNumber(void) {
    static NSDictionary *map = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = [@{
            @"zero":@0, @"one":@1, @"two":@2, @"three":@3, @"four":@4,
            @"five":@5, @"six":@6, @"seven":@7, @"eight":@8, @"nine":@9,
            @"ten":@10, @"eleven":@11, @"twelve":@12, @"thirteen":@13,
            @"fourteen":@14, @"fifteen":@15, @"sixteen":@16,
            @"seventeen":@17, @"eighteen":@18, @"nineteen":@19,
            @"twenty":@20, @"thirty":@30, @"forty":@40, @"fifty":@50,
            @"sixty":@60,
        } retain];
    });
    return map;
}

static NSInteger AXReadNumberWords(NSArray *words, NSUInteger *idx) {
    NSDictionary *m = AXWordToNumber();
    NSInteger total = 0;
    NSUInteger i = *idx;
    while (i < words.count) {
        NSNumber *n = m[words[i]];
        if (!n) break;
        NSInteger v = n.integerValue;
        if (v < 10 && total > 0 && total % 10 == 0) {
            total += v;
        } else if (v >= 10 && v < 100 && total == 0) {
            total = v;
        } else if (total == 0) {
            total = v;
        } else {
            break;
        }
        i++;
    }
    *idx = i;
    return total;
}

static NSInteger AXSecondsFromText(NSString *text) {
    NSArray *words = [[text lowercaseString]
        componentsSeparatedByCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSInteger seconds = 0;
    NSUInteger i = 0;
    while (i < words.count) {
        if (AXWordToNumber()[words[i]]) {
            NSUInteger numStart = i;
            NSInteger n = AXReadNumberWords(words, &i);
            if (i >= words.count) break;
            NSString *unit = words[i];
            if ([unit hasPrefix:@"minute"])      { seconds += n * 60;   i++; }
            else if ([unit hasPrefix:@"second"]) { seconds += n;        i++; }
            else if ([unit hasPrefix:@"hour"])   { seconds += n * 3600; i++; }
            else                                 { i = numStart + 1; }
        } else {
            i++;
        }
    }
    return seconds;
}

- (id)responseForText:(NSString *)text refId:(NSString *)refId {
    NSString *lower = [text lowercaseString];

    BOOL wasWaiting = AXTakeWaitingForDuration();
    BOOL hasTimerWord = [lower rangeOfString:@"timer"].location != NSNotFound;
    BOOL hasSetVerb = [lower rangeOfString:@"set"].location   != NSNotFound
                   || [lower rangeOfString:@"start"].location != NSNotFound;
    if (!wasWaiting && !(hasTimerWord && hasSetVerb)) return nil;

    NSInteger seconds = AXSecondsFromText(lower);
    if (seconds <= 0) {
        if (wasWaiting) {
            AX_LOG(@"follow-up didn't parse as duration: \"%@\"", lower);
            return nil;
        }
        AXSetWaitingForDuration(YES);
        return AXSynthAddViewsWithUtterance(@"For how long?", refId);
    }
    if (seconds < AX_TIMER_MIN_SECONDS) {
        NSString *msg = [NSString stringWithFormat:
            @"Timers have to be at least %ld seconds.",
            (long)AX_TIMER_MIN_SECONDS];
        return AXSynthAddViewsWithUtterance(msg, refId);
    }
    if (seconds > AX_TIMER_MAX_SECONDS) {
        return AXSynthAddViewsWithUtterance(
            @"Timers can be at most 23 hours and 59 minutes.", refId);
    }

    id getCmd = AXSynthTimerGet(refId);
    if (!getCmd) {
        AX_LOG(@"SATimerGet unavailable; falling back to direct set");
        id timerSet = AXSynthTimerSet(seconds, refId);
        if (timerSet) AXInjectAceObject(timerSet);
        return AXBuildTimerSetSuccessResponse(seconds, refId);
    }
    AXInjectAceObject(getCmd);
    AXArmPendingSet(seconds, refId);
    return AXDeferredResponseSentinel();
}

@end

BOOL AXTimerIntentResolvePendingSetProbe(id reply, id error) {
    NSInteger desiredSeconds = 0;
    NSString *armedRefId = nil;
    if (!AXConsumePendingSet(&desiredSeconds, &armedRefId)) {
        return NO;
    }

    NSString *refId = AXInjectCurrentSpeechRefId() ?: armedRefId;

    NSString *replyEncoded = nil;
    if ([reply respondsToSelector:@selector(encodedClassName)]) {
        replyEncoded = [reply encodedClassName];
    }
    BOOL replyOk = (error == nil) && reply
                && ![replyEncoded isEqualToString:@"CommandFailed"];

    NSString *currentState = nil;
    if (replyOk && [reply respondsToSelector:@selector(propertyForKey:)]) {
        id v = [reply propertyForKey:@"timer"];
        if ([v isKindOfClass:[NSDictionary class]]) {
            NSDictionary *props = ((NSDictionary *)v)[@"properties"];
            if ([props isKindOfClass:[NSDictionary class]]) {
                NSString *s = props[@"state"];
                if ([s isKindOfClass:[NSString class]]) currentState = s;
            }
        }
    }

    BOOL timerActive = [currentState isEqualToString:@"Running"]
                    || [currentState isEqualToString:@"Paused"];

    AX_LOG(@"probe resolved: state=%@ -> %@",
           currentState ?: @"(nil)",
           timerActive ? @"prompt for replace" : @"direct set");

    AXMarkRequestOutstanding(refId);

    if (timerActive) {
        id setCmd        = AXSynthTimerSet(desiredSeconds, refId);
        id successView   = AXBuildTimerSetSuccessResponse(desiredSeconds, refId);
        id keepingView   = AXSynthAddViewsWithUtterance(
            @"OK, keeping the existing timer.", refId);
        id confirmRC     = AXSynthRequestCompleted(refId);
        id denyRC        = AXSynthRequestCompleted(refId);

        NSMutableArray *confirmCommands = [NSMutableArray array];
        if (setCmd)      [confirmCommands addObject:setCmd];
        if (successView) [confirmCommands addObject:successView];
        if (confirmRC)   [confirmCommands addObject:confirmRC];

        NSMutableArray *denyCommands = [NSMutableArray array];
        if (keepingView) [denyCommands addObject:keepingView];
        if (denyRC)      [denyCommands addObject:denyRC];

        NSString *question = [NSString stringWithFormat:
            @"There's already a timer running. Should I replace it with the new %@ timer?",
            AXFormatTimerDuration(desiredSeconds)];

        id prompt = AXSynthConfirmationResponse(question,
                                                 @"Replace",
                                                 @"Keep",
                                                 confirmCommands,
                                                 denyCommands,
                                                 refId);
        if (prompt) {
            AXInjectAceObject(prompt);
            return YES;
        }
        AX_LOG(@"confirmation unavailable; degrading to overwrite");
    }

    {
        id setCmd       = AXSynthTimerSet(desiredSeconds, refId);
        id successView  = AXBuildTimerSetSuccessResponse(desiredSeconds, refId);
        if (setCmd)      AXInjectAceObject(setCmd);
        if (successView) AXInjectAceObject(successView);
        id rc = AXSynthRequestCompleted(refId);
        if (rc) AXInjectAceObject(rc);
    }

    return YES;
}
