#ifndef ASSISTANTX_AX_TIMER_CANCEL_INTENT_H
#define ASSISTANTX_AX_TIMER_CANCEL_INTENT_H

#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"

/** "Cancel/stop the timer" -- injects SATimerCancel. */
@interface AXTimerCancelIntent : NSObject <AXIntent>
@end

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Consume the verb that triggered the pending cancel (@"cancel"/@"stop"/
 * @"reset"), or nil. Lets AXBuildTimerReplyResponse vary the phrasing.
 */
NSString *AXTimerCancelTakePendingVerb(void);

#ifdef __cplusplus
}
#endif

#endif
