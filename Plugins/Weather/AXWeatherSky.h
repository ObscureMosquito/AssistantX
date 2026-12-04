#ifndef ASSISTANTX_AX_WEATHER_SKY_H
#define ASSISTANTX_AX_WEATHER_SKY_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef NS_ENUM(NSInteger, AXSunDay) {
    AXSunRisesAndSets = 0,
    AXSunAlwaysUp,
    AXSunAlwaysDown,
};

AXSunDay AXSunTimesUTC(NSInteger year, NSInteger month, NSInteger day, double latitude, double longitude,
                       double* outRise, double* outSet);

typedef NS_ENUM(NSInteger, AXMoonPhase) {
    AXMoonNew = 0,
    AXMoonWaxingCrescent,
    AXMoonFirstQuarter,
    AXMoonWaxingGibbous,
    AXMoonFull,
    AXMoonWaningGibbous,
    AXMoonLastQuarter,
    AXMoonWaningCrescent,
};

NSDate* AXMoonNext(NSDate* date, BOOL full);

AXMoonPhase AXMoonPhaseAt(NSDate* date);

#ifdef __cplusplus
}
#endif

#endif
