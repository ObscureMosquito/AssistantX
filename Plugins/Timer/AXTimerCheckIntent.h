#ifndef ASSISTANTX_AX_TIMER_CHECK_INTENT_H
#define ASSISTANTX_AX_TIMER_CHECK_INTENT_H

#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"

/** "How long is left" -- side-injects SATimerGet and renders the reply. */
@interface AXTimerCheckIntent : NSObject <AXIntent>
@end

#endif
