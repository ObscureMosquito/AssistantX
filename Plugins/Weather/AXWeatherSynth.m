#import "AXWeatherSynth.h"
#import "AXWeatherSource.h"
#import "AssistantXPluginSDK.h"
#import <CoreFoundation/CoreFoundation.h>

#define AX_LOG(...) AXPluginLogf("Weather", __VA_ARGS__)

static NSString* SafeString(NSString* s)
{
    if (!s || (id)s == [NSNull null]) {
        return @"";
    }

    return s;
}

BOOL AXWeatherUsesCelsius(void)
{
    NSString* unit = AXAssistantData()[@"temperatureUnit"];
    if ([unit isKindOfClass:[NSString class]] && unit.length > 0) {
        return [unit rangeOfString:@"celsius" options:NSCaseInsensitiveSearch].location != NSNotFound;
    }

    NSNumber* metric = [[NSLocale currentLocale] objectForKey:NSLocaleUsesMetricSystem];
    return [metric boolValue];
}

@implementation AXWeatherSynth

+ (NSString*)hhmmString:(unsigned)hhmm
{
    return [NSString stringWithFormat:@"%02u:%02u", hhmm / 100, hhmm % 100];
}

+ (NSUInteger)dayIconForCode:(NSUInteger)code isDay:(BOOL)isDay
{
    if (!isDay) {
        return code;
    }

    switch (code) {
    case 27:
        return 28;
    case 29:
        return 30;
    case 31:
        return 32;
    case 33:
        return 34;
    default:
        return code;
    }
}

+ (id)conditionWithCode:(NSUInteger)code
{
    id c = AXCreateSAObject(@"SAWeatherCondition");
    if (!c) {
        return nil;
    }

    [c setValue:@(code) forKey:@"conditionCodeIndex"];
    return c;
}

+ (id)locationForCity:(City*)city
{
    id loc = AXCreateSAObject(@"SAWeatherLocation");
    if (!loc) {
        return nil;
    }

    [loc setValue:SafeString([city name]) forKey:@"city"];
    [loc setValue:SafeString([city state]) forKey:@"stateCode"];
    [loc setValue:SafeString([city locationID]) forKey:@"locationId"];
    return loc;
}

+ (id)unitsForCelsius:(BOOL)celsius
{
    id u = AXCreateSAObject(@"SAWeatherUnits");
    if (!u) {
        return nil;
    }

    [u setValue:(celsius ? @"Celsius" : @"Fahrenheit") forKey:@"temperatureUnits"];
    return u;
}

+ (id)currentConditionsForCity:(City*)city
{
    id cur = AXCreateSAObject(@"SAWeatherCurrentConditions");
    if (!cur) {
        return nil;
    }

    unsigned obs = [city observationTime];
    unsigned rise = [city sunriseTime];
    unsigned set = [city sunsetTime];
    BOOL isDay = YES;
    if (rise > 0 && set > 0 && obs > 0) {
        isDay = (obs >= rise && obs < set);
    }

    NSInteger rawCode = AXCityConditionCode(city);
    NSUInteger icon = [self dayIconForCode:(NSUInteger)(rawCode < 0 ? 0 : rawCode) isDay:isDay];
    [cur setValue:[self conditionWithCode:icon] forKey:@"condition"];

    NSString* temp = SafeString([city temperature]);
    [cur setValue:[NSString stringWithFormat:@"%d", [temp intValue]] forKey:@"temperature"];

    [cur setValue:[self hhmmString:obs] forKey:@"timeOfObservation"];
    [cur setValue:[self hhmmString:rise] forKey:@"sunrise"];
    [cur setValue:[self hhmmString:set] forKey:@"sunset"];

    [cur setValue:[[NSTimeZone localTimeZone] name] forKey:@"timeZone"];

    return cur;
}

+ (NSArray*)dailyForecastsForCity:(City*)city
{
    NSMutableArray* out = [NSMutableArray array];
    for (DayForecast* day in [city dayForecasts]) {
        id f = AXCreateSAObject(@"SAWeatherDailyForecast");
        if (!f) {
            continue;
        }

        [f setValue:[self conditionWithCode:[day icon]] forKey:@"condition"];
        [f setValue:@([[day high] intValue]) forKey:@"highTemperature"];
        [f setValue:@([[day low] intValue]) forKey:@"lowTemperature"];
        [f setValue:@([day dayOfWeek]) forKey:@"timeIndex"];
        [out addObject:f];
    }
    return out;
}

+ (NSArray*)hourlyForecastsForCity:(City*)city
{
    NSMutableArray* out = [NSMutableArray array];
    NSArray* hourly = [city respondsToSelector:@selector(hourlyForecasts)] ? [city hourlyForecasts] : nil;
    NSDateComponents* nowParts = [[NSCalendar currentCalendar] components:NSHourCalendarUnit fromDate:[NSDate date]];
    NSInteger nowHour = [nowParts hour];
    if (hourly.count > 0) {
        for (id h in hourly) {
            id f = AXCreateSAObject(@"SAWeatherHourlyForecast");
            if (!f) {
                continue;
            }

            NSInteger hourIndex = AXHourlyForecastHour(h);
            if (hourIndex < 0 || hourIndex > 23) {
                hourIndex = (nowHour + (NSInteger)out.count) % 24;
            }

            NSInteger code = [h respondsToSelector:@selector(conditionCode)] ? [(HourlyForecast*)h conditionCode]
                                                                             : AXCityConditionCode(city);
            if (code < 0) {
                code = 0;
            }

            NSString* temp = AXHourlyForecastTemperature(h);
            if (!temp) {
                temp = [city temperature];
            }

            [f setValue:[self conditionWithCode:code] forKey:@"condition"];
            [f setValue:@([temp intValue]) forKey:@"temperature"];
            [f setValue:@(hourIndex) forKey:@"timeIndex"];
            [out addObject:f];
            if (out.count >= 12) {
                break;
            }
        }
        if (out.count > 0) {
            return out;
        }
    }

    int cur = [[city temperature] intValue];
    NSInteger cityCode = AXCityConditionCode(city);
    if (cityCode < 0) {
        cityCode = 0;
    }

    for (NSInteger i = 0; i < 12; i++) {
        id f = AXCreateSAObject(@"SAWeatherHourlyForecast");
        if (!f) {
            continue;
        }

        [f setValue:[self conditionWithCode:(NSUInteger)cityCode] forKey:@"condition"];
        [f setValue:@(cur + ((i % 3) - 1)) forKey:@"temperature"];
        [f setValue:@((nowHour + i) % 24) forKey:@"timeIndex"];
        [out addObject:f];
    }
    return out;
}

+ (id)snippetForCity:(City*)city view:(AXWeatherView)view
{
    // The weather card crashes when dailyForecasts is empty
    NSArray* days = [city respondsToSelector:@selector(dayForecasts)] ? [city dayForecasts] : nil;
    if (days.count == 0) {
        AX_LOG(@"city %@ has no daily forecasts, snippet skipped", [city name]);
        return nil;
    }

    @try {
        id weather = AXCreateSAObject(@"SAWeatherObject");
        if (!weather) {
            return nil;
        }

        [weather setValue:[self locationForCity:city] forKey:@"weatherLocation"];
        [weather setValue:[self unitsForCelsius:AXWeatherUsesCelsius()] forKey:@"units"];
        [weather setValue:[self currentConditionsForCity:city] forKey:@"currentConditions"];
        [weather setValue:[self dailyForecastsForCity:city] forKey:@"dailyForecasts"];
        [weather setValue:[self hourlyForecastsForCity:city] forKey:@"hourlyForecasts"];
        [weather setValue:(view == AXWeatherViewForecast ? @"DAILY" : @"HOURLY") forKey:@"view"];

        id snippet = AXCreateSAObject(@"SAWeatherForecastSnippet");
        if (!snippet) {
            return nil;
        }

        [snippet setValue:@[ weather ] forKey:@"aceWeathers"];
        return snippet;
    } @catch (NSException* exception) {
        AX_LOG(@"snippet build threw (%@), spoken failure used", exception.reason);
        return nil;
    }
}

+ (id)addViewsForCity:(City*)city view:(AXWeatherView)view refId:(NSString*)refId
{
    return [self addViewsForCity:city view:view refId:refId note:nil];
}

+ (id)addViewsForCity:(City*)city view:(AXWeatherView)view refId:(NSString*)refId note:(NSString*)note
{
    if (!city) {
        return nil;
    }

    id snippet = [self snippetForCity:city view:view];
    if (!snippet) {
        return nil;
    }

    NSString* name = SafeString([city name]);
    NSString* spoken = note.length ? note
                                   : ((view == AXWeatherViewForecast)
                                          ? [NSString stringWithFormat:AXLocalizedString(@"snippet.forecast"), name]
                                          : [NSString stringWithFormat:AXLocalizedString(@"snippet.current"), name]);
    id utterance = AXBuildUtterance(spoken, spoken, @"WeatherSnippet");
    if (!utterance) {
        return nil;
    }

    return AXBuildAddViews(@[ utterance, snippet ], refId, YES);
}

+ (id)failureAddViewsWithText:(NSString*)text refId:(NSString*)refId
{
    id utterance = AXBuildUtterance(text, text, @"WeatherError");
    if (!utterance) {
        return nil;
    }

    return AXBuildAddViews(@[ utterance ], refId, YES);
}

@end
