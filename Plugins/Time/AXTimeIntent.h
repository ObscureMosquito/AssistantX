#ifndef ASSISTANTX_AX_TIME_INTENT_H
#define ASSISTANTX_AX_TIME_INTENT_H

#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"

/** Handles time/date queries; builds an utterance + native SAClockSnippet. */
@interface AXTimeIntent : NSObject <AXIntent>
@end

#endif
