#import "AXReminderEnglish.h"

typedef struct
{
    NSInteger dayOffset, weekday, hour, minute;
    AXReminderMeridiem meridiem;
    AXReminderPartOfDay part;
    NSTimeInterval delay;
    NSInteger month, day;
    BOOL nextWeek;
    NSString* repeatUnit;
} AXWhen;

static AXWhen AXWhenNone(void)
{
    AXWhen w = {-1, 0, -1, 0, AXReminderMeridiemUnknown, AXReminderPartOfDayNone, 0, 0, 0, NO, nil};
    return w;
}

static void AXWhenApply(AXWhen w, AXReminderRequest* r)
{
    if (w.dayOffset >= 0) {
        r.dayOffset = w.dayOffset;
    }

    if (w.weekday > 0) {
        r.weekday = w.weekday;
    }

    if (w.hour >= 0) {
        r.hour = w.hour;
        r.minute = w.minute;
    }

    if (w.meridiem != AXReminderMeridiemUnknown) {
        r.meridiem = w.meridiem;
    }

    if (w.part != AXReminderPartOfDayNone) {
        r.partOfDay = w.part;
    }

    if (w.delay > 0) {
        r.delay = w.delay;
    }

    if (w.month > 0) {
        r.month = w.month;
        r.day = w.day;
    }

    if (w.nextWeek) {
        r.nextWeek = YES;
    }

    if (w.repeatUnit) {
        r.repeatUnit = w.repeatUnit;
    }
}

static NSString* AXMatchForm(NSString* token)
{
    NSString* lower = [[token lowercaseString] stringByReplacingOccurrencesOfString:@"’" withString:@"'"];
    NSCharacterSet* edge = [[NSCharacterSet alphanumericCharacterSet] invertedSet];
    lower = [lower stringByTrimmingCharactersInSet:edge];
    if ([lower isEqualToString:@"a.m"]) {
        return @"am";
    }

    if ([lower isEqualToString:@"p.m"]) {
        return @"pm";
    }

    return lower;
}

static NSDictionary* AXNumberWords(void)
{
    static NSDictionary* map = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = [@{
            @"zero" : @0,
            @"one" : @1,
            @"two" : @2,
            @"three" : @3,
            @"four" : @4,
            @"five" : @5,
            @"six" : @6,
            @"seven" : @7,
            @"eight" : @8,
            @"nine" : @9,
            @"ten" : @10,
            @"eleven" : @11,
            @"twelve" : @12,
            @"thirteen" : @13,
            @"fourteen" : @14,
            @"fifteen" : @15,
            @"sixteen" : @16,
            @"seventeen" : @17,
            @"eighteen" : @18,
            @"nineteen" : @19,
            @"twenty" : @20,
            @"thirty" : @30,
            @"forty" : @40,
            @"fifty" : @50,
        } retain];
    });
    return map;
}

static BOOL AXIsDigits(NSString* s)
{
    if (s.length == 0) {
        return NO;
    }

    return [s rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location == NSNotFound;
}

static NSInteger AXReadNumber(NSArray* w, NSUInteger i, NSUInteger end, NSUInteger* used)
{
    *used = 0;
    if (i >= end) {
        return -1;
    }

    if (AXIsDigits(w[i])) {
        *used = 1;
        return [w[i] integerValue];
    }

    NSNumber* first = AXNumberWords()[w[i]];
    if (!first) {
        return -1;
    }

    NSInteger value = first.integerValue;
    *used = 1;
    if (value >= 20 && value % 10 == 0 && i + 1 < end) {
        NSNumber* unit = AXNumberWords()[w[i + 1]];
        if (unit && unit.integerValue > 0 && unit.integerValue < 10) {
            value += unit.integerValue;
            *used = 2;
        }
    }

    return value;
}

static NSInteger AXWeekday(NSString* word)
{
    NSArray* days = @[ @"sunday", @"monday", @"tuesday", @"wednesday", @"thursday", @"friday", @"saturday" ];
    NSUInteger i = [days indexOfObject:word];
    return i == NSNotFound ? 0 : (NSInteger)i + 1;
}

static AXReminderPartOfDay AXPart(NSString* word)
{
    if ([word isEqualToString:@"morning"]) {
        return AXReminderPartOfDayMorning;
    }

    if ([word isEqualToString:@"afternoon"]) {
        return AXReminderPartOfDayAfternoon;
    }

    if ([word isEqualToString:@"evening"]) {
        return AXReminderPartOfDayEvening;
    }

    if ([word isEqualToString:@"night"]) {
        return AXReminderPartOfDayNight;
    }

    return AXReminderPartOfDayNone;
}

static BOOL AXIs(NSArray* w, NSUInteger i, NSUInteger end, NSString* word)
{
    return i < end && [w[i] isEqualToString:word];
}

static NSInteger AXMonth(NSString* word)
{
    NSArray* months = @[
        @"january", @"february", @"march", @"april", @"may", @"june", @"july", @"august", @"september", @"october",
        @"november", @"december"
    ];
    NSUInteger i = [months indexOfObject:word];
    return i == NSNotFound ? 0 : (NSInteger)i + 1;
}

static NSInteger AXOrdinal(NSString* word)
{
    NSArray* ordinals = @[
        @"first",     @"second",    @"third",       @"fourth",     @"fifth",      @"sixth",      @"seventh",
        @"eighth",    @"ninth",     @"tenth",       @"eleventh",   @"twelfth",    @"thirteenth", @"fourteenth",
        @"fifteenth", @"sixteenth", @"seventeenth", @"eighteenth", @"nineteenth", @"twentieth"
    ];
    NSUInteger i = [ordinals indexOfObject:word];
    if (i != NSNotFound) {
        return (NSInteger)i + 1;
    }

    return [word isEqualToString:@"thirtieth"] ? 30 : 0;
}

static NSInteger AXReadDay(NSArray* w, NSUInteger i, NSUInteger end, NSUInteger* used)
{
    *used = 0;
    if (i >= end) {
        return 0;
    }

    NSString* word = w[i];
    NSScanner* scan = [NSScanner scannerWithString:word];
    NSInteger value = 0;
    if ([scan scanInteger:&value]) {
        NSString* rest = [word substringFromIndex:scan.scanLocation];
        if (rest.length && ![@[ @"st", @"nd", @"rd", @"th" ] containsObject:rest]) {
            return 0;
        }

        if (value < 1 || value > 31) {
            return 0;
        }

        *used = 1;
        return value;
    }

    NSNumber* tens = AXNumberWords()[word];
    if ((tens.integerValue == 20 || tens.integerValue == 30) && i + 1 < end) {
        NSInteger unit = AXOrdinal(w[i + 1]) ?: [AXNumberWords()[w[i + 1]] integerValue];
        if (unit >= 1 && unit <= 9 && tens.integerValue + unit <= 31) {
            *used = 2;
            return tens.integerValue + unit;
        }
    }

    value = AXOrdinal(word) ?: tens.integerValue;
    if (value < 1 || value > 31) {
        return 0;
    }

    *used = 1;
    return value;
}

static NSUInteger AXMatchDate(NSArray* w, NSUInteger i, NSUInteger end, AXWhen* out)
{
    NSUInteger k = i, used = 0;
    if (AXIs(w, k, end, @"on")) {
        k++;
    }

    NSInteger month = k < end ? AXMonth(w[k]) : 0, day = 0;
    if (month) {
        k++;
        if (AXIs(w, k, end, @"the")) {
            k++;
        }

        day = AXReadDay(w, k, end, &used);
        if (!day) {
            return 0;
        }

        k += used;
    } else {
        if (AXIs(w, k, end, @"the")) {
            k++;
        }

        day = AXReadDay(w, k, end, &used);
        if (!day) {
            return 0;
        }

        k += used;
        if (AXIs(w, k, end, @"of")) {
            k++;
        }

        month = k < end ? AXMonth(w[k]) : 0;
        if (!month) {
            return 0;
        }

        k++;
    }

    out->month = month;
    out->day = day;
    return k - i;
}

static NSUInteger AXMatchRepeat(NSArray* w, NSUInteger i, NSUInteger end, AXWhen* out)
{
    NSDictionary* adverbs = @{
        @"daily" : @"Day",
        @"everyday" : @"Day",
        @"weekly" : @"Week",
        @"monthly" : @"Month",
        @"yearly" : @"Year",
        @"annually" : @"Year"
    };
    if (i < end && adverbs[w[i]]) {
        out->repeatUnit = adverbs[w[i]];
        return 1;
    }

    BOOL every = AXIs(w, i, end, @"every") || AXIs(w, i, end, @"each");
    BOOL on = AXIs(w, i, end, @"on");
    if ((!every && !on) || i + 1 >= end) {
        return 0;
    }

    NSString* next = w[i + 1];
    NSString* single = [next hasSuffix:@"s"] ? [next substringToIndex:next.length - 1] : next;
    if (AXWeekday(single) && (every || ![single isEqualToString:next])) {
        out->repeatUnit = @"Week";
        out->weekday = AXWeekday(single);
        NSUInteger k = i + 2;
        if (k < end && AXPart(w[k])) {
            out->part = AXPart(w[k++]);
        }

        return k - i;
    }

    if (!every) {
        return 0;
    }

    NSDictionary* units = @{@"day" : @"Day", @"week" : @"Week", @"month" : @"Month", @"year" : @"Year"};
    if (units[next]) {
        out->repeatUnit = units[next];
        return 2;
    }

    if (AXPart(next)) {
        out->repeatUnit = @"Day";
        out->part = AXPart(next);
        return 2;
    }

    return 0;
}

static NSUInteger AXMatchDay(NSArray* w, NSUInteger i, NSUInteger end, AXWhen* out)
{
    NSUInteger k = i;
    if (AXIs(w, k, end, @"next") && AXIs(w, k + 1, end, @"week")) {
        out->nextWeek = YES;
        return 2;
    }

    NSUInteger used = AXMatchRepeat(w, k, end, out);
    if (!used) {
        used = AXMatchDate(w, k, end, out);
    }

    if (used) {
        return used;
    }

    if (AXIs(w, k, end, @"today")) {
        out->dayOffset = 0;
        return 1;
    }

    if (AXIs(w, k, end, @"tonight")) {
        out->dayOffset = 0;
        out->part = AXReminderPartOfDayNight;
        return 1;
    }

    if (AXIs(w, k, end, @"the") && AXIs(w, k + 1, end, @"day") && AXIs(w, k + 2, end, @"after") &&
        AXIs(w, k + 3, end, @"tomorrow")) {
        out->dayOffset = 2;
        return 4;
    }
    if (AXIs(w, k, end, @"tomorrow")) {
        out->dayOffset = 1;
        if (k + 1 < end && AXPart(w[k + 1])) {
            out->part = AXPart(w[k + 1]);
            return 2;
        }

        return 1;
    }

    if (AXIs(w, k, end, @"this") && k + 1 < end && AXPart(w[k + 1])) {
        out->dayOffset = 0;
        out->part = AXPart(w[k + 1]);
        return 2;
    }

    if (AXIs(w, k, end, @"in") && AXIs(w, k + 1, end, @"the") && k + 2 < end && AXPart(w[k + 2])) {
        out->part = AXPart(w[k + 2]);
        return 3;
    }

    if (AXIs(w, k, end, @"at") && AXIs(w, k + 1, end, @"night")) {
        out->part = AXReminderPartOfDayNight;
        return 2;
    }

    if (AXIs(w, k, end, @"on")) {
        k++;
    }

    if (AXIs(w, k, end, @"next") || AXIs(w, k, end, @"this")) {
        k++;
    }

    if (k < end && AXWeekday(w[k])) {
        out->weekday = AXWeekday(w[k]);
        k++;
        if (k < end && AXPart(w[k])) {
            out->part = AXPart(w[k++]);
        }

        return k - i;
    }

    return 0;
}

static NSUInteger AXMatchClock(NSArray* w, NSUInteger i, NSUInteger end, AXWhen* out)
{
    NSUInteger k = i;
    BOOL at = AXIs(w, k, end, @"at") || AXIs(w, k, end, @"by");
    if (at) {
        k++;
    }

    if (AXIs(w, k, end, @"noon")) {
        out->hour = 12;
        out->minute = 0;
        out->meridiem = AXReminderMeridiemPM;
        return k + 1 - i;
    }

    if (AXIs(w, k, end, @"midnight")) {
        out->hour = 0;
        out->minute = 0;
        out->meridiem = AXReminderMeridiemAM;
        return k + 1 - i;
    }

    if (k >= end) {
        return 0;
    }

    NSInteger hour = -1, minute = 0;
    AXReminderMeridiem meridiem = AXReminderMeridiemUnknown;
    NSString* token = w[k];
    NSScanner* scanner = [NSScanner scannerWithString:token];
    scanner.charactersToBeSkipped = nil;
    NSString *hourDigits = nil, *minuteDigits = nil;
    if ([scanner scanCharactersFromSet:[NSCharacterSet decimalDigitCharacterSet] intoString:&hourDigits]) {
        if ([scanner scanString:@":" intoString:NULL] || [scanner scanString:@"." intoString:NULL]) {
            [scanner scanCharactersFromSet:[NSCharacterSet decimalDigitCharacterSet] intoString:&minuteDigits];
        }

        NSString* rest = [token substringFromIndex:scanner.scanLocation];
        if ([rest isEqualToString:@"am"]) {
            meridiem = AXReminderMeridiemAM;
        } else if ([rest isEqualToString:@"pm"]) {
            meridiem = AXReminderMeridiemPM;
        } else if (rest.length > 0) {
            return 0;
        }

        if (!minuteDigits && (hourDigits.length == 3 || hourDigits.length == 4)) {
            minuteDigits = [hourDigits substringFromIndex:hourDigits.length - 2];
            hourDigits = [hourDigits substringToIndex:hourDigits.length - 2];
        }

        if (hourDigits.length > 2 || (minuteDigits && minuteDigits.length != 2)) {
            return 0;
        }

        hour = hourDigits.integerValue;
        minute = minuteDigits.integerValue;
        k++;
    } else {
        NSUInteger used = 0;
        hour = AXReadNumber(w, k, end, &used);
        if (hour < 0 || used == 0) {
            return 0;
        }

        k += used;
        if (AXIs(w, k, end, @"hundred")) {
            k++;
        }

        NSInteger m = AXReadNumber(w, k, end, &used);
        if (m >= 0 && used > 0 && !AXIs(w, k, end, @"one")) {
            minute = m;
            k += used;
        } else if (AXIs(w, k, end, @"oh") || AXIs(w, k, end, @"o")) {
            NSInteger single = AXReadNumber(w, k + 1, end, &used);
            if (single >= 0 && single < 10 && used == 1) {
                minute = single;
                k += 2;
            }
        }
    }

    if (hour > 23 || minute > 59) {
        return 0;
    }

    BOOL clockWord = NO;
    if (AXIs(w, k, end, @"o'clock") || AXIs(w, k, end, @"oclock")) {
        clockWord = YES;
        k++;
    }

    if (AXIs(w, k, end, @"am")) {
        meridiem = AXReminderMeridiemAM;
        k++;
    } else if (AXIs(w, k, end, @"pm")) {
        meridiem = AXReminderMeridiemPM;
        k++;
    } else if (AXIs(w, k, end, @"a") && AXIs(w, k + 1, end, @"m")) {
        meridiem = AXReminderMeridiemAM;
        k += 2;
    } else if (AXIs(w, k, end, @"p") && AXIs(w, k + 1, end, @"m")) {
        meridiem = AXReminderMeridiemPM;
        k += 2;
    }

    if (!at && !clockWord && meridiem == AXReminderMeridiemUnknown) {
        return 0;
    }

    if (meridiem != AXReminderMeridiemUnknown && (hour == 0 || hour > 12)) {
        return 0;
    }

    out->hour = hour;
    out->minute = minute;
    out->meridiem = meridiem;
    return k - i;
}

static NSUInteger AXMatchDelay(NSArray* w, NSUInteger i, NSUInteger end, AXWhen* out)
{
    if (!AXIs(w, i, end, @"in")) {
        return 0;
    }

    NSUInteger k = i + 1;
    if (AXIs(w, k, end, @"half") && (AXIs(w, k + 1, end, @"an") || AXIs(w, k + 1, end, @"a")) &&
        AXIs(w, k + 2, end, @"hour")) {
        out->delay = 30 * 60;
        return k + 3 - i;
    }
    NSInteger count;
    NSUInteger used = 0;
    if (AXIs(w, k, end, @"a") || AXIs(w, k, end, @"an")) {
        count = 1;
        used = 1;
    } else {
        count = AXReadNumber(w, k, end, &used);
    }

    if (count <= 0 || used == 0) {
        return 0;
    }

    k += used;
    if (k >= end) {
        return 0;
    }

    NSString* unit = w[k];
    NSTimeInterval seconds = 0;
    if ([unit hasPrefix:@"min"]) {
        seconds = 60;
    } else if ([unit isEqualToString:@"hour"] || [unit isEqualToString:@"hours"]) {
        seconds = 3600;
    } else if ([unit isEqualToString:@"day"] || [unit isEqualToString:@"days"]) {
        seconds = 86400;
    } else if ([unit isEqualToString:@"week"] || [unit isEqualToString:@"weeks"]) {
        seconds = 7 * 86400;
    }

    if (seconds == 0) {
        return 0;
    }

    out->delay = count * seconds;
    return k + 1 - i;
}

static NSUInteger AXMatchWhen(NSArray* w, NSUInteger i, NSUInteger end, AXWhen* out)
{
    AXWhen when = AXWhenNone();
    NSUInteger used = AXMatchDelay(w, i, end, &when);
    if (!used) {
        used = AXMatchDay(w, i, end, &when);
    }

    if (!used) {
        used = AXMatchClock(w, i, end, &when);
    }

    if (used) {
        *out = when;
    }

    return used;
}

static void AXStripWhen(NSArray* w, NSUInteger* start, NSUInteger* end, AXReminderRequest* r)
{
    NSArray* joiners = @[ @"to", @"that", @"about", @"of" ];
    BOOL changed = YES;
    while (changed && *start < *end) {
        changed = NO;
        AXWhen when;
        NSUInteger used = AXMatchWhen(w, *start, *end, &when);
        if (used) {
            AXWhenApply(when, r);
            *start += used;
            changed = YES;
            continue;
        }

        if ([joiners containsObject:w[*start]] && *start + 1 < *end) {
            (*start)++;
            changed = YES;
            continue;
        }

        if ([w[*end - 1] isEqualToString:@"please"]) {
            (*end)--;
            changed = YES;
            continue;
        }

        for (NSUInteger j = *start + 1; j < *end; j++) {
            if (AXMatchWhen(w, j, *end, &when) == *end - j) {
                AXWhenApply(when, r);
                *end = j;
                changed = YES;
                break;
            }
        }
    }
}

static NSInteger AXFind(NSArray* w, NSArray* phrase, NSUInteger from)
{
    if (phrase.count == 0 || w.count < phrase.count) {
        return -1;
    }

    for (NSUInteger i = from; i + phrase.count <= w.count; i++) {
        BOOL all = YES;
        for (NSUInteger j = 0; j < phrase.count && all; j++) {
            all = [w[i + j] isEqualToString:phrase[j]];
        }
        if (all) {
            return (NSInteger)i;
        }
    }
    return -1;
}

static NSInteger AXAfterAny(NSArray* w, NSArray* phrases)
{
    for (NSString* phrase in phrases) {
        NSArray* p = [phrase componentsSeparatedByString:@" "];
        NSInteger at = AXFind(w, p, 0);
        if (at >= 0) {
            return at + (NSInteger)p.count;
        }
    }
    return -1;
}

static BOOL AXHasAny(NSArray* w, NSArray* phrases)
{
    for (NSString* phrase in phrases) {
        if (AXFind(w, [phrase componentsSeparatedByString:@" "], 0) >= 0) {
            return YES;
        }
    }
    return NO;
}

static NSString* AXSubject(NSArray* raw, NSUInteger start, NSUInteger end, BOOL capitalized)
{
    if (start >= end) {
        return nil;
    }

    NSString* text = [[raw subarrayWithRange:NSMakeRange(start, end - start)] componentsJoinedByString:@" "];
    text = [text stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" .,!?;:\"'“”"]];
    if (text.length == 0) {
        return nil;
    }

    if (!capitalized) {
        return text;
    }

    return [[[text substringToIndex:1] uppercaseString] stringByAppendingString:[text substringFromIndex:1]];
}

@implementation AXReminderEnglish

+ (AXReminderEnglish*)shared
{
    static AXReminderEnglish* parser = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        parser = [[AXReminderEnglish alloc] init];
    });
    return parser;
}

- (id)requestForText:(NSString*)text
{
    NSMutableArray *raw = [NSMutableArray array], *w = [NSMutableArray array];
    for (NSString* token in
         [(text ?: @"") componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
        NSString* form = AXMatchForm(token);
        if (form.length == 0) {
            continue;
        }

        [raw addObject:token];
        [w addObject:form];
    }
    AXReminderRequest* r = [[[AXReminderRequest alloc] init] autorelease];
    BOOL reminderWord = AXHasAny(w, @[ @"reminder", @"reminders" ]);
    BOOL removeVerb = AXHasAny(w, @[ @"delete", @"remove", @"erase", @"cancel" ]);

    NSArray* last =
        @[ @"remove", @"remove it", @"remove that", @"remove this", @"delete it", @"delete that", @"delete this" ];
    if ([last containsObject:[w componentsJoinedByString:@" "]]) {
        r.action = AXReminderActionRemove;
        return r;
    }

    if (reminderWord && removeVerb) {
        r.action = AXReminderActionRemove;
        NSInteger after = AXAfterAny(w, @[
            @"reminder about", @"reminder to", @"reminder for", @"reminder called", @"reminder named",
            @"reminder that says", @"reminders about", @"reminders for"
        ]);
        NSInteger reminderAt = AXFind(w, @[ @"reminder" ], 0);
        NSUInteger start = 0, end = 0;
        if (after >= 0) {
            start = after;
            end = w.count;
        } else if (reminderAt > 0) {
            NSInteger from = reminderAt;
            while (from > 0 && ![@[ @"the", @"my", @"that", @"this" ] containsObject:w[from - 1]] &&
                   ![@[ @"delete", @"remove", @"erase", @"cancel" ] containsObject:w[from - 1]]) {
                from--;
            }
            start = from;
            end = reminderAt;
        }

        r.subject = AXSubject(raw, start, end, NO);
        return r;
    }

    NSArray* createVerbs = @[
        @"remind me", @"set a reminder", @"set reminder", @"set up a reminder", @"create a reminder",
        @"make a reminder", @"add a reminder", @"new reminder", @"don't let me forget", @"dont let me forget",
        @"don't forget", @"dont forget"
    ];
    NSInteger after = AXAfterAny(w, createVerbs);
    if (after >= 0) {
        r.action = AXReminderActionCreate;
        NSUInteger start = after, end = w.count;
        AXWhen when;
        if (AXIs(w, start, end, @"for") && AXMatchWhen(w, start + 1, end, &when)) {
            start++;
        }

        AXStripWhen(w, &start, &end, r);
        r.subject = AXSubject(raw, start, end, YES);
        return r;
    }

    NSInteger add = AXFind(w, @[ @"add" ], 0), put = AXFind(w, @[ @"put" ], 0);
    NSInteger verb = add >= 0 ? add : put;
    NSInteger list = AXFind(w, @[ @"to", @"my", @"reminders" ], 0);
    if (list < 0) {
        list = AXFind(w, @[ @"on", @"my", @"reminders" ], 0);
    }

    if (list < 0) {
        list = AXFind(w, @[ @"to", @"my", @"reminder", @"list" ], 0);
    }

    if (verb >= 0 && list > verb + 1) {
        r.action = AXReminderActionCreate;
        NSUInteger tail = list + 3, tailEnd = w.count;
        if (tail < tailEnd && [w[tail] isEqualToString:@"list"]) {
            tail++;
        }

        AXStripWhen(w, &tail, &tailEnd, r);
        NSUInteger start = verb + 1, end = list;
        AXStripWhen(w, &start, &end, r);
        r.subject = AXSubject(raw, start, end, YES);
        return r;
    }

    if (reminderWord && !removeVerb && AXHasAny(w, @[
            @"what", @"what's", @"whats", @"show", @"list", @"read", @"do i have", @"check", @"tell me", @"any"
        ])) {
        r.action = AXReminderActionShow;
        if (AXHasAny(w, @[ @"today", @"tonight" ])) {
            r.dayOffset = 0;
        } else if (AXHasAny(w, @[ @"tomorrow" ])) {
            r.dayOffset = 1;
        }

        return r;
    }

    NSUInteger start = 0, end = w.count;
    AXStripWhen(w, &start, &end, r);
    r.subject = AXSubject(raw, start, end, YES);
    return r;
}

@end
