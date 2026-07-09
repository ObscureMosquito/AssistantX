#ifndef ASSISTANTX_AX_WEATHER_SYNTH_H
#define ASSISTANTX_AX_WEATHER_SYNTH_H

#import <Foundation/Foundation.h>

@class City;

/** Which weather UI the snippet renders. */
typedef NS_ENUM(NSInteger, AXWeatherView) {
    AXWeatherViewCurrent = 0,   // current conditions + hourly strip ("HOURLY")
    AXWeatherViewForecast,      // week-at-a-glance ("DAILY")
};

/**
 * Builds the weather AceObjects for the offline assistant, ported from the
 * pre-refactor WXSiriResponseBuilder. Uses the host SAObject builders
 * (AXCreateSAObject/AXBuildAddViews/...), so it carries no Siri plumbing of
 * its own. All methods return autoreleased objects (or nil on failure).
 */
@interface AXWeatherSynth : NSObject

/**
 * The full SAUIAddViews for a resolved city: spoken utterance + weather
 * snippet (current-conditions or forecast per `view`). Returns nil if the
 * city has no usable forecast data (caller shows the failure utterance).
 */
+ (id)addViewsForCity:(City *)city
                 view:(AXWeatherView)view
                refId:(NSString *)refId;

/** A plain spoken-error AddViews (no snippet) for the failure path. */
+ (id)failureAddViewsWithText:(NSString *)text refId:(NSString *)refId;

/**
 * "Which one?" AddViews: a prompt utterance + a SAUIDisambiguationList of
 * the candidate cities. Each list item's selectionText is "weather in
 * <city>" so a spoken pick re-enters as a normal query, and the row index
 * maps to `cities` for tap routing.
 */
+ (id)disambiguationAddViewsWithCities:(NSArray *)cities
                                prompt:(NSString *)prompt
                                 refId:(NSString *)refId;

@end

#endif
