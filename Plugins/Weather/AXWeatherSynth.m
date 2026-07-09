#import "AXWeatherSynth.h"
#import "AssistantXPluginSDK.h"
#import <objc/runtime.h>

#define AX_LOG(...) NSLog(@"[AX/WeatherSynth] " __VA_ARGS__)

#pragma mark - Weather.framework interfaces (iOS 6)

@interface DayForecast : NSObject
- (NSString *)high;
- (NSString *)low;
- (unsigned)dayOfWeek;
- (unsigned)icon;
@end

@interface HourlyForecast : NSObject
- (NSString *)temperature;
- (int)conditionCode;
- (NSString *)time24Hour;
@end

@interface City : NSObject
- (NSString *)name;
- (NSString *)state;
- (NSString *)locationID;
- (NSString *)temperature;
- (unsigned)bigIcon;
- (NSArray *)dayForecasts;
- (NSArray *)hourlyForecasts;
- (unsigned)observationTime;
- (unsigned)sunriseTime;
- (unsigned)sunsetTime;
- (NSTimeZone *)timeZone;
@end

@interface WeatherPreferences : NSObject
+ (id)sharedPreferences;
- (BOOL)isCelsius;
@end

#pragma mark - helpers

static NSString *SafeString(NSString *s) {
    if (!s || (id)s == [NSNull null]) return @"";
    return s;
}

static BOOL AXWeatherIsCelsius(void) {
    Class cls = objc_getClass("WeatherPreferences");
    if (!cls) return NO;
    id prefs = [cls sharedPreferences];
    if ([prefs respondsToSelector:@selector(isCelsius)]) return [prefs isCelsius];
    return NO;
}

@implementation AXWeatherSynth

// Converts 2153 -> "21:53" (the legacy UI wants "HH:mm", not ISO).
+ (NSString *)hhmmString:(unsigned)hhmm {
    return [NSString stringWithFormat:@"%02u:%02u", hhmm / 100, hhmm % 100];
}

// Yahoo night icon codes -> day equivalents while it's daytime in the city.
+ (NSUInteger)dayIconForCode:(NSUInteger)code isDay:(BOOL)isDay {
    if (!isDay) return code;
    switch (code) {
        case 27: return 28;
        case 29: return 30;
        case 31: return 32;
        case 33: return 34;
        default: return code;
    }
}

+ (id)conditionWithCode:(NSUInteger)code {
    id c = AXCreateSAObject(@"SAWeatherCondition");
    if (!c) return nil;
    [c setValue:@(code) forKey:@"conditionCodeIndex"];
    return c;
}

+ (id)locationForCity:(City *)city {
    id loc = AXCreateSAObject(@"SAWeatherLocation");
    if (!loc) return nil;
    [loc setValue:SafeString([city name]) forKey:@"city"];
    [loc setValue:SafeString([city state]) forKey:@"stateCode"];
    [loc setValue:SafeString([city locationID]) forKey:@"locationId"];
    return loc;
}

+ (id)unitsForCelsius:(BOOL)celsius {
    id u = AXCreateSAObject(@"SAWeatherUnits");
    if (!u) return nil;
    [u setValue:(celsius ? @"Celsius" : @"Fahrenheit") forKey:@"temperatureUnits"];
    return u;
}

+ (id)currentConditionsForCity:(City *)city {
    id cur = AXCreateSAObject(@"SAWeatherCurrentConditions");
    if (!cur) return nil;

    unsigned obs = [city observationTime];
    unsigned rise = [city sunriseTime];
    unsigned set = [city sunsetTime];
    BOOL isDay = YES;
    if (rise > 0 && set > 0 && obs > 0) isDay = (obs >= rise && obs < set);

    NSUInteger icon = [self dayIconForCode:[city bigIcon] isDay:isDay];
    [cur setValue:[self conditionWithCode:icon] forKey:@"condition"];

    NSString *temp = SafeString([city temperature]);
    [cur setValue:[NSString stringWithFormat:@"%d", [temp intValue]] forKey:@"temperature"];

    [cur setValue:[self hhmmString:obs] forKey:@"timeOfObservation"];
    [cur setValue:[self hhmmString:rise] forKey:@"sunrise"];
    [cur setValue:[self hhmmString:set] forKey:@"sunset"];

    NSTimeZone *tz = [city respondsToSelector:@selector(timeZone)] ? [city timeZone] : nil;
    if (!tz) tz = [NSTimeZone localTimeZone];
    [cur setValue:[tz name] forKey:@"timeZone"];

    return cur;
}

+ (NSArray *)dailyForecastsForCity:(City *)city {
    NSMutableArray *out = [NSMutableArray array];
    for (DayForecast *day in [city dayForecasts]) {
        id f = AXCreateSAObject(@"SAWeatherDailyForecast");
        if (!f) continue;
        [f setValue:[self conditionWithCode:[day icon]] forKey:@"condition"];
        [f setValue:@([[day high] intValue]) forKey:@"highTemperature"];
        [f setValue:@([[day low] intValue]) forKey:@"lowTemperature"];
        [f setValue:@([day dayOfWeek]) forKey:@"timeIndex"];
        [out addObject:f];
    }
    return out;
}

+ (NSArray *)hourlyForecastsForCity:(City *)city {
    NSMutableArray *out = [NSMutableArray array];
    NSArray *hourly = [city respondsToSelector:@selector(hourlyForecasts)]
        ? [city hourlyForecasts] : nil;
    if (hourly.count > 0) {
        for (id h in hourly) {
            id f = AXCreateSAObject(@"SAWeatherHourlyForecast");
            if (!f) continue;
            NSInteger hourIndex = 0;
            if ([h respondsToSelector:@selector(time24Hour)]) {
                NSString *t = [(HourlyForecast *)h time24Hour];
                NSRange colon = [t rangeOfString:@":"];
                hourIndex = (colon.location != NSNotFound)
                    ? [[t substringToIndex:colon.location] integerValue] : [t integerValue];
            }
            NSInteger code = [h respondsToSelector:@selector(conditionCode)]
                ? [(HourlyForecast *)h conditionCode] : (NSInteger)[city bigIcon];
            NSString *temp = [h respondsToSelector:@selector(temperature)]
                ? [(HourlyForecast *)h temperature] : [city temperature];
            [f setValue:[self conditionWithCode:code] forKey:@"condition"];
            [f setValue:@([temp intValue]) forKey:@"temperature"];
            [f setValue:@(hourIndex) forKey:@"timeIndex"];
            [out addObject:f];
            if (out.count >= 12) break;
        }
        if (out.count > 0) return out;
    }

    // Fallback: synthesize a flat 12-hour strip from the current temp.
    int cur = [[city temperature] intValue];
    NSDateComponents *c = [[NSCalendar currentCalendar]
        components:NSHourCalendarUnit fromDate:[NSDate date]];
    int hour = (int)[c hour];
    for (int i = 0; i < 12; i++) {
        id f = AXCreateSAObject(@"SAWeatherHourlyForecast");
        if (!f) continue;
        [f setValue:[self conditionWithCode:[city bigIcon]] forKey:@"condition"];
        [f setValue:@(cur + ((i % 3) - 1)) forKey:@"temperature"];
        [f setValue:@((hour + i) % 24) forKey:@"timeIndex"];
        [out addObject:f];
    }
    return out;
}

+ (id)snippetForCity:(City *)city view:(AXWeatherView)view {
    // The legacy UI dereferences dailyForecasts unconditionally and crashes
    // if it's empty; treat "no forecast data" as failure (caller falls back).
    NSArray *days = [city respondsToSelector:@selector(dayForecasts)] ? [city dayForecasts] : nil;
    if (days.count == 0) {
        AX_LOG(@"city %@ has no daily forecasts; snippet aborted", [city name]);
        return nil;
    }

    id weather = AXCreateSAObject(@"SAWeatherObject");
    if (!weather) return nil;
    [weather setValue:[self locationForCity:city] forKey:@"weatherLocation"];
    [weather setValue:[self unitsForCelsius:AXWeatherIsCelsius()] forKey:@"units"];
    [weather setValue:[self currentConditionsForCity:city] forKey:@"currentConditions"];
    [weather setValue:[self dailyForecastsForCity:city] forKey:@"dailyForecasts"];
    [weather setValue:[self hourlyForecastsForCity:city] forKey:@"hourlyForecasts"];
    [weather setValue:(view == AXWeatherViewForecast ? @"DAILY" : @"HOURLY") forKey:@"view"];

    id snippet = AXCreateSAObject(@"SAWeatherForecastSnippet");
    if (!snippet) return nil;
    [snippet setValue:@[weather] forKey:@"aceWeathers"];
    return snippet;
}

#pragma mark - public

+ (id)addViewsForCity:(City *)city view:(AXWeatherView)view refId:(NSString *)refId {
    if (!city) return nil;
    id snippet = [self snippetForCity:city view:view];
    if (!snippet) return nil;

    NSString *name = SafeString([city name]);
    NSString *spoken = (view == AXWeatherViewForecast)
        ? [NSString stringWithFormat:@"Here's the forecast for %@.", name]
        : [NSString stringWithFormat:@"Here's the weather for %@.", name];
    id utterance = AXBuildUtterance(spoken, spoken, @"WeatherSnippet");
    if (!utterance) return nil;

    return AXBuildAddViews(@[utterance, snippet], refId, YES);
}

+ (id)failureAddViewsWithText:(NSString *)text refId:(NSString *)refId {
    id utterance = AXBuildUtterance(text, text, @"WeatherError");
    if (!utterance) return nil;
    return AXBuildAddViews(@[utterance], refId, YES);
}

+ (id)disambiguationAddViewsWithCities:(NSArray *)cities
                                prompt:(NSString *)prompt
                                 refId:(NSString *)refId {
    if (cities.count == 0) return nil;

    id list = AXCreateSAObject(@"SAUIDisambiguationList");
    if (!list) return nil;
    [list setValue:@"weatherLocationDisambiguation" forKey:@"disambiguationKey"];
    [list setValue:@"" forKey:@"selectionResponse"];
    [list setValue:@", " forKey:@"speakableDelimiter"];
    [list setValue:@", or " forKey:@"speakableFinalDelimiter"];
    [list setValue:@"" forKey:@"speakableSuffix"];
    [list setValue:@"" forKey:@"speakableSelectionResponse"];

    NSMutableArray *items = [NSMutableArray array];
    for (City *city in cities) {
        if (!city) continue;
        id item = AXCreateSAObject(@"SAUIListItem");
        if (!item) continue;
        NSString *name = [city name];
        NSString *state = [city respondsToSelector:@selector(state)] ? [city state] : nil;
        NSString *title = (state.length > 0)
            ? [NSString stringWithFormat:@"%@, %@", name, state] : name;
        [item setValue:title forKey:@"title"];
        [item setValue:[NSString stringWithFormat:@"weather in %@", name]
                 forKey:@"selectionText"];
        [item setValue:@"" forKey:@"selectionResponse"];
        [item setValue:@"" forKey:@"speakableSelectionResponse"];
        [items addObject:item];
    }
    [list setValue:items forKey:@"items"];

    id utterance = AXBuildUtterance(prompt, prompt, @"WeatherDisambiguation");
    if (!utterance) return nil;
    return AXBuildAddViews(@[utterance, list], refId, YES);
}

@end
