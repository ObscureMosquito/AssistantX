#import "AXTimerResumeIntent.h"
#import "AXTimerSynth.h"
#import "AssistantXPluginSDK.h"
#import <pthread.h>

#define AX_LOG(...) NSLog(@"[AX/TimerResume] " __VA_ARGS__)

@interface NSObject (AXAceObjectAccessorsTimerResume)
- (NSString *)encodedClassName;
- (id)propertyForKey:(NSString *)key;
@end

static NSString *       gPendingResumeRefId = nil;
static pthread_mutex_t  gPendingResumeLock  = PTHREAD_MUTEX_INITIALIZER;

static void AXArmPendingResume(NSString *refId) {
    pthread_mutex_lock(&gPendingResumeLock);
    [gPendingResumeRefId release];
    gPendingResumeRefId = [refId copy];
    pthread_mutex_unlock(&gPendingResumeLock);
    AX_LOG(@"armed pending resume: refId=%@", refId);
}

static BOOL AXConsumePendingResume(NSString **outRefId) {
    pthread_mutex_lock(&gPendingResumeLock);
    BOOL armed = (gPendingResumeRefId != nil);
    if (outRefId) *outRefId = [[gPendingResumeRefId retain] autorelease];
    [gPendingResumeRefId release];
    gPendingResumeRefId = nil;
    pthread_mutex_unlock(&gPendingResumeLock);
    return armed;
}

@implementation AXTimerResumeIntent

- (NSInteger)priority { return 20; }

- (id)responseForText:(NSString *)text refId:(NSString *)refId {
    NSString *lower = [text lowercaseString];
    if ([lower rangeOfString:@"timer"].location == NSNotFound) return nil;
    if ([lower rangeOfString:@"resume"].location == NSNotFound) return nil;

    id getCmd = AXSynthTimerGet(refId);
    if (!getCmd) {
        AX_LOG(@"SATimerGet unavailable; falling back to direct resume");
        id resumeCmd = AXSynthTimerResume(refId);
        if (resumeCmd) AXInjectAceObject(resumeCmd);
        return AXDeferredResponseSentinel();
    }
    AXInjectAceObject(getCmd);
    AXArmPendingResume(refId);
    return AXDeferredResponseSentinel();
}

@end

BOOL AXTimerResumeIntentResolvePendingProbe(id reply, id error) {
    NSString *armedRefId = nil;
    if (!AXConsumePendingResume(&armedRefId)) return NO;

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

    if ([currentState isEqualToString:@"Paused"]) {
        id resumeCmd = AXSynthTimerResume(refId);
        if (resumeCmd) AXInjectAceObject(resumeCmd);
        return YES;
    }

    AXMarkRequestOutstanding(refId);

    NSString *spoken;
    if ([currentState isEqualToString:@"Running"]) {
        spoken = (remainingSecs > 0)
            ? [NSString stringWithFormat:
                @"Your timer is already running, %@ left.",
                AXFormatTimerDuration(remainingSecs)]
            : @"Your timer is already running.";
    } else {
        spoken = @"There's no timer to resume.";
    }

    id resp = AXSynthAddViewsWithUtterance(spoken, refId);
    if (resp) AXInjectAceObject(resp);
    id rc = AXSynthRequestCompleted(refId);
    if (rc) AXInjectAceObject(rc);
    return YES;
}
