#import "AXTimeIntent.h"
#import "AXTimeSynth.h"
#import "AssistantXPluginSDK.h"

@implementation AXTimeIntent

- (NSInteger)priority { return 10; }

static NSSet *AXKnownContinentPrefixes(void) {
    static NSSet *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [[NSSet alloc] initWithObjects:
             @"Africa/", @"America/", @"Antarctica/", @"Arctic/",
             @"Asia/", @"Atlantic/", @"Australia/", @"Europe/",
             @"Indian/", @"Pacific/", nil];
    });
    return s;
}

static NSDictionary *AXPlaceToTimeZoneName(void) {
    static NSDictionary *map = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *m = [[NSMutableDictionary alloc] init];

        NSSet *prefixes = AXKnownContinentPrefixes();
        for (NSString *zoneName in [NSTimeZone knownTimeZoneNames]) {
            BOOL geo = NO;
            for (NSString *p in prefixes) {
                if ([zoneName hasPrefix:p]) { geo = YES; break; }
            }
            if (!geo) continue;

            NSArray *parts = [zoneName componentsSeparatedByString:@"/"];
            if (parts.count < 2) continue;
            NSString *city = [parts lastObject];
            city = [city stringByReplacingOccurrencesOfString:@"_"
                                                   withString:@" "];
            city = [city lowercaseString];
            if (!m[city]) m[city] = zoneName;
        }

        NSDictionary *aliases = @{
            @"beijing":         @"Asia/Shanghai",
            @"san francisco":   @"America/Los_Angeles",
            @"mumbai":          @"Asia/Kolkata",
            @"rio de janeiro":  @"America/Sao_Paulo",
        };
        [m addEntriesFromDictionary:aliases];

        map = [m copy];
        [m release];
    });
    return map;
}

static void AXExtractTimeZone(NSString *lowerText,
                              NSString **outPlace,
                              NSTimeZone **outTZ) {
    *outPlace = nil;
    *outTZ    = nil;
    NSRange inRange = [lowerText rangeOfString:@" in "];
    if (inRange.location == NSNotFound) return;
    NSString *tail = [[lowerText substringFromIndex:NSMaxRange(inRange)]
        stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *tzName = AXPlaceToTimeZoneName()[tail];
    if (!tzName) return;
    NSTimeZone *tz = [NSTimeZone timeZoneWithName:tzName];
    if (!tz) return;
    *outPlace = tail;
    *outTZ    = tz;
}

static NSString *AXCapitalizeWords(NSString *s) {
    NSArray *words = [s componentsSeparatedByString:@" "];
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:words.count];
    for (NSString *w in words) {
        if (w.length == 0) continue;
        NSString *first = [[w substringToIndex:1] uppercaseString];
        NSString *rest  = w.length > 1 ? [w substringFromIndex:1] : @"";
        [out addObject:[first stringByAppendingString:rest]];
    }
    return [out componentsJoinedByString:@" "];
}

static NSDictionary *AXWeekdayNameToIndex(void) {
    static NSDictionary *d = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // NSCalendar weekday: 1 = Sunday, 7 = Saturday.
        d = [@{ @"sunday":@1, @"monday":@2, @"tuesday":@3, @"wednesday":@4,
                @"thursday":@5, @"friday":@6, @"saturday":@7 } retain];
    });
    return d;
}

static NSInteger AXDayOffsetForText(NSString *lower) {
    if ([lower rangeOfString:@"yesterday"].location != NSNotFound) return -1;
    if ([lower rangeOfString:@"tomorrow"].location  != NSNotFound) return 1;

    NSDictionary *days = AXWeekdayNameToIndex();
    NSInteger target = 0;
    for (NSString *name in days) {
        if ([lower rangeOfString:name].location != NSNotFound) {
            target = [days[name] integerValue];
            break;
        }
    }
    if (target == 0) return 0;

    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDateComponents *today = [cal components:NSWeekdayCalendarUnit
                                     fromDate:[NSDate date]];
    NSInteger todayWd = today.weekday;
    NSInteger diff = target - todayWd;
    if (diff < 0) diff += 7;

    BOOL hasNext = [lower rangeOfString:@"next"].location != NSNotFound;
    if (hasNext) diff += 7;
    return diff;
}

- (id)buildDateResponseForText:(NSString *)lower refId:(NSString *)refId {
    NSInteger offset = AXDayOffsetForText(lower);
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDateComponents *deltaComps = [[[NSDateComponents alloc] init] autorelease];
    deltaComps.day = offset;
    NSDate *target = [cal dateByAddingComponents:deltaComps
                                          toDate:[NSDate date]
                                         options:0];

    NSDateFormatter *df = [[[NSDateFormatter alloc] init] autorelease];
    [df setLocale:[[[NSLocale alloc]
                     initWithLocaleIdentifier:@"en_US"] autorelease]];

    NSString *spoken;

    if (offset == 0) {
        [df setDateFormat:@"EEEE, MMMM d"];
        spoken = [NSString stringWithFormat:@"It's %@.",
                  [df stringFromDate:target]];
    } else if (offset == 1
            && [lower rangeOfString:@"tomorrow"].location != NSNotFound) {
        [df setDateFormat:@"MMMM d"];
        spoken = [NSString stringWithFormat:@"Tomorrow is %@.",
                  [df stringFromDate:target]];
    } else if (offset == -1) {
        [df setDateFormat:@"MMMM d"];
        spoken = [NSString stringWithFormat:@"Yesterday was %@.",
                  [df stringFromDate:target]];
    } else {
        [df setDateFormat:@"EEEE, MMMM d"];
        spoken = [NSString stringWithFormat:@"It will be %@.",
                  [df stringFromDate:target]];
    }

    return AXSynthAddViewsWithUtterance(spoken, refId);
}

- (id)responseForText:(NSString *)text refId:(NSString *)refId {
    NSString *lower = [text lowercaseString];
    BOOL isDateQuery =
        [lower rangeOfString:@"date"].location     != NSNotFound ||
        [lower rangeOfString:@"what day"].location != NSNotFound;

    if (isDateQuery) {
        return [self buildDateResponseForText:lower refId:refId];
    }

    BOOL mentionsTime = ([lower rangeOfString:@"time"].location != NSNotFound ||
                         [lower rangeOfString:@"hour"].location != NSNotFound);
    BOOL hasQueryVerb = ([lower rangeOfString:@"what"].location != NSNotFound ||
                         [lower rangeOfString:@"tell"].location != NSNotFound);
    if (!(mentionsTime && hasQueryVerb)) return nil;

    NSString   *place = nil;
    NSTimeZone *tz    = nil;
    AXExtractTimeZone(lower, &place, &tz);

    NSDateFormatter *df = [[[NSDateFormatter alloc] init] autorelease];
    [df setLocale:[[[NSLocale alloc]
                     initWithLocaleIdentifier:@"en_US"] autorelease]];
    [df setDateStyle:NSDateFormatterNoStyle];
    [df setTimeStyle:NSDateFormatterShortStyle];
    if (tz) [df setTimeZone:tz];
    NSString *timeStr = [df stringFromDate:[NSDate date]];

    NSString *spoken;
    if (tz) {
        spoken = [NSString stringWithFormat:@"In %@, it's %@.",
                  AXCapitalizeWords(place), timeStr];
    } else {
        spoken = [NSString stringWithFormat:@"It's %@.", timeStr];
    }
    return AXSynthClockResponseForTimeZone(tz, spoken, refId);
}

@end
