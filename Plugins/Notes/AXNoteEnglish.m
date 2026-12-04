#import "AXNoteEnglish.h"

static NSString* AXForm(NSString* token)
{
    NSString* lower = [[token lowercaseString] stringByReplacingOccurrencesOfString:@"’" withString:@"'"];
    return [lower stringByTrimmingCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]];
}

static NSString* AXRest(NSArray* raw, NSUInteger start)
{
    if (start >= raw.count) {
        return nil;
    }

    NSString* text = [[raw subarrayWithRange:NSMakeRange(start, raw.count - start)] componentsJoinedByString:@" "];
    text = [text stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" .,!?;:\"'“”"]];
    if (!text.length) {
        return nil;
    }

    return [[[text substringToIndex:1] uppercaseString] stringByAppendingString:[text substringFromIndex:1]];
}

static BOOL AXAt(NSArray* w, NSUInteger i, NSString* phrase)
{
    NSArray* p = [phrase componentsSeparatedByString:@" "];
    if (i + p.count > w.count) {
        return NO;
    }

    return [[w subarrayWithRange:NSMakeRange(i, p.count)] isEqualToArray:p];
}

static NSUInteger AXCount(NSString* phrase)
{
    return [[phrase componentsSeparatedByString:@" "] count];
}

@implementation AXNoteEnglish

+ (AXNoteEnglish*)shared
{
    static AXNoteEnglish* parser = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        parser = [[AXNoteEnglish alloc] init];
    });
    return parser;
}

- (id)requestForText:(NSString*)text
{
    NSMutableArray *raw = [NSMutableArray array], *w = [NSMutableArray array];
    for (NSString* token in
         [(text ?: @"") componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
        NSString* form = AXForm(token);
        if (!form.length) {
            continue;
        }

        [raw addObject:token];
        [w addObject:form];
    }
    AXNoteRequest* r = [[[AXNoteRequest alloc] init] autorelease];
    r.contents = AXRest(raw, 0);
    NSUInteger i = 0;
    for (NSString* polite in @[ @"please", @"can you", @"could you", @"siri" ]) {
        if (AXAt(w, i, polite)) {
            i += AXCount(polite);
        }
    }

    BOOL notes = [w containsObject:@"note"] || [w containsObject:@"notes"];
    BOOL asks = NO;
    for (NSString* verb in @[
             @"show", @"find", @"search", @"read", @"list", @"look", @"get", @"open up", @"what are my",
             @"what's in my", @"whats in my", @"do i have", @"what notes", @"which notes", @"any notes", @"did i take",
             @"did i write", @"did i make", @"have i got"
         ]) {
        if (AXAt(w, i, verb)) {
            asks = YES;
        }
    }
    if (notes && (asks || [[w subarrayWithRange:NSMakeRange(i, w.count - i)] isEqualToArray:@[ @"my", @"notes" ]])) {
        r.action = AXNoteActionShow;
        r.contents = nil;
        for (NSUInteger k = i; k < w.count; k++) {
            if (![@[ @"about", @"for", @"called", @"titled", @"named", @"mentioning", @"with" ] containsObject:w[k]]) {
                continue;
            }

            NSUInteger q = k + 1;
            while (q < w.count && [@[ @"the", @"my", @"a", @"an" ] containsObject:w[q]]) {
                q++;
            }
            NSUInteger end = q;
            while (end < w.count && ![@[ @"from", @"today", @"yesterday", @"this", @"last" ] containsObject:w[end]]) {
                end++;
            }
            if (end > q) {
                r.query = [[w subarrayWithRange:NSMakeRange(q, end - q)] componentsJoinedByString:@" "];
            }

            break;
        }
        NSUInteger my = [w indexOfObject:@"my"], note = w.count;
        for (NSUInteger k = w.count; k-- > 0;) {
            if ([w[k] isEqualToString:@"note"] || [w[k] isEqualToString:@"notes"]) {
                note = k;
                break;
            }
        }
        if (!r.query && my != NSNotFound && note < w.count && note > my + 1 &&
            ![@[ @"last", @"latest", @"newest", @"recent" ] containsObject:w[my + 1]]) {
            r.query = [[w subarrayWithRange:NSMakeRange(my + 1, note - my - 1)] componentsJoinedByString:@" "];
        }
        NSString* all = [w componentsJoinedByString:@" "];
        if (AXTextHasPhrase(all, @"last week")) {
            r.range = AXNoteRangeLastWeek;
        } else if (AXTextHasPhrase(all, @"this week")) {
            r.range = AXNoteRangeThisWeek;
        } else if (AXTextHasWord(all, @"yesterday")) {
            r.range = AXNoteRangeYesterday;
        } else if (AXTextHasWord(all, @"today")) {
            r.range = AXNoteRangeToday;
        }

        return r;
    }

    NSArray* starts = @[
        @"note to self", @"take a note", @"make a note", @"create a note", @"save a note", @"write a note",
        @"add a note", @"start a note", @"new note", @"jot down", @"write down", @"note down", @"note"
    ];
    for (NSString* start in starts) {
        if (!AXAt(w, i, start)) {
            continue;
        }

        NSUInteger k = i + AXCount(start);
        for (NSString* joiner in
             @[ @"that says", @"saying", @"that", @"to", @"of", @"called", @"titled", @"named", @"which says" ]) {
            if (AXAt(w, k, joiner)) {
                k += AXCount(joiner);
                break;
            }
        }
        r.action = AXNoteActionCreate;
        r.contents = AXRest(raw, k);
        return r;
    }
    return r;
}

@end
