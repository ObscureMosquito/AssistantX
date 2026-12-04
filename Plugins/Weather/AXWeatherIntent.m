#import "AXWeatherIntent.h"
#import "AXWeatherSource.h"
#import "AXWeatherSynth.h"
#import "AXWeatherRequest.h"
#import "AXWeatherEnglish.h"
#import "AXWeatherSkyText.h"
#import "AssistantXPluginSDK.h"
#import "AXLocation.h"
#import <float.h>

#define AX_LOG(...) AXPluginLogf("Weather", __VA_ARGS__)

#define AX_WEATHER_UPDATE_TIMEOUT 10.0
#define AX_WEATHER_FRESH_SECONDS (15.0 * 60.0)
#define AX_WEATHER_MAX_CACHE_SECONDS (24.0 * 60.0 * 60.0)
#define AX_CURRENT_LOCATION_TIMEOUT 4.0
#define AX_CURRENT_CITY_MAX_DISTANCE (25.0 * 1000.0)

static NSString* AXCityLocationID(City* city)
{
    NSString* locationID = [city respondsToSelector:@selector(locationID)] ? [city locationID] : nil;
    return [locationID isKindOfClass:[NSString class]] && locationID.length ? locationID : nil;
}

static NSString* AXCityTitle(City* city)
{
    NSString* state = [city respondsToSelector:@selector(state)] ? [city state] : nil;
    NSString* title = (state.length && [city respondsToSelector:@selector(cityAndState)]) ? [city cityAndState] : nil;
    if (title.length == 0 && [city respondsToSelector:@selector(displayName)]) {
        title = [city displayName];
    }

    if (title.length == 0) {
        title = [city name];
    }

    if (title.length == 0) {
        title = AXCityLocationID(city);
    }

    return title.length ? title : AXLocalizedString(@"city.unknown");
}

static BOOL AXCitiesAreSameLocation(City* a, City* b)
{
    if (!a || !b) {
        return NO;
    }

    NSString* aID = AXCityLocationID(a);
    NSString* bID = AXCityLocationID(b);
    if (aID && bID) {
        return [aID caseInsensitiveCompare:bID] == NSOrderedSame;
    }

    return [AXCityTitle(a) caseInsensitiveCompare:AXCityTitle(b)] == NSOrderedSame;
}

static NSString* AXCityResolution(City* city, AXWeatherRequest* question)
{
    return AXWeatherPickToken(question, AXCityLocationID(city), AXCityTitle(city));
}

@implementation AXWeatherIntent

- (NSInteger)priority
{
    return 20;
}

static BOOL AXCityIsPlace(City* city)
{
    return city && ([city name].length > 0 || AXCityLocationID(city) != nil);
}

static NSArray* AXAllCities(void)
{
    City* local = nil;
    NSArray* saved = AXWeatherCities(&local);
    if (!AXCityIsPlace(local)) {
        local = nil;
    }

    NSMutableArray* all = [NSMutableArray array];
    if (local) {
        [all addObject:local];
    }

    for (City* c in saved) {
        if (AXCityIsPlace(c) && !AXCitiesAreSameLocation(local, c)) {
            [all addObject:c];
        }
    }
    return all;
}

static NSString* AXCityMatchText(NSString* s)
{
    if (![s isKindOfClass:[NSString class]] || s.length == 0) {
        return nil;
    }

    NSString* lower = [[s lowercaseString] stringByReplacingOccurrencesOfString:@"\u2019" withString:@"'"];
    NSUInteger n = lower.length;
    unichar* in = (unichar*)malloc(sizeof(unichar) * (n + 1));
    unichar* out = (unichar*)malloc(sizeof(unichar) * (n + 1));
    [lower getCharacters:in range:NSMakeRange(0, n)];
    NSCharacterSet* word = [NSCharacterSet alphanumericCharacterSet];
    NSUInteger m = 0;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = in[i];
        BOOL prevWord = i > 0 && [word characterIsMember:in[i - 1]];
        BOOL nextWord = i + 1 < n && [word characterIsMember:in[i + 1]];
        BOOL prevDigit = i > 0 && in[i - 1] >= '0' && in[i - 1] <= '9';
        BOOL nextDigit = i + 1 < n && in[i + 1] >= '0' && in[i + 1] <= '9';
        if ([word characterIsMember:c]) {
            out[m++] = c;
        } else if (c == '\'' && prevWord && nextWord) {
            out[m++] = c;
        } else if ((c == ':' || c == '.') && prevDigit && nextDigit) {
            out[m++] = c;
        } else {
            out[m++] = ' ';
        }
    }
    NSString* flat = [NSString stringWithCharacters:out length:m];
    free(in);
    free(out);
    NSMutableArray* words = [NSMutableArray array];
    for (NSString* w in [flat componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
        if (w.length) {
            [words addObject:w];
        }
    }
    return words.count ? [words componentsJoinedByString:@" "] : nil;
}

static NSArray* AXMatchCities(NSArray* all, NSString* query)
{
    if (!query) {
        return all.count ? @[ all[0] ] : @[];
    }

    NSString* spoken = AXCityMatchText(query);
    NSMutableArray* strong = [NSMutableArray array];
    NSMutableArray* partial = [NSMutableArray array];
    for (City* c in all) {
        NSString* name = AXCityMatchText([c name]);
        NSString* state = [c respondsToSelector:@selector(state)] ? AXCityMatchText([c state]) : nil;
        NSString* locationID = [AXCityLocationID(c) lowercaseString];
        if (locationID.length && [locationID isEqualToString:query]) {
            [strong addObject:c];
            continue;
        }

        if (!spoken) {
            continue;
        }

        BOOL nameInQuery = name.length && AXTextHasPhrase(spoken, name);
        BOOL stateInQuery = state.length && AXTextHasPhrase(spoken, state);
        if ([name isEqualToString:spoken] || (nameInQuery && stateInQuery)) {
            [strong addObject:c];
            continue;
        }

        if ((name.length && AXTextHasPhrase(name, spoken)) || nameInQuery || stateInQuery) {
            [partial addObject:c];
        }
    }
    return strong.count ? strong : partial;
}

static id AXWeatherDisambiguate(NSArray* cities, AXWeatherRequest* question, NSString* prompt, NSString* refId)
{
    NSMutableArray* titles = [NSMutableArray arrayWithCapacity:cities.count];
    NSMutableArray* resolutions = [NSMutableArray arrayWithCapacity:cities.count];
    for (City* c in cities) {
        [titles addObject:AXCityTitle(c)];
        [resolutions addObject:AXCityResolution(c, question)];
    }
    return AXPresentDisambiguation(prompt, titles, resolutions, refId);
}

static BOOL AXCityHasUsableWeather(City* city)
{
    if (!city || ![city temperature]) {
        return NO;
    }

    NSArray* days = [city respondsToSelector:@selector(dayForecasts)] ? [city dayForecasts] : nil;
    return days.count > 0;
}

static BOOL AXCityCacheCanBeShown(City* city)
{
    NSTimeInterval age = AXCityDataAge(city);
    return AXCityHasUsableWeather(city) && age >= 0 && age <= AX_WEATHER_MAX_CACHE_SECONDS;
}

static NSString* AXStaleSentence(NSString* base, NSString* first, NSTimeInterval seconds)
{
    if (seconds < 60.0 * 60.0) {
        int minutes = MAX(1, (int)((seconds + 30.0) / 60.0));
        return [NSString stringWithFormat:AXLocalizedPluralString([base stringByAppendingString:@".minute"], minutes),
                                          first, minutes];
    }

    if (seconds < 24.0 * 60.0 * 60.0) {
        int hours = MAX(1, (int)((seconds + 1800.0) / 3600.0));
        return [NSString
            stringWithFormat:AXLocalizedPluralString([base stringByAppendingString:@".hour"], hours), first, hours];
    }

    return [NSString stringWithFormat:AXLocalizedString([base stringByAppendingString:@".day"]), first];
}

static BOOL AXConditionIsRain(NSInteger code)
{
    switch (code) {
    case 0:
    case 1:
    case 2:
    case 3:
    case 4:
    case 5:
    case 6:
    case 8:
    case 9:
    case 10:
    case 11:
    case 12:
    case 17:
    case 18:
    case 35:
    case 37:
    case 38:
    case 39:
    case 40:
    case 45:
    case 47:
        return YES;
    default:
        return NO;
    }
}

static NSInteger AXConditionSunLevel(NSInteger code)
{
    switch (code) {
    case 32:
    case 34:
        return 2;
    case 30:
    case 44:
        return 1;
    default:
        return 0;
    }
}

static NSInteger AXConditionCloudLevel(NSInteger code)
{
    if (AXConditionIsRain(code)) {
        return 2;
    }

    switch (code) {
    case 26:
    case 27:
    case 28:
        return 2;
    case 13:
    case 14:
    case 15:
    case 16:
    case 19:
    case 20:
    case 21:
    case 22:
    case 41:
    case 42:
    case 43:
    case 46:
        return 2;
    case 29:
    case 30:
    case 44:
        return 1;
    default:
        return 0;
    }
}

static BOOL AXConditionHasSun(NSInteger code)
{
    return AXConditionSunLevel(code) > 0;
}

static BOOL AXConditionHasClouds(NSInteger code)
{
    return AXConditionCloudLevel(code) > 0;
}

typedef BOOL (*AXConditionPredicate)(NSInteger code);

static BOOL AXForecastContains(City* city, AXConditionPredicate predicate)
{
    NSArray* hourly = [city respondsToSelector:@selector(hourlyForecasts)] ? [city hourlyForecasts] : nil;
    NSUInteger hourlyCount = MIN((NSUInteger)12, hourly.count);
    for (NSUInteger i = 0; i < hourlyCount; i++) {
        id hour = hourly[i];
        if ([hour respondsToSelector:@selector(conditionCode)] && predicate([(HourlyForecast*)hour conditionCode])) {
            return YES;
        }
    }

    NSArray* daily = [city respondsToSelector:@selector(dayForecasts)] ? [city dayForecasts] : nil;
    NSUInteger dailyCount = MIN((NSUInteger)2, daily.count);
    for (NSUInteger i = 0; i < dailyCount; i++) {
        id day = daily[i];
        if ([day respondsToSelector:@selector(icon)] && predicate([(DayForecast*)day icon])) {
            return YES;
        }
    }
    return NO;
}

static NSString* AXCitySentence(NSString* key, NSString* name)
{
    return [NSString stringWithFormat:AXLocalizedString(key), name];
}

static BOOL AXConditionIsSnow(NSInteger code)
{
    switch (code) {
    case 5:
    case 6:
    case 7:
    case 13:
    case 14:
    case 15:
    case 16:
    case 17:
    case 18:
    case 35:
    case 41:
    case 42:
    case 43:
    case 46:
        return YES;
    default:
        return NO;
    }
}

static BOOL AXConditionIsFog(NSInteger code)
{
    return code >= 19 && code <= 22;
}

static BOOL AXConditionIsWind(NSInteger code)
{
    return code == 23 || code == 24 || (code >= 0 && code <= 2);
}

static DayForecast* AXDayForecast(City* city, NSInteger offset)
{
    NSArray* days = [city respondsToSelector:@selector(dayForecasts)] ? [city dayForecasts] : nil;
    NSInteger today = [[NSCalendar currentCalendar] components:NSWeekdayCalendarUnit fromDate:[NSDate date]].weekday;
    NSInteger weekday = (today - 1 + offset) % 7 + 1;
    for (DayForecast* day in days) {
        if ([day respondsToSelector:@selector(dayOfWeek)] && (NSInteger)[day dayOfWeek] == weekday) {
            return day;
        }
    }
    return offset == 0 && days.count ? days[0] : nil;
}

static BOOL AXDayShows(City* city, AXWeatherRequest* q, AXConditionPredicate predicate)
{
    NSInteger offset = MAX(q.dayOffset, 0);
    if (offset == 0) {
        NSArray* hourly = [city respondsToSelector:@selector(hourlyForecasts)] ? [city hourlyForecasts] : nil;
        for (NSUInteger i = 0; i < MIN((NSUInteger)12, hourly.count); i++) {
            NSInteger hour = AXHourlyForecastHour(hourly[i]);
            if (q.tonight && hour >= 6 && hour < 18) {
                continue;
            }

            if ([hourly[i] respondsToSelector:@selector(conditionCode)] &&
                predicate([(HourlyForecast*)hourly[i] conditionCode])) {
                return YES;
            }
        }
        if (q.tonight) {
            return NO;
        }
    }

    DayForecast* day = AXDayForecast(city, offset);
    return [day respondsToSelector:@selector(icon)] && predicate([day icon]);
}

static NSString* AXDaySentence(NSString* key, NSString* name, AXWeatherRequest* q)
{
    return [NSString stringWithFormat:AXLocalizedString(key), name, AXWeatherDayPhrase(q)];
}

static NSString* AXConditionAnswer(City* city, AXWeatherRequest* q, NSString* name, NSString* base,
                                   AXConditionPredicate predicate, NSInteger currentCode)
{
    BOOL shows = q.dayOffset < 0 && !q.tonight ? predicate(currentCode) : AXDayShows(city, q, predicate);
    return AXDaySentence([base stringByAppendingString:shows ? @".yes" : @".no"], name, q);
}

static double AXCelsius(double t)
{
    return AXWeatherUsesCelsius() ? t : (t - 32) * 5 / 9;
}

static NSString* AXTemperatureAnswer(City* city, AXWeatherRequest* q, NSString* name)
{
    if (q.dayOffset < 0 && !q.tonight && q.extreme == AXWeatherExtremeNone) {
        return nil;
    }

    DayForecast* day = AXDayForecast(city, MAX(q.dayOffset, 0));
    NSString* high = [day respondsToSelector:@selector(high)] ? [day high] : nil;
    NSString* low = [day respondsToSelector:@selector(low)] ? [day low] : nil;
    if (!high.length || !low.length) {
        return AXCitySentence(@"forecast.none", name);
    }

    AXWeatherExtreme extreme = q.tonight ? AXWeatherExtremeLow : q.extreme;
    NSString* when = q.dayOffset < 0 && !q.tonight ? AXLocalizedString(@"day.today") : AXWeatherDayPhrase(q);
    if (extreme == AXWeatherExtremeHigh) {
        return [NSString stringWithFormat:AXLocalizedString(@"temp.high"), name, when, (int)lround([high doubleValue])];
    }

    if (extreme == AXWeatherExtremeLow) {
        return [NSString stringWithFormat:AXLocalizedString(@"temp.low"), name, when, (int)lround([low doubleValue])];
    }

    return [NSString stringWithFormat:AXLocalizedString(@"temp.range"), name, when, (int)lround([high doubleValue]),
                                      (int)lround([low doubleValue])];
}

static NSString* AXJacketAnswer(City* city, AXWeatherRequest* q, NSString* name)
{
    double t;
    if (q.dayOffset < 0 && !q.tonight) {
        t = [[city temperature] doubleValue];
    } else {
        DayForecast* day = AXDayForecast(city, MAX(q.dayOffset, 0));
        if (![day respondsToSelector:@selector(high)] || ![day high].length) {
            return AXCitySentence(@"forecast.none", name);
        }

        t = q.tonight ? [[day low] doubleValue] : ([[day high] doubleValue] + [[day low] doubleValue]) / 2;
    }

    double c = AXCelsius(t);
    NSString* key = c < 10 ? @"jacket.coat" : c < 18 ? @"jacket.jacket" : @"jacket.none";
    if (q.dayOffset < 0 && !q.tonight) {
        key = [key stringByAppendingString:@".now"];
    }

    NSString* answer = [NSString stringWithFormat:AXLocalizedString(key), name, AXWeatherDayPhrase(q), (int)lround(t)];
    if (AXDayShows(city, q, AXConditionIsRain)) {
        answer = [answer stringByAppendingFormat:@" %@", AXLocalizedString(@"jacket.rain")];
    }

    return answer;
}

static NSString* AXWeatherNewInsightText(City* city, AXWeatherRequest* q, NSString* name, NSInteger code)
{
    BOOL day = q.dayOffset >= 0 || q.tonight;
    switch (q.insight) {
    case AXWeatherInsightSunrise:
    case AXWeatherInsightSunset:
    case AXWeatherInsightDaylight:
        return AXWeatherSunText(city, q, name) ?: AXCitySentence(@"sun.none", name);
    case AXWeatherInsightSnow:
        if (day) {
            return AXConditionAnswer(city, q, name, @"snow.day", AXConditionIsSnow, code);
        }

        if (AXConditionIsSnow(code)) {
            return AXCitySentence(@"snow.now.yes", name);
        }

        return AXCitySentence(AXForecastContains(city, AXConditionIsSnow) ? @"snow.forecast.yes" : @"snow.forecast.no",
                              name);
    case AXWeatherInsightFog:
        return AXConditionAnswer(city, q, name, @"fog", AXConditionIsFog, code);
    case AXWeatherInsightWind:
        return AXConditionAnswer(city, q, name, @"wind", AXConditionIsWind, code);
    case AXWeatherInsightHumidity: {
        double humidity = 0;
        if (q.dayOffset <= 0 && AXCityNumber(city, @"humidity", &humidity) && humidity > 0) {
            return [NSString stringWithFormat:AXLocalizedString(@"humidity.value"), name, (long)lround(humidity)];
        }

        return AXCitySentence(@"humidity.none", name);
    }
    case AXWeatherInsightJacket:
        return AXJacketAnswer(city, q, name);
    case AXWeatherInsightTemperature:
        return AXTemperatureAnswer(city, q, name);
    case AXWeatherInsightRain:
        return day ? AXConditionAnswer(city, q, name, @"rain.day", AXConditionIsRain, code) : nil;
    case AXWeatherInsightSun:
        return day ? AXConditionAnswer(city, q, name, @"sun.day", AXConditionHasSun, code) : nil;
    case AXWeatherInsightClouds:
        return day ? AXConditionAnswer(city, q, name, @"clouds.day", AXConditionHasClouds, code) : nil;
    default:
        return nil;
    }
}

static NSString* AXWeatherInsightText(City* city, AXWeatherRequest* question, BOOL stale)
{
    AXWeatherView view = question.view;
    AXWeatherInsight insight = question.insight;
    if (insight == AXWeatherInsightGeneral) {
        return nil;
    }

    NSString* name = [city name].length ? [city name] : AXLocalizedString(@"city.fallback");
    NSInteger currentCode = AXCityConditionCode(city);
    NSString* newer = AXWeatherNewInsightText(city, question, name, currentCode);
    if (newer) {
        return newer;
    }

    if (insight == AXWeatherInsightRain) {
        BOOL rainingNow = AXConditionIsRain(currentCode);
        BOOL rainAhead = AXForecastContains(city, AXConditionIsRain);
        if (view == AXWeatherViewForecast) {
            if (rainAhead) {
                return AXCitySentence(stale ? @"rain.forecast.yes.saved" : @"rain.forecast.yes", name);
            }

            return AXCitySentence(stale ? @"rain.forecast.no.saved" : @"rain.forecast.no", name);
        }

        if (stale) {
            return AXCitySentence(rainingNow ? @"rain.now.yes.saved" : @"rain.now.no.saved", name);
        }

        if (rainingNow) {
            return AXCitySentence(@"rain.now.yes", name);
        }

        if (rainAhead) {
            return AXCitySentence(@"rain.now.later", name);
        }

        return AXCitySentence(@"rain.now.no", name);
    }

    if (insight == AXWeatherInsightTemperature) {
        NSString* unit = AXWeatherUsesCelsius() ? @"celsius" : @"fahrenheit";
        NSString* saved = stale ? @".saved" : @"";
        if (view == AXWeatherViewForecast) {
            NSArray* days = [city respondsToSelector:@selector(dayForecasts)] ? [city dayForecasts] : nil;
            DayForecast* day = days.count ? days[0] : nil;
            NSString* high = [day respondsToSelector:@selector(high)] ? [day high] : nil;
            NSString* low = [day respondsToSelector:@selector(low)] ? [day low] : nil;
            if (high.length && low.length) {
                NSString* key = [NSString stringWithFormat:@"temperature.forecast.%@%@", unit, saved];
                return [NSString stringWithFormat:AXLocalizedString(key), name, [high intValue], [low intValue]];
            }
        }

        NSInteger temperature = [[city temperature] integerValue];
        NSString* key = [NSString stringWithFormat:@"temperature.now.%@%@", unit, saved];
        return [NSString stringWithFormat:AXLocalizedString(key), name, (long)temperature];
    }

    if (insight == AXWeatherInsightSun) {
        NSInteger level = AXConditionSunLevel(currentCode);
        BOOL sunAhead = AXForecastContains(city, AXConditionHasSun);
        if (view == AXWeatherViewForecast) {
            return AXCitySentence(sunAhead ? (stale ? @"sun.forecast.yes.saved" : @"sun.forecast.yes")
                                           : (stale ? @"sun.forecast.no.saved" : @"sun.forecast.no"),
                                  name);
        }

        if (stale) {
            return AXCitySentence(level == 2   ? @"sun.now.sunny.saved"
                                  : level == 1 ? @"sun.now.partly.saved"
                                               : @"sun.now.no.saved",
                                  name);
        }

        return AXCitySentence(level == 2 ? @"sun.now.sunny" : level == 1 ? @"sun.now.partly" : @"sun.now.no", name);
    }

    NSInteger level = AXConditionCloudLevel(currentCode);
    BOOL cloudsAhead = AXForecastContains(city, AXConditionHasClouds);
    if (view == AXWeatherViewForecast) {
        return AXCitySentence(cloudsAhead ? (stale ? @"clouds.forecast.yes.saved" : @"clouds.forecast.yes")
                                          : (stale ? @"clouds.forecast.no.saved" : @"clouds.forecast.no"),
                              name);
    }

    if (stale) {
        return AXCitySentence(level == 2   ? @"clouds.now.cloudy.saved"
                              : level == 1 ? @"clouds.now.partly.saved"
                                           : @"clouds.now.no.saved",
                              name);
    }

    return AXCitySentence(level == 2   ? @"clouds.now.cloudy"
                          : level == 1 ? @"clouds.now.partly"
                                       : @"clouds.now.no",
                          name);
}

static void AXCompleteWeatherFailure(NSString* text, NSString* refId)
{
    id fail = [AXWeatherSynth failureAddViewsWithText:text refId:refId];
    if (fail) {
        AXInjectAceObject(fail);
    }

    id done = AXSynthRequestCompleted(refId);
    if (done) {
        AXInjectAceObject(done);
    }
}

static void AXCompleteWeatherFetchFailure(NSString* text, NSString* refId)
{
    if (AXNetworkReachability() == AXNetworkReachabilityUnavailable || AXCompanionInstalled(AX_COMPANION_WEATHERX)) {
        AXCompleteWeatherFailure(text, refId);
        return;
    }

    id punchOut = AXSynthAppPunchOutWithURL(@"com.saurik.Cydia", AX_COMPANION_WEATHERX_SOURCE, @"Cydia", refId);
    NSMutableArray* confirmCommands = [NSMutableArray array];
    if (punchOut) {
        [confirmCommands addObject:punchOut];
    }

    NSMutableArray* denyCommands = [NSMutableArray array];
    id denyRC = AXSynthRequestCompleted(refId);
    if (denyRC) {
        [denyCommands addObject:denyRC];
    }

    id prompt =
        punchOut
            ? AXSynthConfirmationResponse(AXLocalizedString(@"install.question"), AXLocalizedString(@"install.confirm"),
                                          AXLocalizedString(@"install.deny"), confirmCommands, denyCommands, refId)
            : nil;

    if (prompt) {
        AXInjectAceObject(prompt);
        return;
    }

    AX_LOG(@"install prompt unavailable, plain failure used");
    AXCompleteWeatherFailure(text, refId);
}

static void AXCompleteWeatherCity(City* city, AXWeatherRequest* question, NSString* refId, NSString* failureText)
{
    AXWeatherView view = question.view;
    NSTimeInterval age = AXCityDataAge(city);
    if (!AXCityHasUsableWeather(city) || age < 0 || age > AX_WEATHER_MAX_CACHE_SECONDS) {
        AXCompleteWeatherFetchFailure(failureText, refId);
        return;
    }

    BOOL stale = age > AX_WEATHER_FRESH_SECONDS;
    NSString* spoken = AXWeatherInsightText(city, question, stale);
    if (age > AX_WEATHER_FRESH_SECONDS) {
        if (spoken.length) {
            spoken = AXStaleSentence(@"stale.insight", spoken, age);
        } else {
            NSString* base = view == AXWeatherViewForecast ? @"stale.forecast" : @"stale.weather";
            spoken = AXStaleSentence(base, [city name], age);
        }
    }

    id addViews = [AXWeatherSynth addViewsForCity:city view:view refId:refId note:spoken];
    if (!addViews) {
        addViews = [AXWeatherSynth failureAddViewsWithText:AXLocalizedString(@"error.card") refId:refId];
    }

    if (addViews) {
        AXInjectAceObject(addViews);
    }

    id done = AXSynthRequestCompleted(refId);
    if (done) {
        AXInjectAceObject(done);
    }
}

+ (void)deliverCity:(City*)city question:(AXWeatherRequest*)question refId:(NSString*)refId
{
    NSTimeInterval age = AXCityDataAge(city);
    BOOL needsRefresh = !AXCityHasUsableWeather(city) || age < 0 || age > AX_WEATHER_FRESH_SECONDS;
    NSString* name = [city name].length ? [city name] : AXLocalizedString(@"city.fallback");
    NSString* failureText = [NSString stringWithFormat:AXLocalizedString(@"error.update"), name];
    // Inject only after responseForRequest: has returned the deferred sentinel
    if (!needsRefresh) {
        dispatch_async(dispatch_get_main_queue(), ^{
            AXCompleteWeatherCity(city, question, refId, failureText);
        });
        return;
    }

    AX_LOG(@"refreshing %@ before answering (age=%.0fs)", [city name], age);
    AXWeatherUpdateCity(city, AX_WEATHER_UPDATE_TIMEOUT, ^{
        AXCompleteWeatherCity(city, question, refId, failureText);
    });
}

static BOOL AXCityMatchesLocation(City* city, CLLocation* location)
{
    CLLocation* cityLocation = AXCityLocation(city);
    if (!cityLocation || !location) {
        return NO;
    }

    CLLocationDistance distance = [location distanceFromLocation:cityLocation];
    return distance >= 0 && distance <= AX_CURRENT_CITY_MAX_DISTANCE;
}

static NSString* AXCurrentLocationFailure(AXLocationStatus status)
{
    switch (status) {
    case AXLocationStatusDenied:
        return AXLocalizedString(@"location.denied");
    case AXLocationStatusDisabled:
        return AXLocalizedString(@"location.disabled");
    case AXLocationStatusRestricted:
        return AXLocalizedString(@"location.restricted");
    default:
        return AXLocalizedString(@"location.nofix");
    }
}

+ (void)deliverCurrentLocationWeather:(AXWeatherRequest*)question refId:(NSString*)refId
{
    AXRequestLocation(AX_CURRENT_LOCATION_TIMEOUT, ^(id locObj, NSInteger statusRaw) {
        AXLocationStatus status = (AXLocationStatus)statusRaw;
        if (status != AXLocationStatusAvailable || ![locObj isKindOfClass:[CLLocation class]]) {
            AXCompleteWeatherFailure(AXCurrentLocationFailure(status), refId);
            return;
        }

        CLLocation* location = (CLLocation*)locObj;
        City* cached = AXWeatherLocalCity();
        BOOL cacheMatches = AXCityMatchesLocation(cached, location);
        NSTimeInterval cachedAge = cacheMatches ? AXCityDataAge(cached) : -1;
        NSString* failureText = AXLocalizedString(@"error.current");

        if (cacheMatches && AXCityHasUsableWeather(cached) && cachedAge >= 0 && cachedAge <= AX_WEATHER_FRESH_SECONDS) {
            AXCompleteWeatherCity(cached, question, refId, failureText);
            return;
        }

        AXWeatherFetchLocation(location, AX_WEATHER_UPDATE_TIMEOUT, ^(City* fetched, id error) {
            City* candidate = AXCityCacheCanBeShown(fetched) ? fetched : nil;
            NSTimeInterval candidateAge = candidate ? AXCityDataAge(candidate) : DBL_MAX;
            if (cacheMatches && AXCityCacheCanBeShown(cached)) {
                NSTimeInterval age = AXCityDataAge(cached);
                if (!candidate || age < candidateAge) {
                    candidate = cached;
                }
            }

            if (candidate) {
                AXCompleteWeatherCity(candidate, question, refId, failureText);
            } else {
                AX_LOG(@"no weather for the current location: %@", error ?: @"the result was empty or too old");
                AXCompleteWeatherFetchFailure(failureText, refId);
            }
        });
    });
}

static City* AXPickedCity(NSArray* all, AXWeatherRequest* request)
{
    for (City* c in all) {
        NSString* locationID = AXCityLocationID(c);
        if (request.pickedLocationID.length) {
            if (locationID && [locationID caseInsensitiveCompare:request.pickedLocationID] == NSOrderedSame) {
                return c;
            }
        } else if (request.pickedTitle.length &&
                   [AXCityTitle(c) caseInsensitiveCompare:request.pickedTitle] == NSOrderedSame) {
            return c;
        }
    }
    return nil;
}

- (NSDictionary*)parsers
{
    static AXWeatherEnglish* english = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        english = [[AXWeatherEnglish alloc] init];
    });
    return @{@"en" : english};
}

- (id)requestForToken:(NSString*)text
{
    return AXWeatherRequestFromPickToken(text);
}

- (id)responseForRequest:(id)object refId:(NSString*)refId
{
    if (![object isKindOfClass:[AXWeatherRequest class]]) {
        return nil;
    }

    AXWeatherRequest* request = (AXWeatherRequest*)object;

    NSString* query = request.place;

    if (request.insight == AXWeatherInsightMoon) {
        return AXSynthAddViewsWithUtterance(AXWeatherMoonText(request), refId);
    }

    if (!query) {
        [AXWeatherIntent deliverCurrentLocationWeather:request refId:refId];
        return AXDeferredResponseSentinel();
    }

    NSArray* all = AXAllCities();
    if (all.count == 0) {
        BOOL hasApp = [[NSFileManager defaultManager] fileExistsAtPath:@"/Applications/Weather.app"];
        return [AXWeatherSynth failureAddViewsWithText:AXLocalizedString(hasApp ? @"cities.none" : @"cities.noapp")
                                                 refId:refId];
    }

    City* picked = AXPickedCity(all, request);
    NSArray* matches = picked ? @[ picked ] : AXMatchCities(all, query);

    if (matches.count == 1) {
        [AXWeatherIntent deliverCity:matches[0] question:request refId:refId];
        return AXDeferredResponseSentinel();
    }

    if (matches.count > 1) {
        return AXWeatherDisambiguate(matches, request, AXLocalizedString(@"pick.several"), refId);
    }

    NSString* prompt = query
                           ? [NSString stringWithFormat:AXLocalizedString(@"pick.notfound"), AXRequestShownSpan(query)]
                           : AXLocalizedString(@"pick.any");
    return AXWeatherDisambiguate(all, request, prompt, refId);
}

@end
