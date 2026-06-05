#ifndef ASSISTANTX_AX_TIMER_INTENT_H
#define ASSISTANTX_AX_TIMER_INTENT_H

#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"

/** "Set a timer for N minutes" -- injects SATimerSet for the daemon's plugin. */
@interface AXTimerIntent : NSObject <AXIntent>
@end

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Resolve the pre-set SATimerGet probe. Returns NO if no probe is
 * pending (caller falls through to AXBuildTimerReplyResponse). Returns
 * YES after consuming the reply: either prompts to replace a running
 * timer or sets directly. Closes the turn with SARequestCompleted itself.
 */
BOOL AXTimerIntentResolvePendingSetProbe(id reply, id error);

#ifdef __cplusplus
}
#endif

#endif
