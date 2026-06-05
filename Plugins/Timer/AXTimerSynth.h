/**
 * Ace-object synthesis for com.apple.ace.timer plus the plugin-reply ->
 * SAUIAddViews translator. Offline, we play the server's role: the
 * follow-up intents side-inject SATimer{Cancel,Pause,Resume,Get} and the
 * _handleServiceReply: hook translates the *Completed reply into AddViews.
 *
 * Server-protocol shapes (verified in SAObjects.framework):
 *   SATimerObject:  timerValue:NSNumber, state:NSString
 *                   (Running|Paused|Stopped|Undefined)
 *   SATimerSet:     timer:SATimerObject (+ refId)
 *   SATimer{Cancel,Pause,Resume,Get}: refId only
 *   SATimer{...}Completed: timer:SATimerObject (cancel carries none)
 *   SATimerSnippet: timers:NSArray<SATimerObject>
 */

#ifndef ASSISTANTX_AX_TIMER_SYNTH_H
#define ASSISTANTX_AX_TIMER_SYNTH_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef NS_ENUM(NSInteger, AXTimerStateKind) {
    AXTimerStateUnknown = 0,   // no timer / unrecognized state
    AXTimerStateRunning,
    AXTimerStatePaused,
    AXTimerStateStopped,
};

/** Set: carries timer:SATimerObject with state="Running". */
id AXSynthTimerSet(NSInteger seconds, NSString *refId);

/** Payload-less action commands (just refId). */
id AXSynthTimerCancel(NSString *refId);
id AXSynthTimerPause(NSString *refId);
id AXSynthTimerResume(NSString *refId);
id AXSynthTimerGet(NSString *refId);

/**
 * Utterance + SATimerSnippet for the given state/seconds.
 * AXTimerStateUnknown skips the snippet (utterance-only).
 */
id AXSynthTimerStateResponse(AXTimerStateKind state, NSInteger seconds,
                              NSString *spokenText, NSString *refId);

/** Spoken duration: "1 hour 5 minutes 30 seconds", "30 seconds". */
NSString *AXFormatTimerDuration(NSInteger seconds);

/** "Your <N> timer is set." utterance + a running-state snippet. */
id AXBuildTimerSetSuccessResponse(NSInteger seconds, NSString *refId);

/**
 * Translate a timer plugin reply into the visible AddViews; nil if
 * `command` isn't a recognized SATimer{Cancel,Pause,Resume,Get}.
 * Failure paths (error, SACommandFailed, or nil reply) produce
 * utterance-only "There's no timer to ..." messages.
 */
id AXBuildTimerReplyResponse(id reply, id error, id command);

#ifdef __cplusplus
}
#endif

#endif
