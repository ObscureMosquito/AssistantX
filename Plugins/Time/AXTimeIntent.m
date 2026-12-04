#import "AXTimeIntent.h"
#import "AXTimeSynth.h"
#import "AXTimeRequest.h"
#import "AXTimeEnglish.h"
#import "AXTimeHolidays.h"
#import "AssistantXPluginSDK.h"

@implementation AXTimeIntent

- (NSInteger)priority
{
    return 10;
}

static NSString* AXCapitalizeWords(NSString* s)
{
    NSArray* words = [s componentsSeparatedByString:@" "];
    NSMutableArray* out = [NSMutableArray arrayWithCapacity:words.count];
    for (NSString* w in words) {
        if (w.length == 0) {
            continue;
        }

        NSString* first = [[w substringToIndex:1] uppercaseString];
        NSString* rest = w.length > 1 ? [w substringFromIndex:1] : @"";
        [out addObject:[first stringByAppendingString:rest]];
    }
    return [out componentsJoinedByString:@" "];
}

static void AXTimeSetTemplate(NSDateFormatter* df, NSString* template)
{
    NSString* format = [NSDateFormatter dateFormatFromTemplate:template options:0 locale:df.locale];
    [df setDateFormat:format ?: template];
}

static NSDate* AXTimeDate(NSInteger year, NSInteger month, NSInteger day)
{
    NSDateComponents* c = [[[NSDateComponents alloc] init] autorelease];
    c.year = year;
    c.month = month;
    c.day = day;
    NSCalendar* cal = AXTimeGregorian();
    NSDate* date = [cal dateFromComponents:c];
    NSDateComponents* back = [cal components:NSMonthCalendarUnit | NSDayCalendarUnit fromDate:date];
    return back.month == month && back.day == day ? date : nil;
}

static BOOL AXTimeMonthDay(AXTimeRequest* req, NSInteger year, NSInteger* month, NSInteger* day)
{
    if (req.holiday) {
        return AXHolidayInYear(req.holiday, year, month, day);
    }

    *month = req.month;
    *day = req.day;
    return YES;
}

static NSDate* AXTimeNamedDate(AXTimeRequest* req)
{
    NSCalendar* cal = AXTimeGregorian();
    NSDate* today = [cal dateFromComponents:[cal components:NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit
                                                   fromDate:[NSDate date]]];
    NSInteger year = req.year ?: [cal components:NSYearCalendarUnit fromDate:today].year, month = 0, day = 0;
    if (!AXTimeMonthDay(req, year, &month, &day)) {
        return nil;
    }

    NSDate* date = AXTimeDate(year, month, day);
    if (req.year || !date) {
        return date;
    }

    NSComparisonResult order = [date compare:today];
    if (!req.past && order == NSOrderedAscending) {
        year++;
    } else if (req.past && order == NSOrderedDescending) {
        year--;
    } else {
        return date;
    }

    if (!AXTimeMonthDay(req, year, &month, &day)) {
        return nil;
    }

    return AXTimeDate(year, month, day);
}

static NSString* AXTimeFormat(NSDate* date, NSString* template)
{
    NSDateFormatter* df = [[[NSDateFormatter alloc] init] autorelease];
    [df setLocale:AXPluginLocale()];
    [df setCalendar:AXTimeGregorian()];
    AXTimeSetTemplate(df, template);
    return [df stringFromDate:date];
}

static NSString* AXTimeHolidayName(NSString* identifier)
{
    return identifier ? AXLocalizedString([@"holiday." stringByAppendingString:identifier]) : nil;
}

static NSInteger AXTimeDaysFromToday(NSDate* date)
{
    NSCalendar* cal = AXTimeGregorian();
    NSDate* today = [cal dateFromComponents:[cal components:NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit
                                                   fromDate:[NSDate date]]];
    return [cal components:NSDayCalendarUnit fromDate:today toDate:date options:0].day;
}

static id AXTimeNamedDayResponse(AXTimeRequest* req, NSString* refId)
{
    NSDate* date = AXTimeNamedDate(req);
    if (!date) {
        return AXSynthAddViewsWithUtterance(AXLocalizedString(@"date.none"), refId);
    }

    NSDateComponents* c = [AXTimeGregorian() components:NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit
                                               fromDate:date];
    NSString* holiday = AXTimeHolidayName(req.holiday ?: AXHolidayOnDay(c.year, c.month, c.day));
    NSInteger days = AXTimeDaysFromToday(date);
    NSString* spoken;
    if (req.kind == AXTimeQueryUntil) {
        NSInteger thisYear = [AXTimeGregorian() components:NSYearCalendarUnit fromDate:[NSDate date]].year;
        NSString* name = req.holiday ? holiday : AXTimeFormat(date, c.year == thisYear ? @"MMMMd" : @"MMMMdy");
        if (days == 0) {
            spoken = [NSString stringWithFormat:AXLocalizedString(@"until.today"), name];
        } else {
            spoken = [NSString stringWithFormat:AXLocalizedPluralString(days > 0 ? @"until" : @"since", labs(days)),
                                                (unsigned long)labs(days), name];
        }
    } else {
        NSString* when = AXTimeFormat(date, @"EEEEMMMMdy");
        BOOL past = days < 0;
        if (req.holiday) {
            spoken = [NSString
                stringWithFormat:AXLocalizedString(past ? @"date.holiday.past" : @"date.holiday"), holiday, when];
        } else if (holiday) {
            spoken = [NSString
                stringWithFormat:AXLocalizedString(past ? @"date.on.holiday.past" : @"date.on.holiday"), when, holiday];
        } else {
            spoken = [NSString stringWithFormat:AXLocalizedString(past ? @"date.on.past" : @"date.on"), when];
        }
    }

    return AXSynthAddViewsWithUtterance(spoken, refId);
}

- (id)buildDateResponseForRequest:(AXTimeRequest*)req refId:(NSString*)refId
{
    NSInteger offset = req.dayOffset;
    NSCalendar* cal = [NSCalendar currentCalendar];
    NSDateComponents* deltaComps = [[[NSDateComponents alloc] init] autorelease];
    deltaComps.day = offset;
    NSDate* target = [cal dateByAddingComponents:deltaComps toDate:[NSDate date] options:0];

    NSDateFormatter* df = [[[NSDateFormatter alloc] init] autorelease];
    [df setLocale:AXPluginLocale()];

    NSString* key;
    if (offset == 0) {
        AXTimeSetTemplate(df, @"EEEEMMMMdy");
        key = @"date.today";
    } else if (offset == 1 && req.dayIsRelative) {
        AXTimeSetTemplate(df, @"EEEEMMMMd");
        key = @"date.tomorrow";
    } else if (offset == -1) {
        AXTimeSetTemplate(df, @"EEEEMMMMd");
        key = @"date.yesterday";
    } else {
        AXTimeSetTemplate(df, @"EEEEMMMMd");
        key = @"date.other";
    }

    NSString* spoken = [NSString stringWithFormat:AXLocalizedString(key), [df stringFromDate:target]];

    return AXSynthAddViewsWithUtterance(spoken, refId);
}

- (NSDictionary*)parsers
{
    return @{@"en" : [[[AXTimeEnglish alloc] init] autorelease]};
}

- (id)responseForRequest:(id)request refId:(NSString*)refId
{
    if (![request isKindOfClass:[AXTimeRequest class]]) {
        return nil;
    }

    AXTimeRequest* req = request;

    if ((req.kind == AXTimeQueryDate && (req.holiday || req.month)) || req.kind == AXTimeQueryUntil) {
        return AXTimeNamedDayResponse(req, refId);
    }

    if (req.kind == AXTimeQueryDate) {
        return [self buildDateResponseForRequest:req refId:refId];
    }

    if (req.kind != AXTimeQueryTime) {
        return nil;
    }

    NSTimeZone* tz = req.timeZone;
    NSDateFormatter* df = [[[NSDateFormatter alloc] init] autorelease];
    [df setLocale:AXPluginLocale()];
    [df setDateStyle:NSDateFormatterNoStyle];
    [df setTimeStyle:NSDateFormatterShortStyle];
    if (tz) {
        [df setTimeZone:tz];
    }

    NSString* timeStr = [df stringFromDate:[NSDate date]];

    NSString* spoken;
    if (tz) {
        spoken = [NSString stringWithFormat:AXLocalizedString(@"time.place"), AXCapitalizeWords(req.place), timeStr];
    } else {
        spoken = [NSString stringWithFormat:AXLocalizedString(@"time.here"), timeStr];
    }

    return AXSynthClockResponseForTimeZone(tz, spoken, refId);
}

@end
