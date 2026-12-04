#import "AXTimerActionIntent.h"
#import "AXTimerSynth.h"
#import "AXTimerRequest.h"
#import "AssistantXPluginSDK.h"

#define AX_TIMER_TIMEOUT 10.0

static void AXSay(NSString* key, NSString* refId)
{
    AXTimerSay(AXLocalizedString(key), AXTimerStateUnknown, 0, refId);
}

static void AXSayTime(NSString* key, NSInteger seconds, AXTimerStateKind state, NSString* refId)
{
    AXTimerSay([NSString stringWithFormat:AXLocalizedString(key), AXFormatTimerDuration(seconds)], state, seconds,
               refId);
}

static NSString* AXCancelKey(BOOL done, AXTimerCancelKind kind)
{
    NSString* word = kind == AXTimerCancelKindReset ? @"reset" : kind == AXTimerCancelKindStop ? @"stop" : @"cancel";
    return [NSString stringWithFormat:@"cancel.%@.%@", done ? @"done" : @"none", word];
}

static void AXCancel(AXTimerStateKind state, AXTimerCancelKind kind, NSString* refId)
{
    BOOL active = state == AXTimerStateRunning || state == AXTimerStatePaused;
    id cancel = active ? AXSynthTimerCancel(refId) : nil;
    if (!cancel) {
        AXSay(AXCancelKey(NO, kind), refId);
        return;
    }

    AXSendCommand(cancel, AX_TIMER_TIMEOUT, ^(id reply) {
        AXSay(AXReplyFailed(reply) ? @"failed" : AXCancelKey(YES, kind), refId);
    });
}

static void AXCheck(AXTimerStateKind state, NSInteger seconds, NSString* refId)
{
    if (state == AXTimerStateRunning) {
        AXSayTime(@"check.running", seconds, state, refId);
    } else if (state == AXTimerStatePaused) {
        AXSayTime(@"check.paused", seconds, AXTimerStateUnknown, refId);
    } else {
        AXSay(@"check.none", refId);
    }
}

static void AXPause(AXTimerStateKind state, NSInteger seconds, NSString* refId)
{
    if (state == AXTimerStatePaused) {
        if (seconds > 0) {
            AXSayTime(@"pause.already.at", seconds, AXTimerStateUnknown, refId);
        } else {
            AXSay(@"pause.already", refId);
        }

        return;
    }

    id pause = state == AXTimerStateRunning ? AXSynthTimerPause(refId) : nil;
    if (!pause) {
        AXSay(@"pause.none", refId);
        return;
    }

    AXSendCommand(pause, AX_TIMER_TIMEOUT, ^(id reply) {
        AXSay(AXReplyFailed(reply) ? @"failed" : @"pause.done", refId);
    });
}

static void AXResume(AXTimerStateKind state, NSInteger seconds, NSString* refId)
{
    if (state == AXTimerStateRunning) {
        if (seconds > 0) {
            AXSayTime(@"resume.already.left", seconds, AXTimerStateUnknown, refId);
        } else {
            AXSay(@"resume.already", refId);
        }

        return;
    }

    id resume = state == AXTimerStatePaused ? AXSynthTimerResume(refId) : nil;
    if (!resume) {
        AXSay(@"resume.none", refId);
        return;
    }

    AXSendCommand(resume, AX_TIMER_TIMEOUT, ^(id reply) {
        if (AXReplyFailed(reply)) {
            AXSay(@"failed", refId);
            return;
        }

        NSInteger left = 0;
        AXTimerStateOfReply(reply, &left);
        if (left <= 0) {
            left = seconds;
        }

        if (left > 0) {
            AXSayTime(@"resume.done.left", left, AXTimerStateRunning, refId);
        } else {
            AXTimerSay(AXLocalizedString(@"resume.done"), AXTimerStateRunning, 0, refId);
        }
    });
}

@implementation AXTimerActionIntent

- (NSInteger)priority
{
    return 20;
}

- (NSDictionary*)parsers
{
    return AXTimerParsers();
}

- (id)responseForRequest:(id)request refId:(NSString*)refId
{
    if (![request isKindOfClass:[AXTimerRequest class]]) {
        return nil;
    }

    AXTimerAction action = ((AXTimerRequest*)request).action;
    AXTimerCancelKind kind = ((AXTimerRequest*)request).cancelKind;
    if (action != AXTimerActionCheck && action != AXTimerActionPause && action != AXTimerActionResume &&
        action != AXTimerActionCancel) {
        return nil;
    }

    id get = AXSynthTimerGet(refId);
    if (!get) {
        return AXSynthAddViewsWithUtterance(AXLocalizedString(@"failed"), refId);
    }

    AXSendCommand(get, AX_TIMER_TIMEOUT, ^(id reply) {
        NSInteger seconds = 0;
        AXTimerStateKind state = AXTimerStateOfReply(reply, &seconds);
        if (action == AXTimerActionCheck) {
            AXCheck(state, seconds, refId);
        } else if (action == AXTimerActionPause) {
            AXPause(state, seconds, refId);
        } else if (action == AXTimerActionResume) {
            AXResume(state, seconds, refId);
        } else {
            AXCancel(state, kind, refId);
        }
    });
    return AXDeferredResponseSentinel();
}

@end
