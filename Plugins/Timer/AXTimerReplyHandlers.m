#import "AXTimerReplyHandlers.h"
#import "AXTimerIntent.h"
#import "AXTimerSynth.h"
#import "AXTimerPauseIntent.h"
#import "AXTimerResumeIntent.h"
#import "AssistantXPluginSDK.h"

#define AX_LOG(...) NSLog(@"[AX/TimerReply] " __VA_ARGS__)

static BOOL AXIsTimerCommand(id command, NSString **outClass) {
    NSString *cmdClass = command ? NSStringFromClass([command class]) : nil;
    if (outClass) *outClass = cmdClass;
    return [cmdClass isEqualToString:@"SATimerCancel"]
        || [cmdClass isEqualToString:@"SATimerPause"]
        || [cmdClass isEqualToString:@"SATimerResume"]
        || [cmdClass isEqualToString:@"SATimerGet"];
}

static BOOL AXTimerSetProbeHandler(id reply, id error, id command, void *ctx) {
    NSString *cmdClass = nil;
    AXIsTimerCommand(command, &cmdClass);
    if (![cmdClass isEqualToString:@"SATimerGet"]) return NO;
    return AXTimerIntentResolvePendingSetProbe(reply, error);
}

static BOOL AXTimerPauseProbeHandler(id reply, id error, id command, void *ctx) {
    NSString *cmdClass = nil;
    AXIsTimerCommand(command, &cmdClass);
    if (![cmdClass isEqualToString:@"SATimerGet"]) return NO;
    return AXTimerPauseIntentResolvePendingProbe(reply, error);
}

static BOOL AXTimerResumeProbeHandler(id reply, id error, id command, void *ctx) {
    NSString *cmdClass = nil;
    AXIsTimerCommand(command, &cmdClass);
    if (![cmdClass isEqualToString:@"SATimerGet"]) return NO;
    return AXTimerResumeIntentResolvePendingProbe(reply, error);
}

static BOOL AXTimerTranslatorHandler(id reply, id error, id command, void *ctx) {
    NSString *cmdClass = nil;
    if (!AXIsTimerCommand(command, &cmdClass)) return NO;

    AX_LOG(@"translate: cmd=%@ reply=%@ error=%@",
           cmdClass ?: @"(nil)",
           reply ? NSStringFromClass([reply class]) : @"(nil)",
           error ? NSStringFromClass([error class]) : @"(nil)");

    id addViews = AXBuildTimerReplyResponse(reply, error, command);
    if (!addViews) {
        AX_LOG(@"AXBuildTimerReplyResponse returned nil for %@; skipping",
               cmdClass);
        return YES;
    }

    NSString *refId = nil;
    @try { refId = [command valueForKey:@"refId"]; }
    @catch (NSException *e) {
        AX_LOG(@"command.refId KVC threw: %@", e.reason);
        return YES;
    }
    if (refId.length == 0) {
        AX_LOG(@"empty refId from command; skipping injection");
        return YES;
    }

    AX_LOG(@"injecting AddViews+RC for %@ refId=%@", cmdClass, refId);
    AXMarkRequestOutstanding(refId);
    AXInjectAceObject(addViews);
    id rc = AXSynthRequestCompleted(refId);
    if (rc) AXInjectAceObject(rc);
    return YES;
}

void AXTimerInstallReplyHandlers(void) {
    static BOOL installed = NO;
    if (installed) return;
    installed = YES;

    AXReplyRouterRegister(AXTimerSetProbeHandler,    NULL, 100, "timer.set-probe");
    AXReplyRouterRegister(AXTimerPauseProbeHandler,  NULL,  90, "timer.pause-probe");
    AXReplyRouterRegister(AXTimerResumeProbeHandler, NULL,  80, "timer.resume-probe");
    AXReplyRouterRegister(AXTimerTranslatorHandler,  NULL,  10, "timer.translator");
}