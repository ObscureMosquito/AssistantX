#ifndef ASSISTANTX_AX_WEATHER_INTENT_H
#define ASSISTANTX_AX_WEATHER_INTENT_H

#import <Foundation/Foundation.h>
#import "AXIntent.h"

/**
 * Weather intent: current conditions and forecast, offline, from the user's
 * Weather-app locations via the iOS 6 Weather.framework. Makes a real network
 * request (City update) when data is stale, so it answers asynchronously
 * (returns AXDeferredResponseSentinel and injects the snippet on completion).
 */
@interface AXWeatherIntent : NSObject <AXIntent>

/** Re-run a weather query for the city at `index` in the last disambiguation
 *  list (called by the SpringBoard tap-routing bridge). Safe to call from any
 *  thread. Returns NO if there is no pending disambiguation. */
+ (BOOL)resolveDisambiguationSelectionAtIndex:(NSInteger)index;

@end

#endif
