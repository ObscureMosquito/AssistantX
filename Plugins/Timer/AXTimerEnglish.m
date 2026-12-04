#import "AXTimerEnglish.h"
#import "AssistantXPluginSDK.h"
#include <math.h>

static BOOL AXTimerEnglishSaysTimer(NSString* text)
{
    return AXTextHasAnyPhrase(text, @[ @"timer", @"timers" ]);
}

static NSDictionary* AXTimerEnglishNumberWords(void)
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
            @"sixty" : @60,
            @"seventy" : @70,
            @"eighty" : @80,
            @"ninety" : @90,
        } retain];
    });
    return map;
}

static NSDictionary* AXTimerEnglishUnitWords(void)
{
    static NSDictionary* map = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = [@{
            @"hour" : @3600,
            @"hours" : @3600,
            @"minute" : @60,
            @"minutes" : @60,
            @"second" : @1,
            @"seconds" : @1,
        } retain];
    });
    return map;
}

static NSString* AXTimerEnglishWordAt(NSArray* words, NSUInteger i)
{
    return i < words.count ? words[i] : nil;
}

static NSInteger AXTimerEnglishReadSmall(NSArray* words, NSUInteger* idx)
{
    NSDictionary* m = AXTimerEnglishNumberWords();
    NSInteger total = 0;
    NSUInteger i = *idx;
    while (i < words.count) {
        NSNumber* n = m[words[i]];
        if (!n) {
            break;
        }

        NSInteger v = n.integerValue;
        if (v < 10 && total >= 20 && total % 10 == 0) {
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

static BOOL AXTimerEnglishAHundredAt(NSArray* words, NSUInteger i)
{
    return [AXTimerEnglishWordAt(words, i) isEqualToString:@"a"] &&
           [AXTimerEnglishWordAt(words, i + 1) isEqualToString:@"hundred"];
}

static NSInteger AXTimerEnglishReadNumber(NSArray* words, NSUInteger* idx)
{
    NSUInteger i = *idx;
    NSInteger total = 0;
    if (AXTimerEnglishAHundredAt(words, i)) {
        total = 1;
        i++;
    } else {
        total = AXTimerEnglishReadSmall(words, &i);
    }

    if (total > 0 && total < 10 && [AXTimerEnglishWordAt(words, i) isEqualToString:@"hundred"]) {
        total *= 100;
        i++;
        NSUInteger j = [AXTimerEnglishWordAt(words, i) isEqualToString:@"and"] ? i + 1 : i;
        NSInteger rest = AXTimerEnglishReadSmall(words, &j);
        if (rest > 0) {
            total += rest;
            i = j;
        }
    }

    *idx = i;
    return total;
}

static NSInteger AXTimerEnglishUnitAt(NSArray* words, NSUInteger i)
{
    NSString* word = AXTimerEnglishWordAt(words, i);
    return word ? [AXTimerEnglishUnitWords()[word] integerValue] : 0;
}

static BOOL AXTimerEnglishAndAHalfAt(NSArray* words, NSUInteger i)
{
    return [AXTimerEnglishWordAt(words, i) isEqualToString:@"and"] &&
           [AXTimerEnglishWordAt(words, i + 1) isEqualToString:@"a"] &&
           [AXTimerEnglishWordAt(words, i + 2) isEqualToString:@"half"];
}

static BOOL AXTimerEnglishDigits(NSString* word, double* out)
{
    NSUInteger digits = 0, points = 0;
    for (NSUInteger i = 0; i < word.length; i++) {
        unichar c = [word characterAtIndex:i];
        if (c >= '0' && c <= '9') {
            digits++;
        } else if (c == '.' && i > 0 && i + 1 < word.length) {
            points++;
        } else {
            return NO;
        }
    }
    if (digits == 0 || points > 1) {
        return NO;
    }

    *out = [word doubleValue];
    return YES;
}

static BOOL AXTimerEnglishReadCount(NSArray* words, NSUInteger* idx, double* out)
{
    NSUInteger i = *idx;
    NSString* word = words[i];
    double n = 0;
    if (AXTimerEnglishNumberWords()[word] || AXTimerEnglishAHundredAt(words, i)) {
        n = AXTimerEnglishReadNumber(words, &i);
    } else if (AXTimerEnglishDigits(word, &n)) {
        i++;
    } else if (([word isEqualToString:@"a"] || [word isEqualToString:@"an"]) && AXTimerEnglishUnitAt(words, i + 1)) {
        NSString* after = AXTimerEnglishWordAt(words, i + 2);
        if ([words[i + 1] isEqualToString:@"second"] &&
            ([after isEqualToString:@"timer"] || [after isEqualToString:@"timers"])) {
            return NO;
        }
        n = 1;
        i++;
    } else {
        return NO;
    }

    if (AXTimerEnglishAndAHalfAt(words, i) && AXTimerEnglishUnitAt(words, i + 3)) {
        n += 0.5;
        i += 3;
    }

    *idx = i;
    *out = n;
    return YES;
}

static BOOL AXTimerEnglishOnlyDuration(NSString* text)
{
    NSArray* around =
        @[ @"for", @"about", @"around", @"roughly", @"just", @"and", @"a", @"an", @"half", @"make", @"it", @"please" ];
    NSMutableArray* words = [NSMutableArray array];
    for (NSString* w in [text componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
        if (w.length) {
            [words addObject:w];
        }
    }
    BOOL unit = NO;
    for (NSUInteger i = 0; i < words.count;) {
        double n = 0;
        NSUInteger j = i;
        if (AXTimerEnglishUnitAt(words, i)) {
            unit = YES;
            i++;
        } else if (AXTimerEnglishReadCount(words, &j, &n) && j > i) {
            i = j;
        } else if ([around containsObject:words[i]]) {
            i++;
        } else {
            return NO;
        }
    }
    return unit;
}

static NSInteger AXTimerEnglishSeconds(NSString* text)
{
    NSMutableArray* words = [NSMutableArray array];
    for (NSString* w in [text componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
        if (w.length) {
            [words addObject:w];
        }
    }
    double seconds = 0;
    NSUInteger i = 0;
    while (i < words.count) {
        if ([words[i] isEqualToString:@"half"]) {
            NSUInteger j = i + 1;
            NSString* next = AXTimerEnglishWordAt(words, j);
            if ([next isEqualToString:@"a"] || [next isEqualToString:@"an"]) {
                j++;
            }

            NSInteger unit = AXTimerEnglishUnitAt(words, j);
            if (unit) {
                seconds += 0.5 * unit;
                i = j + 1;
            } else {
                i++;
            }

            continue;
        }

        NSUInteger start = i;
        double n = 0;
        if (!AXTimerEnglishReadCount(words, &i, &n)) {
            i++;
            continue;
        }

        NSInteger unit = AXTimerEnglishUnitAt(words, i);
        if (!unit) {
            i = start + 1;
            continue;
        }

        seconds += n * unit;
        i++;
        if (AXTimerEnglishAndAHalfAt(words, i) && !AXTimerEnglishUnitAt(words, i + 3)) {
            seconds += 0.5 * unit;
            i += 3;
        }
    }
    return (NSInteger)lround(seconds);
}

@implementation AXTimerEnglish

- (id)requestForText:(NSString*)text
{
    text = [text lowercaseString];
    if (AXTextHasAnyPhrase(text, @[ @"remind", @"reminder", @"reminders", @"note", @"notes" ])) {
        return nil;
    }

    AXTimerRequest* req = [[[AXTimerRequest alloc] init] autorelease];
    req.action = AXTimerActionNone;
    req.cancelKind = AXTimerCancelKindCancel;
    req.seconds = AXTimerEnglishSeconds(text);
    req.onlyDuration = req.seconds > 0 && AXTimerEnglishOnlyDuration(text);

    BOOL timer = AXTimerEnglishSaysTimer(text);

    BOOL howLeft =
        AXTextHasWord(text, @"how") && AXTextHasWord(text, @"left") && AXTextHasAnyPhrase(text, @[ @"long", @"much" ]);
    howLeft =
        howLeft ||
        (timer && AXTextHasAnyPhrase(text, @[ @"how long", @"how much time", @"when will", @"when does", @"when is" ]));
    BOOL showTimer = timer && AXTextHasAnyPhrase(text, @[ @"show", @"check" ]);
    if (howLeft || showTimer) {
        req.action = AXTimerActionCheck;
        return req;
    }

    NSArray* words = [text componentsSeparatedByString:@" "];
    NSString* first = words.count ? words[0] : nil;
    BOOL countdown = req.seconds > 0 &&
                     (AXTextHasAnyPhrase(text, @[ @"countdown", @"count down" ]) || [first isEqualToString:@"time"]);
    if (!timer && !countdown) {
        return req;
    }

    if (AXTextHasWord(text, @"reset")) {
        req.action = AXTimerActionCancel;
        req.cancelKind = AXTimerCancelKindReset;
    } else if (AXTextHasWord(text, @"cancel")) {
        req.action = AXTimerActionCancel;
        req.cancelKind = AXTimerCancelKindCancel;
    } else if (AXTextHasWord(text, @"stop") || AXTextHasPhrase(text, @"turn off")) {
        req.action = AXTimerActionCancel;
        req.cancelKind = AXTimerCancelKindStop;
    } else if (AXTextHasWord(text, @"pause")) {
        req.action = AXTimerActionPause;
    } else if (AXTextHasAnyPhrase(text, @[ @"resume", @"continue", @"unpause" ])) {
        req.action = AXTimerActionResume;
    } else if (AXTextHasAnyPhrase(text, @[ @"set", @"start" ]) || req.seconds > 0) {
        req.action = AXTimerActionSet;
    }

    return req;
}

@end
