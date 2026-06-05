#import "AXTimerPauseIntent.h"
#import "AXTimerSynth.h"
#import "AssistantXPluginSDK.h"
#import <pthread.h>

#define AX_LOG(...) NSLog(@"[AX/TimerPause] " __VA_ARGS__)

@interface NSObject (AXAceObjectAccessorsTimerPause)
- (NSString *)encodedClassName;
- (id)propertyForKey:(NSString *)key;
@end

static NSString *       gPendingPauseRefId = nil;
static pthread_mutex_t  gPendingPauseLock  = PTHREAD_MUTEX_INITIALIZER;

static void AXArmPendingPause(NSString *refId) {
    pthread_mutex_lock(&gPendingPauseLock);
    [gPendingPauseRefId release];
    gPendingPauseRefId = [refId copy];
    pthread_mutex_unlock(&gPendingPauseLock);
    AX_LOG(@"armed pending pause: refId=%@", refId);
}

static BOOL AXConsumePendingPause(NSString **outRefId) {
    pthread_mutex_lock(&gPendingPauseLock);
    BOOL armed = (gPendingPauseRefId != nil);
    if (outRefId) *outRefId = [[gPendingPauseRefId retain] autorelease];
    [gPendingPauseRefId release];
    gPendingPauseRefId = nil;
    pthread_mutex_unlock(&gPendingPauseLock);
    return armed;
}

@implementation AXTimerPauseIntent

- (NSInteger)priority { return 20; }

- (id)responseForText:(NSString *)text refId:(NSString *)refId {
    NSString *lower = [text lowercaseString];
    if ([lower rangeOfString:@"timer"].location == NSNotFound) return nil;
    if ([lower rangeOfString:@"pause"].location == NSNotFound) return nil;

    id getCmd = AXSynthTimerGet(refId);
    if (!getCmd) {
        AX_LOG(@"SATimerGet unavailable; falling back to direct pause");
        id pauseCmd = AXSynthTimerPause(refId);
        if (pauseCmd) AXInjectAceObject(pauseCmd);
        return AXDeferredResponseSentinel();
    }
    AXInjectAceObject(getCmd);
    AXArmPendingPause(refId);
    return AXDeferredResponseSentinel();
}

@end

BOOL AXTimerPauseIntentResolvePendingProbe(id reply, id error) {
    NSString *armedRefId = nil;
    if (!AXConsumePendingPause(&armedRefId)) return NO;

    NSString *refId = AXInjectCurrentSpeechRefId() ?: armedRefId;

    NSString *replyEncoded = nil;
    if ([reply respondsToSelector:@selector(encodedClassName)]) {
        replyEncoded = [reply encodedClassName];
    }
    BOOL replyOk = (error == nil) && reply
                && ![replyEncoded isEqualToString:@"CommandFailed"];

    NSString *currentState  = nil;
    NSInteger remainingSecs = 0;
    if (replyOk && [reply respondsToSelector:@selector(propertyForKey:)]) {
        id v = [reply propertyForKey:@"timer"];
        if ([v isKindOfClass:[NSDictionary class]]) {
            NSDictionary *props = ((NSDictionary *)v)[@"properties"];
            if ([props isKindOfClass:[NSDictionary class]]) {
                NSString *s = props[@"state"];
                if ([s isKindOfClass:[NSString class]]) currentState = s;
                NSNumber *n = props[@"timerValue"];
                if ([n isKindOfClass:[NSNumber class]]) {
                    remainingSecs = [n integerValue];
                }
            }
        }
    }

    AX_LOG(@"probe resolved: state=%@ remaining=%lds",
           currentState ?: @"(nil)", (long)remainingSecs);

    if ([currentState isEqualToString:@"Running"]) {
        id pauseCmd = AXSynthTimerPause(refId);
        if (pauseCmd) AXInjectAceObject(pauseCmd);
        return YES;
    }

    AXMarkRequestOutstanding(refId);

    NSString *spoken;
    if ([currentState isEqualToString:@"Paused"]) {
        spoken = (remainingSecs > 0)
            ? [NSString stringWithFormat:
                @"Your timer is already paused at %@.",
                AXFormatTimerDuration(remainingSecs)]
            : @"Your timer is already paused.";
    } else {
        spoken = @"There's no timer to pause.";
    }

    id resp = AXSynthAddViewsWithUtterance(spoken, refId);
    if (resp) AXInjectAceObject(resp);
    id rc = AXSynthRequestCompleted(refId);
    if (rc) AXInjectAceObject(rc);
    return YES;
}
