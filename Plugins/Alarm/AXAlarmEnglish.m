#import "AXAlarmEnglish.h"

static NSDictionary* AXWordToNumber(void)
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

static NSInteger AXReadNumberWords(NSArray* words, NSUInteger* idx)
{
    NSDictionary* m = AXWordToNumber();
    NSInteger total = 0;
    NSUInteger i = *idx;
    while (i < words.count) {
        NSNumber* n = m[words[i]];
        if (!n) {
            break;
        }

        NSInteger v = n.integerValue;
        if (v < 10 && total > 0 && total % 10 == 0) {
            total += v;
        } else if (total == 0) {
            total = v;
        } else {
            break;
        }

        i++;
    }
    *idx = i;
    return total;
}

static AXAlarmMeridiem AXMeridiemFromWords(NSArray* words)
{
    for (NSUInteger i = 0; i < words.count; i++) {
        NSString* w = words[i];
        if ([w isEqualToString:@"am"]) {
            return AXAlarmMeridiemAM;
        }

        if ([w isEqualToString:@"pm"]) {
            return AXAlarmMeridiemPM;
        }

        if ([w isEqualToString:@"morning"]) {
            return AXAlarmMeridiemAM;
        }

        if ([w isEqualToString:@"afternoon"] || [w isEqualToString:@"evening"] || [w isEqualToString:@"night"] ||
            [w isEqualToString:@"tonight"]) {
            return AXAlarmMeridiemPM;
        }
        if (i + 1 < words.count && [words[i + 1] isEqualToString:@"m"]) {
            if ([w isEqualToString:@"a"]) {
                return AXAlarmMeridiemAM;
            }

            if ([w isEqualToString:@"p"]) {
                return AXAlarmMeridiemPM;
            }
        }
    }
    return AXAlarmMeridiemUnknown;
}

static BOOL AXDigitTime(NSString* word, NSInteger* outHour, NSInteger* outMinute, BOOL* outTwentyFour,
                        AXAlarmMeridiem* outGlued)
{
    NSScanner* scanner = [NSScanner scannerWithString:word];
    [scanner setCharactersToBeSkipped:nil];
    NSCharacterSet* digits = [NSCharacterSet decimalDigitCharacterSet];
    NSString *hourDigits = nil, *minuteDigits = nil;
    if (![scanner scanCharactersFromSet:digits intoString:&hourDigits]) {
        return NO;
    }

    if ([scanner scanString:@":" intoString:NULL] || [scanner scanString:@"." intoString:NULL]) {
        if (![scanner scanCharactersFromSet:digits intoString:&minuteDigits]) {
            return NO;
        }
    }

    NSString* rest = [word substringFromIndex:scanner.scanLocation];
    AXAlarmMeridiem glued = AXAlarmMeridiemUnknown;
    if ([rest isEqualToString:@"am"]) {
        glued = AXAlarmMeridiemAM;
    } else if ([rest isEqualToString:@"pm"]) {
        glued = AXAlarmMeridiemPM;
    } else if (rest.length > 0) {
        return NO;
    }

    *outHour = -1;
    if (!minuteDigits && (hourDigits.length == 3 || hourDigits.length == 4)) {
        minuteDigits = [hourDigits substringFromIndex:hourDigits.length - 2];
        hourDigits = [hourDigits substringToIndex:hourDigits.length - 2];
    }

    if (hourDigits.length > 2 || (minuteDigits && minuteDigits.length != 2)) {
        return YES;
    }

    NSInteger hour = hourDigits.integerValue;
    NSInteger minute = minuteDigits ? minuteDigits.integerValue : 0;
    if (minute > 59) {
        return YES;
    }

    BOOL twentyFour = (hour == 0 || hour > 12 || (hourDigits.length == 2 && [hourDigits hasPrefix:@"0"]));
    if (hour > 23 || (twentyFour && glued != AXAlarmMeridiemUnknown)) {
        return YES;
    }

    *outHour = hour;
    *outMinute = minute;
    *outTwentyFour = twentyFour;
    *outGlued = glued;
    return YES;
}

static BOOL AXEnglishTime(NSString* lower, NSInteger* outHour, NSInteger* outMinute, BOOL* outExact)
{
    NSArray* words = [lower componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    NSInteger hour = -1, minute = 0;
    AXAlarmMeridiem meridiem = AXAlarmMeridiemUnknown;
    NSUInteger i = 0;
    while (i < words.count) {
        NSInteger digitHour = -1, digitMinute = 0;
        BOOL twentyFour = NO;
        AXAlarmMeridiem glued = AXAlarmMeridiemUnknown;
        if (AXDigitTime(words[i], &digitHour, &digitMinute, &twentyFour, &glued)) {
            if (digitHour < 0) {
                return NO;
            }

            if (twentyFour) {
                *outHour = digitHour;
                *outMinute = digitMinute;
                *outExact = YES;
                return YES;
            }

            if (digitHour < 1) {
                return NO;
            }

            hour = digitHour;
            minute = digitMinute;
            meridiem = glued;
            break;
        }

        if (!AXWordToNumber()[words[i]]) {
            i++;
            continue;
        }

        NSInteger n = AXReadNumberWords(words, &i);
        BOOL hundred = i < words.count && [words[i] isEqualToString:@"hundred"];
        if (hundred) {
            i++;
        }

        if (n < 1 || n > (hundred ? 23 : 12)) {
            return NO;
        }

        hour = n;
        if (i < words.count && AXWordToNumber()[words[i]]) {
            NSInteger m = AXReadNumberWords(words, &i);
            if (m >= 0 && m <= 59) {
                minute = m;
            }
        } else if (i + 1 < words.count && ([words[i] isEqualToString:@"oh"] || [words[i] isEqualToString:@"o"])) {
            NSNumber* m = AXWordToNumber()[words[i + 1]];
            if (m && m.integerValue < 10) {
                minute = m.integerValue;
            }
        }

        if (hour > 12) {
            *outHour = hour;
            *outMinute = minute;
            *outExact = YES;
            return YES;
        }

        break;
    }
    if (hour < 0) {
        return NO;
    }

    if (meridiem == AXAlarmMeridiemUnknown) {
        meridiem = AXMeridiemFromWords(words);
    }

    *outHour = AXAlarmResolveHour(hour, minute, meridiem);
    *outMinute = minute;
    *outExact = meridiem != AXAlarmMeridiemUnknown;
    return YES;
}

static NSInteger AXUnitSeconds(NSString* w)
{
    if ([@[ @"second", @"seconds", @"sec", @"secs" ] containsObject:w]) {
        return 1;
    }

    if ([@[ @"minute", @"minutes", @"min", @"mins" ] containsObject:w]) {
        return 60;
    }

    if ([@[ @"hour", @"hours", @"hr", @"hrs" ] containsObject:w]) {
        return 3600;
    }

    return 0;
}

static BOOL AXReadCount(NSArray* words, NSUInteger* idx, double* out)
{
    NSUInteger i = *idx;
    if (i >= words.count) {
        return NO;
    }

    NSString* w = words[i];
    if ([w isEqualToString:@"half"] && i + 1 < words.count && [@[ @"a", @"an" ] containsObject:words[i + 1]]) {
        *out = 0.5;
        *idx = i + 2;
        return YES;
    }

    if ([w isEqualToString:@"a"] || [w isEqualToString:@"an"]) {
        *out = 1;
        *idx = i + 1;
        return YES;
    }

    NSScanner* scan = [NSScanner scannerWithString:w];
    double d = 0;
    if ([scan scanDouble:&d] && scan.isAtEnd) {
        *out = d;
        *idx = i + 1;
        return YES;
    }

    if (AXWordToNumber()[w]) {
        *out = AXReadNumberWords(words, &i);
        *idx = i;
        return YES;
    }

    return NO;
}

static NSTimeInterval AXReadDelay(NSArray* words, NSRange* outRange)
{
    for (NSUInteger start = 0; start < words.count; start++) {
        if (![words[start] isEqualToString:@"in"]) {
            continue;
        }

        NSUInteger i = start + 1;
        NSTimeInterval total = 0;
        BOOL any = NO;
        while (i < words.count) {
            double count = 0;
            NSUInteger j = i;
            if (!AXReadCount(words, &j, &count) || j >= words.count) {
                break;
            }

            NSInteger unit = AXUnitSeconds(words[j]);
            if (!unit) {
                break;
            }

            total += count * unit;
            any = YES;
            i = j + 1;
            if (i + 2 < words.count + 0 && [words[i] isEqualToString:@"and"] && [words[i + 1] isEqualToString:@"a"] &&
                i + 2 < words.count && [words[i + 2] isEqualToString:@"half"]) {
                total += unit / 2.0;
                i += 3;
            }
            if (i < words.count && [words[i] isEqualToString:@"and"]) {
                i++;
            } else {
                break;
            }
        }
        if (any && total > 0) {
            *outRange = NSMakeRange(start, i - start);
            return total;
        }
    }
    return 0;
}

static NSArray* AXWeekdayNames(void)
{
    return @[ @"Sunday", @"Monday", @"Tuesday", @"Wednesday", @"Thursday", @"Friday", @"Saturday" ];
}

static NSInteger AXWeekdayWord(NSString* w, BOOL* plural)
{
    NSArray* names = AXWeekdayNames();
    for (NSUInteger d = 0; d < names.count; d++) {
        NSString* n = [names[d] lowercaseString];
        if ([w isEqualToString:n]) {
            if (plural) {
                *plural = NO;
            }

            return (NSInteger)d + 1;
        }

        if ([w isEqualToString:[n stringByAppendingString:@"s"]]) {
            if (plural) {
                *plural = YES;
            }

            return (NSInteger)d + 1;
        }
    }
    return 0;
}

static NSArray* AXMonthWords(void)
{
    return @[
        @"january", @"february", @"march", @"april", @"may", @"june", @"july", @"august", @"september", @"october",
        @"november", @"december"
    ];
}

static BOOL AXOrdinalWord(NSString* w)
{
    static NSSet* ordinals = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        ordinals =
            [[NSSet alloc] initWithObjects:@"first", @"second", @"third", @"fourth", @"fifth", @"sixth", @"seventh",
                                           @"eighth", @"ninth", @"tenth", @"eleventh", @"twelfth", @"thirteenth",
                                           @"fourteenth", @"fifteenth", @"sixteenth", @"seventeenth", @"eighteenth",
                                           @"nineteenth", @"twentieth", @"thirtieth", nil];
    });
    return [ordinals containsObject:w];
}

static BOOL AXDateWord(NSString* w)
{
    return [AXMonthWords() containsObject:w] || AXOrdinalWord(w) ||
           (([w hasSuffix:@"th"] || [w hasSuffix:@"st"] || [w hasSuffix:@"nd"] || [w hasSuffix:@"rd"]) &&
            [w integerValue] > 0);
}

#define AXAllDays 0xFEu
#define AXWorkDays 0x7Cu
#define AXWeekendDays 0x82u

static NSString* AXBare(NSString* w)
{
    return [w stringByTrimmingCharactersInSet:[NSCharacterSet punctuationCharacterSet]];
}

static NSUInteger AXDaysAt(NSArray* words, NSUInteger i, BOOL every, NSUInteger* length, NSInteger* named,
                           BOOL* repeats)
{
    NSString* w = AXBare(words[i]);
    *length = 1;
    if ([@[ @"daily", @"everyday" ] containsObject:w] || (every && [@[ @"day", @"days" ] containsObject:w])) {
        *repeats = YES;
        return AXAllDays;
    }

    if ([@[ @"weekday", @"weekdays" ] containsObject:w]) {
        *repeats = YES;
        return AXWorkDays;
    }

    if ([@[ @"weekend", @"weekends" ] containsObject:w]) {
        *repeats = YES;
        return AXWeekendDays;
    }

    BOOL plural = NO;
    NSInteger d = AXWeekdayWord(w, &plural);
    if (!d) {
        return 0;
    }

    if (plural) {
        *repeats = YES;
    }

    if (i + 2 < words.count && [@[ @"to", @"through", @"thru", @"until", @"till" ] containsObject:words[i + 1]]) {
        NSInteger e = AXWeekdayWord(AXBare(words[i + 2]), NULL);
        if (e) {
            NSUInteger bits = 0;
            for (NSInteger k = d;; k = k % 7 + 1) {
                bits |= 1u << k;
                if (k == e) {
                    break;
                }
            }
            *length = 3;
            *repeats = YES;
            return bits;
        }
    }

    (*named)++;
    return 1u << d;
}

static BOOL AXIsDayWord(NSString* w)
{
    NSUInteger length = 0;
    NSInteger named = 0;
    BOOL repeats = NO;
    return AXDaysAt(@[ w ], 0, YES, &length, &named, &repeats) != 0;
}

static void AXReadDays(NSArray* words, NSMutableIndexSet* used, NSArray** outDays, NSString** outLater)
{
    NSArray* names = AXWeekdayNames();
    NSUInteger include = 0, exclude = 0;
    NSInteger named = 0, single = 0;
    BOOL every = NO, repeats = NO, excluding = NO;
    for (NSUInteger i = 0; i < words.count; i++) {
        NSString* w = AXBare(words[i]);
        if ([@[ @"every", @"each" ] containsObject:w]) {
            every = YES;
            [used addIndex:i];
            continue;
        }

        NSUInteger skip = 0;
        if ([@[ @"except", @"excluding", @"besides" ] containsObject:w]) {
            skip = 1;
        } else if (([w isEqualToString:@"apart"] || [w isEqualToString:@"other"]) && i + 1 < words.count &&
                   [@[ @"from", @"than" ] containsObject:words[i + 1]]) {
            skip = 2;
        } else if ([w isEqualToString:@"but"]) {
            NSUInteger k = i + 1;
            while (k < words.count && [@[ @"not", @"on", @"the", @"for" ] containsObject:words[k]]) {
                k++;
            }
            if (k < words.count && AXIsDayWord(AXBare(words[k]))) {
                skip = k - i;
            }
        }

        if (skip) {
            excluding = YES;
            [used addIndexesInRange:NSMakeRange(i, skip)];
            i += skip - 1;
            continue;
        }

        NSUInteger length = 0;
        NSInteger before = named;
        NSUInteger bits = AXDaysAt(words, i, every, &length, &named, &repeats);
        if (bits) {
            if (excluding) {
                exclude |= bits;
                named = before;
            } else {
                include |= bits;
                if (named > before) {
                    single = AXWeekdayWord(w, NULL);
                }
            }

            [used addIndexesInRange:NSMakeRange(i, length)];
            i += length - 1;
            continue;
        }

        BOOL tensOrdinal =
            [@[ @"twenty", @"thirty" ] containsObject:w] && i + 1 < words.count && AXOrdinalWord(words[i + 1]);
        if (AXDateWord(w) || tensOrdinal) {
            NSUInteger from = i, to = i;
            while (from > 0 && [@[ @"on", @"the", @"of" ] containsObject:words[from - 1]]) {
                from--;
            }
            while (from > 0 && [AXMonthWords() containsObject:words[from - 1]]) {
                from--;
            }
            while (to + 1 < words.count && (AXDateWord(words[to + 1]) || [words[to + 1] isEqualToString:@"of"] ||
                                            [@[ @"twenty", @"thirty" ] containsObject:words[to]] ||
                                            ([@[ @"twenty", @"thirty" ] containsObject:words[to + 1]] &&
                                             to + 2 < words.count && AXOrdinalWord(words[to + 2])))) {
                to++;
            }
            NSString* said = [[words subarrayWithRange:NSMakeRange(from, to - from + 1)] componentsJoinedByString:@" "];
            if (!*outLater) {
                *outLater = [said hasPrefix:@"on "] ? said : [@"on " stringByAppendingString:said];
            }

            [used addIndexesInRange:NSMakeRange(from, to - from + 1)];
            i = to;
            continue;
        }

        if ([w isEqualToString:@"next"] && i + 1 < words.count &&
            [@[ @"week", @"month", @"year" ] containsObject:words[i + 1]]) {
            *outLater = [@"next " stringByAppendingString:words[i + 1]];
            [used addIndex:i];
            [used addIndex:i + 1];
        }
    }
    if (named == 1 && !every && !repeats && !exclude && include == (1u << single)) {
        NSInteger today =
            [[NSCalendar currentCalendar] components:NSWeekdayCalendarUnit fromDate:[NSDate date]].weekday;
        if (single != today && single != today % 7 + 1) {
            *outLater = [@"on " stringByAppendingString:names[single - 1]];
        }

        *outDays = nil;
        return;
    }

    if (exclude && !include) {
        include = AXAllDays;
    }

    NSUInteger days = include & ~exclude;
    NSMutableArray* out = [NSMutableArray array];
    for (NSInteger k = 2;; k = k % 7 + 1) {
        if (days & (1u << k)) {
            [out addObject:names[k - 1]];
        }

        if (k == 1) {
            break;
        }
    }
    *outDays = out.count ? out : nil;
}

static BOOL AXStartsTime(NSString* w)
{
    return AXWordToNumber()[w] != nil ||
           (w.length && [[NSCharacterSet decimalDigitCharacterSet] characterIsMember:[w characterAtIndex:0]]);
}

static NSString* AXReadLabel(NSArray* words, NSMutableIndexSet* used)
{
    NSArray* markers = @[ @"called", @"named", @"labeled", @"labelled", @"titled" ];
    for (NSUInteger i = 0; i < words.count; i++) {
        NSUInteger j = i + 1;
        BOOL misheard = [words[i] isEqualToString:@"call"] && j < words.count &&
                        [@[ @"a", @"it" ] containsObject:words[j]] && i > 0 && ![words[i - 1] isEqualToString:@"to"];
        if (misheard) {
            j++;
        } else if (![markers containsObject:words[i]]) {
            continue;
        }

        NSMutableArray* label = [NSMutableArray array];
        for (; j < words.count; j++) {
            NSString* w = words[j];
            BOOL timeNext =
                j + 1 < words.count && [@[ @"at", @"for", @"to" ] containsObject:w] && AXStartsTime(words[j + 1]);
            if (timeNext || AXIsDayWord(AXBare(w)) ||
                [@[ @"every", @"each", @"tomorrow", @"tonight", @"today", @"on", @"except", @"excluding" ]
                    containsObject:w]) {
                break;
            }
            [label addObject:w];
        }
        if (!label.count) {
            return nil;
        }

        [used addIndexesInRange:NSMakeRange(i, j - i)];
        NSString* text = [label componentsJoinedByString:@" "];
        return [[[text substringToIndex:1] uppercaseString] stringByAppendingString:[text substringFromIndex:1]];
    }
    return nil;
}

static NSString* AXReadOwnedLabel(NSArray* words, NSIndexSet* used, NSUInteger end)
{
    NSUInteger at = [words indexOfObject:@"alarm"];
    if (at == NSNotFound || at >= end) {
        return nil;
    }

    NSUInteger from = NSNotFound;
    for (NSUInteger i = at; i-- > 0;) {
        if ([@[ @"my", @"the", @"your" ] containsObject:words[i]]) {
            from = i + 1;
            break;
        }

        if ([used containsIndex:i] || AXStartsTime(words[i]) ||
            [@[ @"next", @"first", @"last", @"only", @"current", @"all", @"am", @"pm", @"a.m.", @"p.m." ]
                containsObject:words[i]]) {
            return nil;
        }
    }
    if (from == NSNotFound || from >= at) {
        return nil;
    }

    NSString* text = [[words subarrayWithRange:NSMakeRange(from, at - from)] componentsJoinedByString:@" "];
    return [[[text substringToIndex:1] uppercaseString] stringByAppendingString:[text substringFromIndex:1]];
}

static BOOL AXOnlyTimeWords(NSArray* words, NSIndexSet* used)
{
    NSArray* timeWords = @[
        @"am",     @"pm",      @"a.m.",     @"p.m.",  @"a",        @"m",       @"p",         @"o'clock",
        @"oclock", @"oh",      @"o",        @"noon",  @"midnight", @"morning", @"afternoon", @"evening",
        @"night",  @"tonight", @"tomorrow", @"today", @"at",       @"for",     @"in",        @"the",
        @"half",   @"quarter", @"past",     @"to",    @"till",     @"hundred", @"and",       @"please",
        @"make",   @"it",      @"set",      @"um",    @"uh"
    ];
    for (NSUInteger i = 0; i < words.count; i++) {
        NSString* w = words[i];
        if ([used containsIndex:i] || !w.length || AXStartsTime(w) || [timeWords containsObject:w]) {
            continue;
        }

        return NO;
    }
    return YES;
}

static NSString* AXWithout(NSArray* words, NSIndexSet* used)
{
    NSMutableArray* kept = [NSMutableArray array];
    for (NSUInteger i = 0; i < words.count; i++) {
        if (![used containsIndex:i]) {
            [kept addObject:words[i]];
        }
    }
    return [kept componentsJoinedByString:@" "];
}

@implementation AXAlarmEnglish

+ (AXAlarmEnglish*)shared
{
    static AXAlarmEnglish* parser = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        parser = [[AXAlarmEnglish alloc] init];
    });
    return parser;
}

- (id)requestForText:(NSString*)text
{
    NSString* lower = [(text ?: @"") lowercaseString];
    NSArray* words = [lower componentsSeparatedByString:@" "];
    AXAlarmRequest* out = [[[AXAlarmRequest alloc] init] autorelease];
    if (AXTextHasAnyPhrase(lower, @[ @"remind", @"reminder", @"reminders", @"note", @"notes" ])) {
        return out;
    }

    NSMutableIndexSet* used = [NSMutableIndexSet indexSet];
    NSRange delayWords = NSMakeRange(NSNotFound, 0);
    out.delay = AXReadDelay(words, &delayWords);
    if (out.delay > 0) {
        [used addIndexesInRange:delayWords];
    }

    out.label = AXReadLabel(words, used);
    NSArray* days = nil;
    NSString* later = nil;
    AXReadDays(words, used, &days, &later);
    out.days = days;
    out.laterDay = later;

    BOOL alarm = AXTextHasAnyPhrase(lower, @[ @"alarm", @"alarms" ]);
    BOOL change =
        AXTextHasAnyPhrase(lower, @[ @"change", @"move", @"push", @"reschedule", @"update", @"switch", @"reset" ]);
    if (alarm && change) {
        NSUInteger to = NSNotFound;
        for (NSUInteger i = words.count; i-- > 0;) {
            if ([words[i] isEqualToString:@"to"] && ![used containsIndex:i]) {
                to = i;
                break;
            }
        }
        if (to == NSNotFound) {
            return out;
        }

        NSMutableIndexSet *before = [[used mutableCopy] autorelease], *after = [[used mutableCopy] autorelease];
        [before addIndexesInRange:NSMakeRange(to, words.count - to)];
        [after addIndexesInRange:NSMakeRange(0, to + 1)];
        NSInteger hour = 0, minute = 0;
        BOOL exact = NO;
        if (!AXEnglishTime(AXWithout(words, after), &hour, &minute, &exact)) {
            return out;
        }

        out.action = AXAlarmRequestActionChange;
        out.hasTime = YES;
        out.hour = hour;
        out.minute = minute;
        out.timeExact = exact;
        if (AXEnglishTime(AXWithout(words, before), &hour, &minute, &exact)) {
            out.hasFromTime = YES;
            out.fromHour = hour;
            out.fromMinute = minute;
            out.fromExact = exact;
        } else if (!out.label) {
            out.label = AXReadOwnedLabel(words, used, to);
        }

        return out;
    }

    NSInteger hour = 0, minute = 0;
    BOOL exact = NO;
    out.hasTime = out.delay > 0 || AXEnglishTime(AXWithout(words, used), &hour, &minute, &exact);
    out.hour = hour;
    out.minute = minute;
    out.timeExact = exact || out.delay > 0;
    out.onlyTime = out.hasTime && AXOnlyTimeWords(words, used);

    BOOL off = AXTextHasAnyPhrase(lower, @[ @"turn off", @"disable" ]);
    BOOL on = AXTextHasAnyPhrase(lower, @[ @"turn on", @"enable" ]);
    BOOL remove = AXTextHasAnyPhrase(lower, @[ @"delete", @"remove", @"cancel" ]);
    out.otherAction = AXTextHasAnyPhrase(lower, @[ @"turn", @"delete", @"cancel", @"remove" ]);

    if (alarm && (off || on || remove)) {
        out.action = remove ? AXAlarmRequestActionDelete
                     : off  ? AXAlarmRequestActionDisable
                            : AXAlarmRequestActionEnable;
        out.allAlarms = AXTextHasWord(lower, @"all") || (!out.hasTime && AXTextHasWord(lower, @"alarms"));
        if (!out.label && !out.hasTime && !out.allAlarms) {
            out.label = AXReadOwnedLabel(words, used, words.count);
        }

        return out;
    }

    NSString* first = words.count ? words[0] : @"";
    BOOL question = [@[
        @"what", @"what's", @"whats", @"when", @"when's", @"which", @"is", @"are", @"do", @"does", @"did", @"have",
        @"how"
    ] containsObject:first];
    BOOL asks = question || AXTextHasAnyPhrase(lower, @[ @"show", @"list", @"check" ]);
    BOOL setVerb = AXTextHasAnyPhrase(lower, @[ @"set", @"create", @"make", @"new", @"add", @"start" ]);
    BOOL wakeMe = AXTextHasPhrase(lower, @"wake me");
    if (alarm && asks && !(setVerb && !question)) {
        out.action = AXAlarmRequestActionShow;
        return out;
    }

    if (!out.otherAction && ((alarm && setVerb) || wakeMe)) {
        out.action = AXAlarmRequestActionSet;
        return out;
    }

    if (alarm && !out.otherAction && !AXTextHasAnyPhrase(lower, @[ @"change", @"move", @"snooze" ])) {
        out.action = AXAlarmRequestActionShow;
    }

    return out;
}

@end
