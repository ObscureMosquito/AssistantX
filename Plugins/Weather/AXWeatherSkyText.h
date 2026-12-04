#ifndef ASSISTANTX_AX_WEATHER_SKY_TEXT_H
#define ASSISTANTX_AX_WEATHER_SKY_TEXT_H

#import <Foundation/Foundation.h>
#import "AXWeatherRequest.h"
#import "AXWeatherSource.h"

#ifdef __cplusplus
extern "C" {
#endif

NSString* AXWeatherDayPhrase(AXWeatherRequest* request);

NSString* AXWeatherSunText(City* city, AXWeatherRequest* request, NSString* name);

NSString* AXWeatherMoonText(AXWeatherRequest* request);

#ifdef __cplusplus
}
#endif

#endif
