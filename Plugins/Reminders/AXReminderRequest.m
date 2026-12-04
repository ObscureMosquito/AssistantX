#import "AXReminderRequest.h"

@implementation AXReminderRequest

- (instancetype)init
{
    if ((self = [super init])) {
        _dayOffset = -1;
        _hour = -1;
    }

    return self;
}

- (void)dealloc
{
    [_subject release];
    [_identifier release];
    [_repeatUnit release];
    [super dealloc];
}

static NSString* const AXRemoveTokenPrefix = @"assistantx reminders remove ";

+ (NSString*)removeTokenFor:(NSURL*)identifier
{
    NSData* bytes = [identifier.absoluteString dataUsingEncoding:NSUTF8StringEncoding];
    if (bytes.length == 0) {
        return nil;
    }

    NSMutableString* hex = [NSMutableString stringWithString:AXRemoveTokenPrefix];
    const unsigned char* b = bytes.bytes;
    for (NSUInteger i = 0; i < bytes.length; i++) {
        [hex appendFormat:@"%02x", b[i]];
    }
    return hex;
}

+ (instancetype)requestForToken:(NSString*)text
{
    NSString* t = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (![t hasPrefix:AXRemoveTokenPrefix]) {
        return nil;
    }

    NSString* hex = [t substringFromIndex:AXRemoveTokenPrefix.length];
    if (hex.length == 0 || hex.length % 2) {
        return nil;
    }

    NSMutableData* bytes = [NSMutableData dataWithCapacity:hex.length / 2];
    for (NSUInteger i = 0; i < hex.length; i += 2) {
        unsigned value = 0;
        NSScanner* scanner = [NSScanner scannerWithString:[hex substringWithRange:NSMakeRange(i, 2)]];
        if (![scanner scanHexInt:&value] || !scanner.isAtEnd) {
            return nil;
        }

        unsigned char c = (unsigned char)value;
        [bytes appendBytes:&c length:1];
    }
    NSString* url = [[[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding] autorelease];
    NSURL* identifier = url ? [NSURL URLWithString:url] : nil;
    if (!identifier) {
        return nil;
    }

    AXReminderRequest* request = [[[self alloc] init] autorelease];
    request.action = AXReminderActionRemove;
    request.identifier = identifier;
    return request;
}

- (void)takeWhenFrom:(AXReminderRequest*)o
{
    self.dayOffset = o.dayOffset;
    self.weekday = o.weekday;
    self.hour = o.hour;
    self.minute = o.minute;
    self.meridiem = o.meridiem;
    self.partOfDay = o.partOfDay;
    self.delay = o.delay;
    self.month = o.month;
    self.day = o.day;
    self.year = o.year;
    self.nextWeek = o.nextWeek;
    self.repeatUnit = o.repeatUnit;
}

- (BOOL)hasWhen
{
    return _dayOffset >= 0 || _weekday > 0 || _hour >= 0 || _month > 0 || _nextWeek || _repeatUnit ||
           _partOfDay != AXReminderPartOfDayNone || _delay > 0;
}

static NSInteger AXDefaultHour(AXReminderPartOfDay part)
{
    switch (part) {
    case AXReminderPartOfDayAfternoon:
        return 15;
    case AXReminderPartOfDayEvening:
        return 18;
    case AXReminderPartOfDayNight:
        return 21;
    default:
        return 9;
    }
}

static NSInteger AXHour24(NSInteger hour, NSInteger minute, AXReminderMeridiem meridiem, AXReminderPartOfDay part,
                          BOOL today, NSDateComponents* now)
{
    if (hour > 12 || hour == 0) {
        return hour % 24;
    }

    if (meridiem == AXReminderMeridiemAM) {
        return hour == 12 ? 0 : hour;
    }

    if (meridiem == AXReminderMeridiemPM) {
        return hour == 12 ? 12 : hour + 12;
    }

    if (part == AXReminderPartOfDayMorning) {
        return hour == 12 ? 0 : hour;
    }

    if (part != AXReminderPartOfDayNone) {
        return hour == 12 ? 12 : hour + 12;
    }

    NSInteger am = hour == 12 ? 0 : hour, pm = hour == 12 ? 12 : hour + 12;
    if (today) {
        NSInteger nowMinutes = now.hour * 60 + now.minute;
        if (am * 60 + minute > nowMinutes) {
            return am;
        }

        if (pm * 60 + minute > nowMinutes) {
            return pm;
        }

        return pm;
    }

    return hour >= 7 && hour <= 11 ? am : pm;
}

- (NSDate*)dueDateOnDate:(NSDateComponents*)today now:(NSDate*)now calendar:(NSCalendar*)calendar
{
    BOOL isToday = !_year && _month == today.month && _day == today.day;
    NSDateComponents* due = [[[NSDateComponents alloc] init] autorelease];
    due.year = _year ?: today.year;
    due.month = _month;
    due.day = _day;
    due.hour = _hour >= 0 ? AXHour24(_hour, _minute, _meridiem, _partOfDay, isToday, today) : AXDefaultHour(_partOfDay);
    due.minute = _hour >= 0 ? _minute : 0;
    NSDate* date = [calendar dateFromComponents:due];
    if (!_year && [date compare:now] != NSOrderedDescending) {
        due.year += 1;
        date = [calendar dateFromComponents:due];
    }

    return date;
}

- (NSDate*)dueDateFrom:(NSDate*)now calendar:(NSCalendar*)calendar
{
    if (![self hasWhen]) {
        return nil;
    }

    if (_delay > 0 && _dayOffset < 0 && _weekday == 0 && _hour < 0) {
        return [now dateByAddingTimeInterval:_delay];
    }

    NSDateComponents* today = [calendar components:NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit |
                                                   NSWeekdayCalendarUnit | NSHourCalendarUnit | NSMinuteCalendarUnit
                                          fromDate:now];
    NSInteger days = 0;
    BOOL daySaid = YES;
    if (_month > 0) {
        return [self dueDateOnDate:today now:now calendar:calendar];
    }

    if (_dayOffset >= 0) {
        days = _dayOffset;
    } else if (_weekday > 0) {
        days = (_weekday - today.weekday + 7) % 7;
    } else if (_nextWeek) {
        days = (2 - today.weekday + 7) % 7 ?: 7;
    } else {
        daySaid = NO;
    }

    NSInteger hour, minute = 0;
    if (_hour >= 0) {
        hour = AXHour24(_hour, _minute, _meridiem, _partOfDay, days == 0, today);
        minute = _minute;
    } else {
        hour = AXDefaultHour(_partOfDay);
    }

    NSDateComponents* due = [[[NSDateComponents alloc] init] autorelease];
    due.year = today.year;
    due.month = today.month;
    due.day = today.day + days;
    due.hour = hour;
    due.minute = minute;
    NSDate* date = [calendar dateFromComponents:due];
    if ([date compare:now] != NSOrderedDescending) {
        if (!daySaid) {
            due.day += 1;
        } else if (_weekday > 0 && _dayOffset < 0) {
            due.day += 7;
        }

        date = [calendar dateFromComponents:due];
    }

    return date;
}

@end
