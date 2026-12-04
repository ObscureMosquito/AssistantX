#ifndef ASSISTANTX_AX_WEATHER_REQUEST_H
#define ASSISTANTX_AX_WEATHER_REQUEST_H

#import <Foundation/Foundation.h>
#import "AXWeatherSynth.h"

typedef NS_ENUM(NSInteger, AXWeatherInsight) {
    AXWeatherInsightGeneral = 0,
    AXWeatherInsightRain,
    AXWeatherInsightTemperature,
    AXWeatherInsightSun,
    AXWeatherInsightClouds,
    AXWeatherInsightSnow,
    AXWeatherInsightFog,
    AXWeatherInsightWind,
    AXWeatherInsightHumidity,
    AXWeatherInsightSunrise,
    AXWeatherInsightSunset,
    AXWeatherInsightDaylight,
    AXWeatherInsightMoon,
    AXWeatherInsightJacket,
};

typedef NS_ENUM(NSInteger, AXWeatherExtreme) {
    AXWeatherExtremeNone = 0,
    AXWeatherExtremeHigh,
    AXWeatherExtremeLow,
};

typedef NS_ENUM(NSInteger, AXWeatherSunAsk) {
    AXWeatherSunAskWhen = 0,
    AXWeatherSunAskAlready,
    AXWeatherSunAskUntil,
};

typedef NS_ENUM(NSInteger, AXWeatherMoonAsk) {
    AXWeatherMoonAskPhase = 0,
    AXWeatherMoonAskFullTonight,
    AXWeatherMoonAskNextFull,
    AXWeatherMoonAskNextNew,
};

@interface AXWeatherRequest : NSObject

@property (nonatomic, assign) AXWeatherInsight insight;
@property (nonatomic, assign) AXWeatherView view;
@property (nonatomic, copy) NSString* place;
@property (nonatomic, assign) NSInteger dayOffset;
@property (nonatomic, assign) BOOL tonight;
@property (nonatomic, assign) AXWeatherExtreme extreme;
@property (nonatomic, assign) AXWeatherSunAsk sunAsk;
@property (nonatomic, assign) AXWeatherMoonAsk moonAsk;
@property (nonatomic, copy) NSString* pickedLocationID;
@property (nonatomic, copy) NSString* pickedTitle;

@end

NSString* AXWeatherPickToken(AXWeatherRequest* request, NSString* locationID, NSString* title);

AXWeatherRequest* AXWeatherRequestFromPickToken(NSString* text);

#endif
