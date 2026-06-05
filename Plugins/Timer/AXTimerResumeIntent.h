#ifndef ASSISTANTX_AX_TIMER_RESUME_INTENT_H
#define ASSISTANTX_AX_TIMER_RESUME_INTENT_H

#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"

/** "Resume the timer" -- probes state, then injects SATimerResume. */
@interface AXTimerResumeIntent : NSObject <AXIntent>
@end

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Resolve the pre-resume SATimerGet probe: dispatch SATimerResume when
 * Paused, else short-circuit ("already running" / "no timer to resume").
 */
BOOL AXTimerResumeIntentResolvePendingProbe(id reply, id error);

#ifdef __cplusplus
}
#endif

#endif
