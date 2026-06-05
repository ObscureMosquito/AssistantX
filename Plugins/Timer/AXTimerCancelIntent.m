#import "AXTimerCancelIntent.h"
#import "AXTimerSynth.h"
#import "AssistantXPluginSDK.h"
#import <pthread.h>

static NSString       *gPendingCancelVerb = nil;
static pthread_mutex_t gCancelVerbLock    = PTHREAD_MUTEX_INITIALIZER;

NSString *AXTimerCancelTakePendingVerb(void) {
    pthread_mutex_lock(&gCancelVerbLock);
    NSString *v = [gPendingCancelVerb autorelease];
    gPendingCancelVerb = nil;
    pthread_mutex_unlock(&gCancelVerbLock);
    return v;
}

static void AXSetPendingCancelVerb(NSString *verb) {
    pthread_mutex_lock(&gCancelVerbLock);
    [gPendingCancelVerb release];
    gPendingCancelVerb = [verb copy];
    pthread_mutex_unlock(&gCancelVerbLock);
}

@implementation AXTimerCancelIntent

- (NSInteger)priority { return 20; }

- (id)responseForText:(NSString *)text refId:(NSString *)refId {
    NSString *lower = [text lowercaseString];
    if ([lower rangeOfString:@"timer"].location == NSNotFound) return nil;

    NSString *verb = nil;
    if      ([lower rangeOfString:@"reset"].location  != NSNotFound) verb = @"reset";
    else if ([lower rangeOfString:@"cancel"].location != NSNotFound) verb = @"cancel";
    else if ([lower rangeOfString:@"stop"].location   != NSNotFound) verb = @"stop";
    if (!verb) return nil;

    AXSetPendingCancelVerb(verb);
    id cmd = AXSynthTimerCancel(refId);
    if (cmd) AXInjectAceObject(cmd);
    return AXDeferredResponseSentinel();
}

@end
