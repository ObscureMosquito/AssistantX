#import "AXTimerIntent.h"
#import "AXTimerSynth.h"
#import "AXTimerRequest.h"
#import "AssistantXPluginSDK.h"
#import <pthread.h>

#define AX_LOG(...) AXPluginLogf("Timer", __VA_ARGS__)
#define AX_TIMER_TIMEOUT 10.0

static const NSInteger AX_TIMER_MIN_SECONDS = 10;
static const NSInteger AX_TIMER_MAX_SECONDS = (24 * 3600) - 1;

static BOOL gWaitingForDuration = NO;
static pthread_mutex_t gWaitLock = PTHREAD_MUTEX_INITIALIZER;

static BOOL AXWaitingForDuration(BOOL clear)
{
    pthread_mutex_lock(&gWaitLock);
    BOOL was = gWaitingForDuration;
    if (clear) {
        gWaitingForDuration = NO;
    }

    pthread_mutex_unlock(&gWaitLock);
    return was;
}

static void AXSetWaitingForDuration(BOOL waiting)
{
    pthread_mutex_lock(&gWaitLock);
    gWaitingForDuration = waiting;
    pthread_mutex_unlock(&gWaitLock);
}

static void AXSetTimer(NSInteger seconds, NSString* refId)
{
    id set = AXSynthTimerSet(seconds, refId);
    if (!set) {
        AXTimerSay(AXLocalizedString(@"failed"), AXTimerStateUnknown, 0, refId);
        return;
    }

    AXSendCommand(set, AX_TIMER_TIMEOUT, ^(id reply) {
        if (AXReplyFailed(reply)) {
            AXTimerSay(AXLocalizedString(@"failed"), AXTimerStateUnknown, 0, refId);
            return;
        }

        AXTimerSay([NSString stringWithFormat:AXLocalizedString(@"set.done"), AXFormatTimerDuration(seconds)],
                   AXTimerStateRunning, seconds, refId);
    });
}

static void AXAskToReplace(NSInteger seconds, NSString* refId)
{
    NSMutableArray *yes = [NSMutableArray array], *no = [NSMutableArray array];
    id set = AXSynthTimerSet(seconds, refId);
    id done = AXBuildTimerSetSuccessResponse(seconds, refId);
    id kept = AXSynthAddViewsWithUtterance(AXLocalizedString(@"set.replace.kept"), refId);
    id rc1 = AXSynthRequestCompleted(refId), rc2 = AXSynthRequestCompleted(refId);
    if (set) {
        [yes addObject:set];
    }

    if (done) {
        [yes addObject:done];
    }

    if (rc1) {
        [yes addObject:rc1];
    }

    if (kept) {
        [no addObject:kept];
    }

    if (rc2) {
        [no addObject:rc2];
    }

    NSString* question =
        [NSString stringWithFormat:AXLocalizedString(@"set.replace.question"), AXFormatTimerDuration(seconds)];
    id prompt = set ? AXSynthConfirmationResponse(question, AXLocalizedString(@"set.replace.confirm"),
                                                  AXLocalizedString(@"set.replace.deny"), yes, no, refId)
                    : nil;
    if (prompt) {
        AXInjectAceObject(prompt);
    } else {
        AXSetTimer(seconds, refId);
    }
}

@implementation AXTimerIntent

- (NSInteger)priority
{
    return 15;
}

- (BOOL)listenAfterResponse
{
    return AXWaitingForDuration(NO);
}

- (void)contextCleared
{
    AXSetWaitingForDuration(NO);
}

- (NSDictionary*)parsers
{
    return AXTimerParsers();
}

- (id)responseForRequest:(id)request refId:(NSString*)refId
{
    BOOL wasWaiting = AXWaitingForDuration(YES);
    if (![request isKindOfClass:[AXTimerRequest class]]) {
        return nil;
    }

    AXTimerRequest* req = request;
    BOOL answers = wasWaiting && req.onlyDuration;
    if (!answers && req.action != AXTimerActionSet) {
        return nil;
    }

    NSInteger seconds = req.seconds;
    if (seconds <= 0) {
        AXSetWaitingForDuration(YES);
        return AXSynthAddViewsWithUtterance(AXLocalizedString(@"set.ask"), refId);
    }

    if (seconds < AX_TIMER_MIN_SECONDS) {
        return AXSynthAddViewsWithUtterance(
            [NSString stringWithFormat:AXLocalizedString(@"set.too.short"), (long)AX_TIMER_MIN_SECONDS], refId);
    }

    if (seconds > AX_TIMER_MAX_SECONDS) {
        return AXSynthAddViewsWithUtterance(AXLocalizedString(@"set.too.long"), refId);
    }

    id get = AXSynthTimerGet(refId);
    if (!get) {
        AXSetTimer(seconds, refId);
        return AXDeferredResponseSentinel();
    }

    AXSendCommand(get, AX_TIMER_TIMEOUT, ^(id reply) {
        AXTimerStateKind state = AXTimerStateOfReply(reply, NULL);
        AX_LOG(@"setting %lds over a timer in state %ld", (long)seconds, (long)state);
        if (state == AXTimerStateRunning || state == AXTimerStatePaused) {
            AXAskToReplace(seconds, refId);
        } else {
            AXSetTimer(seconds, refId);
        }
    });
    return AXDeferredResponseSentinel();
}

@end
