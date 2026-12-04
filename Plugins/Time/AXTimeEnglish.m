#import "AXTimeEnglish.h"
#import "AXTimeHolidays.h"
#import "AssistantXPluginSDK.h"

static NSString* AXTimeEnglishWordAt(NSArray* w, NSUInteger i)
{
    return i < w.count ? w[i] : nil;
}

static NSSet* AXTimeEnglishContinentPrefixes(void)
{
    static NSSet* s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [[NSSet alloc] initWithObjects:@"Africa/", @"America/", @"Antarctica/", @"Arctic/", @"Asia/", @"Atlantic/",
                                           @"Australia/", @"Europe/", @"Indian/", @"Pacific/", nil];
    });
    return s;
}

static NSDictionary* AXTimeEnglishPlaces(void)
{
    static NSDictionary* map = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary* m = [[NSMutableDictionary alloc] init];

        NSSet* prefixes = AXTimeEnglishContinentPrefixes();
        for (NSString* zoneName in [NSTimeZone knownTimeZoneNames]) {
            BOOL geo = NO;
            for (NSString* p in prefixes) {
                if ([zoneName hasPrefix:p]) {
                    geo = YES;
                    break;
                }
            }
            if (!geo) {
                continue;
            }

            NSArray* parts = [zoneName componentsSeparatedByString:@"/"];
            if (parts.count < 2) {
                continue;
            }

            NSString* city = [parts lastObject];
            city = [city stringByReplacingOccurrencesOfString:@"_" withString:@" "];
            city = [city lowercaseString];
            if (!m[city]) {
                m[city] = zoneName;
            }
        }

        NSDictionary* aliases = @{
            @"beijing" : @"Asia/Shanghai",
            @"san francisco" : @"America/Los_Angeles",
            @"mumbai" : @"Asia/Kolkata",
            @"rio de janeiro" : @"America/Sao_Paulo",
        };
        [m addEntriesFromDictionary:aliases];

        map = [m copy];
        [m release];
    });
    return map;
}

static NSArray* AXTimeEnglishWords(NSString* text)
{
    NSMutableArray* words = [NSMutableArray array];
    for (NSString* w in [text componentsSeparatedByString:@" "]) {
        if (w.length) {
            [words addObject:w];
        }
    }
    return words;
}

static void AXTimeEnglishPlace(NSString* text, NSString** outPlace, NSTimeZone** outTZ)
{
    *outPlace = nil;
    *outTZ = nil;
    NSMutableArray* words = [[AXTimeEnglishWords(text) mutableCopy] autorelease];
    NSArray* fillers =
        @[ @[ @"right", @"now" ], @[ @"now" ], @[ @"currently" ], @[ @"today" ], @[ @"at", @"the", @"moment" ] ];
    for (BOOL trimmed = YES; trimmed;) {
        trimmed = NO;
        for (NSArray* f in fillers) {
            if (words.count <= f.count) {
                continue;
            }

            NSRange end = NSMakeRange(words.count - f.count, f.count);
            if (![[words subarrayWithRange:end] isEqualToArray:f]) {
                continue;
            }

            [words removeObjectsInRange:end];
            trimmed = YES;
        }
    }
    for (NSUInteger i = words.count; i-- > 0;) {
        if (![@[ @"in", @"and", @"for" ] containsObject:words[i]] || i + 1 >= words.count) {
            continue;
        }

        NSString* tail =
            [[words subarrayWithRange:NSMakeRange(i + 1, words.count - i - 1)] componentsJoinedByString:@" "];
        NSString* tzName = AXTimeEnglishPlaces()[tail];
        NSTimeZone* tz = tzName ? [NSTimeZone timeZoneWithName:tzName] : nil;
        if (!tz) {
            continue;
        }

        *outPlace = tail;
        *outTZ = tz;
        return;
    }
}

static NSString* AXTimeEnglishHoliday(NSString* plain)
{
    static NSArray* names = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        names = [@[
            @[ @"christmas eve", @"christmas-eve" ],
            @[ @"christmas day", @"christmas" ],
            @[ @"christmas", @"christmas" ],
            @[ @"xmas", @"christmas" ],
            @[ @"new years eve", @"new-years-eve" ],
            @[ @"new years day", @"new-years-day" ],
            @[ @"new years", @"new-years-day" ],
            @[ @"valentines day", @"valentines-day" ],
            @[ @"valentines", @"valentines-day" ],
            @[ @"st patricks day", @"st-patricks-day" ],
            @[ @"saint patricks day", @"st-patricks-day" ],
            @[ @"st patricks", @"st-patricks-day" ],
            @[ @"saint patricks", @"st-patricks-day" ],
            @[ @"good friday", @"good-friday" ],
            @[ @"easter sunday", @"easter" ],
            @[ @"easter", @"easter" ],
            @[ @"mothers day", @"mothers-day" ],
            @[ @"fathers day", @"fathers-day" ],
            @[ @"memorial day", @"memorial-day" ],
            @[ @"independence day", @"independence-day" ],
            @[ @"fourth of july", @"independence-day" ],
            @[ @"labor day", @"labor-day" ],
            @[ @"labour day", @"labor-day" ],
            @[ @"columbus day", @"columbus-day" ],
            @[ @"halloween", @"halloween" ],
            @[ @"veterans day", @"veterans-day" ],
            @[ @"thanksgiving day", @"thanksgiving" ],
            @[ @"thanksgiving", @"thanksgiving" ],
            @[ @"martin luther king jr day", @"mlk-day" ],
            @[ @"martin luther king day", @"mlk-day" ],
            @[ @"mlk day", @"mlk-day" ],
            @[ @"presidents day", @"presidents-day" ],
        ] retain];
    });
    for (NSArray* n in names) {
        if (AXTextHasPhrase(plain, n[0])) {
            return n[1];
        }
    }
    return nil;
}

static NSInteger AXTimeEnglishMonth(NSString* w)
{
    static NSDictionary* months = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        months = [@{
            @"january" : @1,
            @"jan" : @1,
            @"february" : @2,
            @"feb" : @2,
            @"march" : @3,
            @"mar" : @3,
            @"april" : @4,
            @"apr" : @4,
            @"may" : @5,
            @"june" : @6,
            @"jun" : @6,
            @"july" : @7,
            @"jul" : @7,
            @"august" : @8,
            @"aug" : @8,
            @"september" : @9,
            @"sep" : @9,
            @"sept" : @9,
            @"october" : @10,
            @"oct" : @10,
            @"november" : @11,
            @"nov" : @11,
            @"december" : @12,
            @"dec" : @12
        } retain];
    });
    return [months[w] integerValue];
}

static NSInteger AXTimeEnglishCardinal(NSString* w)
{
    static NSArray* small = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        small = [@[
            @"zero",     @"one",     @"two",     @"three",     @"four",     @"five",    @"six",
            @"seven",    @"eight",   @"nine",    @"ten",       @"eleven",   @"twelve",  @"thirteen",
            @"fourteen", @"fifteen", @"sixteen", @"seventeen", @"eighteen", @"nineteen"
        ] retain];
    });
    NSUInteger i = [small indexOfObject:w];
    if (i != NSNotFound) {
        return (NSInteger)i;
    }

    NSArray* tens = @[ @"twenty", @"thirty", @"forty", @"fifty", @"sixty", @"seventy", @"eighty", @"ninety" ];
    i = [tens indexOfObject:w];
    return i != NSNotFound ? (NSInteger)(i + 2) * 10 : -1;
}

static NSInteger AXTimeEnglishOrdinal(NSString* w)
{
    static NSArray* ordinals = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        ordinals = [@[
            @"",           @"first",     @"second",    @"third",       @"fourth",     @"fifth",      @"sixth",
            @"seventh",    @"eighth",    @"ninth",     @"tenth",       @"eleventh",   @"twelfth",    @"thirteenth",
            @"fourteenth", @"fifteenth", @"sixteenth", @"seventeenth", @"eighteenth", @"nineteenth", @"twentieth"
        ] retain];
    });
    NSUInteger i = [ordinals indexOfObject:w];
    if (i != NSNotFound && i > 0) {
        return (NSInteger)i;
    }

    return [w isEqualToString:@"thirtieth"] ? 30 : -1;
}

static NSInteger AXTimeEnglishReadDay(NSArray* w, NSUInteger* idx)
{
    NSUInteger i = *idx;
    if (i >= w.count) {
        return 0;
    }

    NSString* word = w[i];
    NSInteger value = 0;
    NSScanner* scan = [NSScanner scannerWithString:word];
    if ([scan scanInteger:&value]) {
        NSString* rest = [word substringFromIndex:scan.scanLocation];
        if (rest.length && ![@[ @"st", @"nd", @"rd", @"th" ] containsObject:rest]) {
            return 0;
        }

        *idx = i + 1;
        return value >= 1 && value <= 31 ? value : 0;
    }

    NSInteger ord = AXTimeEnglishOrdinal(word), card = AXTimeEnglishCardinal(word);
    if ((card == 20 || card == 30) && i + 1 < w.count) {
        NSInteger unitOrd = AXTimeEnglishOrdinal(w[i + 1]), unit = AXTimeEnglishCardinal(w[i + 1]);
        if (unitOrd >= 1 && unitOrd <= 9) {
            value = card + unitOrd;
        } else if (unit >= 1 && unit <= 9) {
            value = card + unit;
        }

        if (value) {
            *idx = i + 2;
            return value <= 31 ? value : 0;
        }
    }

    value = ord > 0 ? ord : card;
    if (value < 1 || value > 31) {
        return 0;
    }

    *idx = i + 1;
    return value;
}

static NSInteger AXTimeEnglishReadYear(NSArray* w, NSUInteger* idx)
{
    NSUInteger i = *idx;
    if (i >= w.count) {
        return 0;
    }

    NSInteger digits = [w[i] integerValue];
    if ([w[i] length] == 4 && digits >= 1900 && digits <= 2199) {
        *idx = i + 1;
        return digits;
    }

    NSInteger century = AXTimeEnglishCardinal(w[i]);
    NSUInteger j = i + 1;
    NSInteger base = 0;
    if (century == 2 && j < w.count && [w[j] isEqualToString:@"thousand"]) {
        base = 2000;
        j++;
        if (j < w.count && [w[j] isEqualToString:@"and"]) {
            j++;
        }
    } else if (century == 19 || century == 20 || century == 21) {
        base = century * 100;
    } else {
        return 0;
    }

    NSInteger rest = j < w.count ? AXTimeEnglishCardinal(w[j]) : -1;
    if (rest < 0) {
        if (base % 1000) {
            return 0;
        }

        *idx = j;
        return base;
    }

    j++;
    if (rest >= 20 && rest % 10 == 0 && j < w.count) {
        NSInteger unit = AXTimeEnglishCardinal(w[j]);
        if (unit >= 1 && unit <= 9) {
            rest += unit;
            j++;
        }
    }

    if (base % 1000 && rest < 10) {
        return 0;
    }

    *idx = j;
    return base + rest;
}

static BOOL AXTimeEnglishDate(NSArray* w, AXTimeRequest* req)
{
    for (NSUInteger i = 0; i < w.count; i++) {
        NSInteger month = AXTimeEnglishMonth(w[i]), day = 0;
        NSUInteger after = i + 1;
        if (month) {
            if ([AXTimeEnglishWordAt(w, after) isEqualToString:@"the"]) {
                after++;
            }

            day = AXTimeEnglishReadDay(w, &after);
            if (!day) {
                continue;
            }
        } else {
            NSUInteger j = i;
            day = AXTimeEnglishReadDay(w, &j);
            if (!day) {
                continue;
            }

            if ([AXTimeEnglishWordAt(w, j) isEqualToString:@"of"]) {
                j++;
            }

            month = j < w.count ? AXTimeEnglishMonth(w[j]) : 0;
            if (!month) {
                continue;
            }

            after = j + 1;
        }

        req.month = month;
        req.day = day;
        if ([AXTimeEnglishWordAt(w, after) isEqualToString:@"of"] ||
            [AXTimeEnglishWordAt(w, after) isEqualToString:@"in"]) {
            after++;
        }
        req.year = AXTimeEnglishReadYear(w, &after);
        return YES;
    }
    return NO;
}

static BOOL AXTimeEnglishNamedDay(NSString* text, AXTimeRequest* req)
{
    NSString* plain = [[[text stringByReplacingOccurrencesOfString:@"'" withString:@""]
        stringByReplacingOccurrencesOfString:@"\u2019"
                                  withString:@""] stringByReplacingOccurrencesOfString:@"." withString:@""];
    NSArray* w = AXTimeEnglishWords(plain);
    if (AXTimeEnglishDate(w, req)) {
        return YES;
    }

    NSString* holiday = AXTimeEnglishHoliday(plain);
    if (!holiday) {
        return NO;
    }

    req.holiday = holiday;
    for (NSUInteger i = 0; i < w.count && !req.year; i++) {
        NSUInteger j = i;
        req.year = AXTimeEnglishReadYear(w, &j);
    }
    if (!req.year && AXTextHasPhrase(plain, @"next year")) {
        req.year = [AXTimeGregorian() components:NSYearCalendarUnit fromDate:[NSDate date]].year + 1;
    }

    if (!req.year && AXTextHasPhrase(plain, @"last year")) {
        req.year = [AXTimeGregorian() components:NSYearCalendarUnit fromDate:[NSDate date]].year - 1;
    }

    return YES;
}

static NSInteger AXTimeEnglishWeekday(NSString* text)
{
    static NSArray* names = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        names = [@[ @"sunday", @"monday", @"tuesday", @"wednesday", @"thursday", @"friday", @"saturday" ] retain];
    });
    for (NSUInteger i = 0; i < names.count; i++) {
        NSString* name = names[i];
        if (AXTextHasAnyPhrase(text, @[ name, [name stringByAppendingString:@"'s"] ])) {
            return (NSInteger)i + 1;
        }
    }
    return 0;
}

static void AXTimeEnglishDay(NSString* text, AXTimeRequest* req)
{
    if (AXTextHasAnyPhrase(text, @[ @"yesterday", @"yesterday's" ])) {
        req.dayOffset = -1;
        req.dayIsRelative = YES;
        return;
    }

    if (AXTextHasAnyPhrase(text, @[ @"tomorrow", @"tomorrow's" ])) {
        req.dayOffset = 1;
        req.dayIsRelative = YES;
        return;
    }

    NSInteger weekday = AXTimeEnglishWeekday(text);
    if (weekday == 0) {
        return;
    }

    req.dayOffset = AXTimeDayOffsetForWeekday(weekday, AXTextHasWord(text, @"next"));
}

@implementation AXTimeEnglish

- (id)requestForText:(NSString*)text
{
    text = [text lowercaseString];
    AXTimeRequest* req = [[[AXTimeRequest alloc] init] autorelease];
    NSArray* words = AXTimeEnglishWords(text);
    req.past = AXTextHasAnyPhrase(text, @[ @"was", @"did" ]);

    BOOL named = AXTimeEnglishNamedDay(text, req);

    if (AXTextHasAnyPhrase(text, @[
            @"how many days", @"how long until", @"how long till", @"how long before", @"how long is it until",
            @"how much time until", @"how much time till", @"how much time before", @"how much longer until",
            @"days until", @"days till", @"days left", @"days since", @"days ago"
        ])) {
        if (!named) {
            return nil;
        }

        req.kind = AXTimeQueryUntil;
        req.past = req.past || AXTextHasAnyPhrase(text, @[ @"since", @"ago" ]);
        return req;
    }
    BOOL asksDay = AXTextHasAnyPhrase(text, @[ @"when is", @"when was", @"when's", @"date of" ]);
    if ((asksDay && named) || AXTextHasWord(text, @"date") ||
        AXTextHasAnyPhrase(text, @[ @"what day", @"which day" ])) {
        req.kind = AXTimeQueryDate;
        if (!named) {
            AXTimeEnglishDay(text, req);
        }

        return req;
    }
    if (!named && AXTextHasAnyPhrase(text, @[ @"what year", @"which year", @"what month", @"which month" ])) {
        req.kind = AXTimeQueryDate;
        return req;
    }

    BOOL bare = [words isEqualToArray:@[ @"time" ]] || [words isEqualToArray:@[ @"the", @"time" ]];
    BOOL mentionsTime = AXTextHasAnyPhrase(text, @[ @"time", @"hour" ]);
    BOOL hasQueryVerb = AXTextHasAnyPhrase(text, @[ @"what", @"what's", @"whats", @"tell", @"show", @"give" ]);
    if (!bare && !(mentionsTime && hasQueryVerb)) {
        return nil;
    }

    req.kind = AXTimeQueryTime;
    NSString* place = nil;
    NSTimeZone* tz = nil;
    AXTimeEnglishPlace(text, &place, &tz);
    req.place = place;
    req.timeZone = tz;
    return req;
}

@end
