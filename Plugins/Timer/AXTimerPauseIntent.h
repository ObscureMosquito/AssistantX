#ifndef ASSISTANTX_AX_TIMER_PAUSE_INTENT_H
#define ASSISTANTX_AX_TIMER_PAUSE_INTENT_H

#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"

/** "Pause the timer" -- probes state, then injects SATimerPause. */
@interface AXTimerPauseIntent : NSObject <AXIntent>
@end

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Resolve the pre-pause SATimerGet probe: dispatch SATimerPause when
 * Running, else short-circuit ("already paused" / "no timer to pause").
 * NO if no probe pending (caller falls through to AXBuildTimerReplyResponse).
 */
BOOL AXTimerPauseIntentResolvePendingProbe(id reply, id error);

#ifdef __cplusplus
}
#endif

#endif
