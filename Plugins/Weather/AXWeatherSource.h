#ifndef ASSISTANTX_AX_WEATHER_SOURCE_H
#define ASSISTANTX_AX_WEATHER_SOURCE_H

#import <Foundation/Foundation.h>

@class CLLocation;

@interface DayForecast : NSObject
- (NSString*)high;
- (NSString*)low;
- (unsigned)dayOfWeek;
- (unsigned)icon;
@end

@interface HourlyForecast : NSObject
- (int)conditionCode;
@end

@interface City : NSObject
- (NSString*)name;
- (NSString*)state;
- (NSString*)locationID;
- (NSString*)displayName;
- (NSString*)cityAndState;
- (NSString*)temperature;
- (NSArray*)dayForecasts;
- (NSArray*)hourlyForecasts;
- (unsigned)observationTime;
- (unsigned)sunriseTime;
- (unsigned)sunsetTime;
@end

NSArray* AXWeatherCities(City** localCity);

City* AXWeatherLocalCity(void);

void AXWeatherUpdateCity(City* city, NSTimeInterval timeout, void (^done)(void));

void AXWeatherFetchLocation(CLLocation* location, NSTimeInterval timeout, void (^done)(City* city, id error));

NSTimeInterval AXCityDataAge(City* city);

CLLocation* AXCityLocation(City* city);

BOOL AXCityNumber(id city, NSString* key, double* out);

NSInteger AXCityConditionCode(id city);

NSInteger AXHourlyForecastHour(id forecast);

NSString* AXHourlyForecastTemperature(id forecast);

#endif
