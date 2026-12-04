#ifndef ASSISTANTX_AX_WEATHER_SYNTH_H
#define ASSISTANTX_AX_WEATHER_SYNTH_H

#import <Foundation/Foundation.h>

@class City;

BOOL AXWeatherUsesCelsius(void);

typedef NS_ENUM(NSInteger, AXWeatherView) {
    AXWeatherViewCurrent = 0,
    AXWeatherViewForecast,
};

@interface AXWeatherSynth : NSObject

+ (id)addViewsForCity:(City*)city view:(AXWeatherView)view refId:(NSString*)refId;

+ (id)addViewsForCity:(City*)city view:(AXWeatherView)view refId:(NSString*)refId note:(NSString*)note;

+ (id)failureAddViewsWithText:(NSString*)text refId:(NSString*)refId;

@end

#endif
