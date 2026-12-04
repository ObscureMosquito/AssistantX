#import "AXWeatherSkyText.h"
#import "AXWeatherSky.h"
#import "AssistantXPluginSDK.h"
#import <CoreLocation/CoreLocation.h>

static NSCalendar* AXGregorian(NSTimeZone* zone)
{
    NSCalendar* cal = [[[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar] autorelease];
    cal.timeZone = zone;
    return cal;
}

static NSString* AXFormat(NSDate* date, NSString* template, NSTimeZone* zone)
{
    NSDateFormatter* df = [[[NSDateFormatter alloc] init] autorelease];
    df.locale = AXPluginLocale();
    df.timeZone = zone;
    df.dateFormat = [NSDateFormatter dateFormatFromTemplate:template options:0 locale:df.locale] ?: template;
    return [df stringFromDate:date];
}

NSString* AXWeatherDayPhrase(AXWeatherRequest* request)
{
    if (request.tonight && request.dayOffset <= 0) {
        return AXLocalizedString(@"day.tonight");
    }

    switch (request.dayOffset) {
    case -1:
        return AXLocalizedString(@"day.now");
    case 0:
        return AXLocalizedString(@"day.today");
    case 1:
        return AXLocalizedString(request.tonight ? @"day.tomorrow.night" : @"day.tomorrow");
    default: {
        NSDate* day = [NSDate dateWithTimeIntervalSinceNow:request.dayOffset * 86400.0];
        return [NSString
            stringWithFormat:AXLocalizedString(@"day.on"), AXFormat(day, @"EEEE", [NSTimeZone localTimeZone])];
    }
    }
}

static NSString* AXClock(double minutes)
{
    double m = fmod(floor(minutes + 0.5) + 1440 * 2, 1440);
    return AXFormat([NSDate dateWithTimeIntervalSinceReferenceDate:m * 60], @"jmm",
                    [NSTimeZone timeZoneForSecondsFromGMT:0]);
}

static NSString* AXDuration(double minutes)
{
    long total = lround(minutes), hours = total / 60, mins = total % 60;
    NSMutableArray* parts = [NSMutableArray array];
    if (hours) {
        [parts addObject:[NSString stringWithFormat:AXLocalizedPluralString(@"duration.hours", hours), hours]];
    }

    if (mins || !hours) {
        [parts addObject:[NSString stringWithFormat:AXLocalizedPluralString(@"duration.minutes", mins), mins]];
    }

    return AXLocalizedList(parts);
}

static double AXCityOffset(City* city)
{
    double seconds = 0;
    if (!AXCityNumber(city, @"secondsFromGMT", &seconds)) {
        seconds = [[NSTimeZone localTimeZone] secondsFromGMT];
    }

    return seconds / 60.0;
}

static BOOL AXCitySun(City* city, NSInteger offset, AXSunDay* kind, double* rise, double* set)
{
    *kind = AXSunRisesAndSets;
    double hhmmRise = 0, hhmmSet = 0;
    if (offset == 0 && AXCityNumber(city, @"sunriseTime", &hhmmRise) && AXCityNumber(city, @"sunsetTime", &hhmmSet) &&
        hhmmRise > 0 && hhmmSet > 0) {
        *rise = floor(hhmmRise / 100) * 60 + fmod(hhmmRise, 100);
        *set = floor(hhmmSet / 100) * 60 + fmod(hhmmSet, 100);
        return YES;
    }
    CLLocation* place = AXCityLocation(city);
    if (!place) {
        return NO;
    }

    double zone = AXCityOffset(city);
    NSCalendar* cal = AXGregorian([NSTimeZone timeZoneForSecondsFromGMT:(NSInteger)(zone * 60)]);
    NSDate* day = [NSDate dateWithTimeIntervalSinceNow:offset * 86400.0];
    NSDateComponents* c = [cal components:NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit fromDate:day];
    double utcRise = 0, utcSet = 0;
    *kind =
        AXSunTimesUTC(c.year, c.month, c.day, place.coordinate.latitude, place.coordinate.longitude, &utcRise, &utcSet);
    *rise = utcRise + zone;
    *set = utcSet + zone;
    return YES;
}

static double AXCityNow(City* city)
{
    double zone = AXCityOffset(city);
    NSCalendar* cal = AXGregorian([NSTimeZone timeZoneForSecondsFromGMT:(NSInteger)(zone * 60)]);
    NSDateComponents* c = [cal components:NSHourCalendarUnit | NSMinuteCalendarUnit fromDate:[NSDate date]];
    return c.hour * 60 + c.minute;
}

static NSString* AXSay(NSString* key, NSArray* args)
{
    NSString* format = AXLocalizedString(key);
    switch (args.count) {
    case 1:
        return [NSString stringWithFormat:format, args[0]];
    case 2:
        return [NSString stringWithFormat:format, args[0], args[1]];
    default:
        return [NSString stringWithFormat:format, args[0], args[1], args[2]];
    }
}

NSString* AXWeatherSunText(City* city, AXWeatherRequest* request, NSString* name)
{
    NSInteger day = MAX(request.dayOffset, 0);
    AXSunDay kind;
    double rise = 0, set = 0;
    if (!AXCitySun(city, day, &kind, &rise, &set)) {
        return nil;
    }

    NSString* when = AXWeatherDayPhrase(request);
    if (request.dayOffset < 0) {
        when = AXLocalizedString(@"day.today");
    }

    if (kind != AXSunRisesAndSets) {
        return AXSay(kind == AXSunAlwaysUp ? @"sun.polar.up" : @"sun.polar.down", @[ name, when ]);
    }

    if (request.insight == AXWeatherInsightDaylight) {
        return AXSay(@"daylight", @[ name, AXDuration(set - rise), when ]);
    }

    BOOL rising = request.insight == AXWeatherInsightSunrise;
    NSString* what = rising ? @"rise" : @"set";
    double target = rising ? rise : set, now = AXCityNow(city);
    if (day == 0 && request.sunAsk == AXWeatherSunAskAlready) {
        if (now < rise) {
            return AXSay(@"sun.down.before", @[ name, AXClock(rise) ]);
        }

        if (now < set) {
            return AXSay(@"sun.up", @[ name, AXClock(set) ]);
        }

        return AXSay(@"sun.down.after", @[ name, AXClock(set) ]);
    }

    if (day == 0 && request.sunAsk == AXWeatherSunAskUntil) {
        if (now < target) {
            return AXSay([@"sun.until." stringByAppendingString:what],
                         @[ name, AXDuration(target - now), AXClock(target) ]);
        }

        double nextRise = 0, nextSet = 0;
        if (!AXCitySun(city, 1, &kind, &nextRise, &nextSet) || kind != AXSunRisesAndSets) {
            return nil;
        }

        double next = rising ? nextRise : nextSet;
        return AXSay([NSString stringWithFormat:@"sun.until.%@.tomorrow", what],
                     @[ name, AXDuration(1440 - now + next), AXClock(next) ]);
    }

    if (day == 0) {
        return AXSay([NSString stringWithFormat:@"sun.%@.%@", what, now < target ? @"today" : @"past"],
                     @[ name, AXClock(target) ]);
    }

    return AXSay([NSString stringWithFormat:@"sun.%@.day", what], @[ name, AXClock(target), when ]);
}

static NSString* AXMoonDay(NSDate* date)
{
    NSCalendar* cal = AXGregorian([NSTimeZone localTimeZone]);
    NSDate* today = [cal dateFromComponents:[cal components:NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit
                                                   fromDate:[NSDate date]]];
    NSInteger days = [cal components:NSDayCalendarUnit fromDate:today toDate:date options:0].day;
    if (days == 0) {
        return AXLocalizedString(@"day.tonight");
    }

    if (days == 1) {
        return AXLocalizedString(@"day.tomorrow");
    }

    return [NSString
        stringWithFormat:AXLocalizedString(@"day.on"), AXFormat(date, @"EEEEMMMMd", [NSTimeZone localTimeZone])];
}

NSString* AXWeatherMoonText(AXWeatherRequest* request)
{
    NSCalendar* cal = AXGregorian([NSTimeZone localTimeZone]);
    NSDateComponents* c = [cal components:NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit
                                 fromDate:[NSDate date]];
    c.hour = 22;
    AXMoonPhase tonight = AXMoonPhaseAt([cal dateFromComponents:c]);
    switch (request.moonAsk) {
    case AXWeatherMoonAskFullTonight:
        if (tonight == AXMoonFull) {
            return AXLocalizedString(@"moon.full.yes");
        }

        return
            [NSString stringWithFormat:AXLocalizedString(@"moon.full.no"), AXMoonDay(AXMoonNext([NSDate date], YES))];
    case AXWeatherMoonAskNextFull:
        if (tonight == AXMoonFull) {
            return AXLocalizedString(@"moon.full.yes");
        }

        return
            [NSString stringWithFormat:AXLocalizedString(@"moon.next.full"), AXMoonDay(AXMoonNext([NSDate date], YES))];
    case AXWeatherMoonAskNextNew:
        if (tonight == AXMoonNew) {
            return AXLocalizedString(@"moon.new.tonight");
        }

        return
            [NSString stringWithFormat:AXLocalizedString(@"moon.next.new"), AXMoonDay(AXMoonNext([NSDate date], NO))];
    default:
        return AXLocalizedString([NSString stringWithFormat:@"moon.phase.%ld", (long)tonight]);
    }
}
