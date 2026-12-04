#ifndef ASSISTANTX_AX_TIMER_SYNTH_H
#define ASSISTANTX_AX_TIMER_SYNTH_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef NS_ENUM(NSInteger, AXTimerStateKind) {
    AXTimerStateUnknown = 0,
    AXTimerStateRunning,
    AXTimerStatePaused,
    AXTimerStateStopped,
};

id AXSynthTimerSet(NSInteger seconds, NSString* refId);

id AXSynthTimerCancel(NSString* refId);
id AXSynthTimerPause(NSString* refId);
id AXSynthTimerResume(NSString* refId);
id AXSynthTimerGet(NSString* refId);

id AXSynthTimerStateResponse(AXTimerStateKind state, NSInteger seconds, NSString* spokenText, NSString* refId);

NSString* AXFormatTimerDuration(NSInteger seconds);

id AXBuildTimerSetSuccessResponse(NSInteger seconds, NSString* refId);

AXTimerStateKind AXTimerStateOfReply(id reply, NSInteger* outSeconds);

void AXTimerSay(NSString* spoken, AXTimerStateKind state, NSInteger seconds, NSString* refId);

#ifdef __cplusplus
}
#endif

#endif
