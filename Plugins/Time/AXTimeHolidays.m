#import "AXTimeHolidays.h"

typedef enum { AXFixed, AXNthWeekday, AXLastWeekday, AXFromEaster } AXHolidayRule;

typedef struct
{
    const char* identifier;
    AXHolidayRule rule;
    NSInteger month, day;
    NSInteger weekday;
} AXHoliday;

static const AXHoliday kHolidays[] = {
    {"new-years-day", AXFixed, 1, 1, 0},      {"mlk-day", AXNthWeekday, 1, 3, 2},
    {"valentines-day", AXFixed, 2, 14, 0},    {"presidents-day", AXNthWeekday, 2, 3, 2},
    {"st-patricks-day", AXFixed, 3, 17, 0},   {"good-friday", AXFromEaster, 0, 0, -2},
    {"easter", AXFromEaster, 0, 0, 0},        {"mothers-day", AXNthWeekday, 5, 2, 1},
    {"memorial-day", AXLastWeekday, 5, 0, 2}, {"fathers-day", AXNthWeekday, 6, 3, 1},
    {"independence-day", AXFixed, 7, 4, 0},   {"labor-day", AXNthWeekday, 9, 1, 2},
    {"columbus-day", AXNthWeekday, 10, 2, 2}, {"halloween", AXFixed, 10, 31, 0},
    {"veterans-day", AXFixed, 11, 11, 0},     {"thanksgiving", AXNthWeekday, 11, 4, 5},
    {"christmas-eve", AXFixed, 12, 24, 0},    {"christmas", AXFixed, 12, 25, 0},
    {"new-years-eve", AXFixed, 12, 31, 0},
};

NSCalendar* AXTimeGregorian(void)
{
    NSCalendar* cal = [[[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar] autorelease];
    [cal setTimeZone:[NSTimeZone localTimeZone]];
    return cal;
}

static NSInteger AXDaysInMonth(NSInteger year, NSInteger month)
{
    static const NSInteger days[] = {31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31};
    BOOL leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;
    return month == 2 && leap ? 29 : days[month - 1];
}

static NSInteger AXWeekdayOf(NSInteger year, NSInteger month, NSInteger day)
{
    if (month < 3) {
        month += 12;
        year--;
    }

    NSInteger k = year % 100, j = year / 100;
    NSInteger h = (day + 13 * (month + 1) / 5 + k + k / 4 + j / 4 + 5 * j) % 7;
    return (h + 6) % 7 + 1;
}

static void AXEaster(NSInteger year, NSInteger* outMonth, NSInteger* outDay)
{
    NSInteger a = year % 19, b = year / 100, c = year % 100, d = b / 4, e = b % 4;
    NSInteger f = (b + 8) / 25, g = (b - f + 1) / 3, h = (19 * a + b - d - g + 15) % 30;
    NSInteger i = c / 4, k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7;
    NSInteger m = (a + 11 * h + 22 * l) / 451;
    *outMonth = (h + l - 7 * m + 114) / 31;
    *outDay = (h + l - 7 * m + 114) % 31 + 1;
}

static void AXRuleDay(const AXHoliday* h, NSInteger year, NSInteger* outMonth, NSInteger* outDay)
{
    NSInteger month = h->month, day = h->day;
    switch (h->rule) {
    case AXFixed:
        break;
    case AXNthWeekday: {
        NSInteger first = AXWeekdayOf(year, month, 1);
        day = 1 + (h->weekday - first + 7) % 7 + 7 * (h->day - 1);
        break;
    }
    case AXLastWeekday: {
        NSInteger last = AXDaysInMonth(year, month);
        day = last - (AXWeekdayOf(year, month, last) - h->weekday + 7) % 7;
        break;
    }
    case AXFromEaster: {
        AXEaster(year, &month, &day);
        day += h->weekday;
        while (day < 1 && month > 1) {
            month--;
            day += AXDaysInMonth(year, month);
        }
        while (month < 12 && day > AXDaysInMonth(year, month)) {
            day -= AXDaysInMonth(year, month);
            month++;
        }
        break;
    }
    }
    *outMonth = month;
    *outDay = day;
}

BOOL AXHolidayInYear(NSString* identifier, NSInteger year, NSInteger* outMonth, NSInteger* outDay)
{
    for (size_t i = 0; i < sizeof kHolidays / sizeof kHolidays[0]; i++) {
        if (![identifier isEqualToString:@(kHolidays[i].identifier)]) {
            continue;
        }

        AXRuleDay(&kHolidays[i], year, outMonth, outDay);
        return YES;
    }
    return NO;
}

NSString* AXHolidayOnDay(NSInteger year, NSInteger month, NSInteger day)
{
    for (size_t i = 0; i < sizeof kHolidays / sizeof kHolidays[0]; i++) {
        NSInteger m = 0, d = 0;
        AXRuleDay(&kHolidays[i], year, &m, &d);
        if (m == month && d == day) {
            return @(kHolidays[i].identifier);
        }
    }
    return nil;
}
