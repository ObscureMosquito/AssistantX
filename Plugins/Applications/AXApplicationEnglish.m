#import "AXApplicationEnglish.h"
#import "AXApplicationCatalog.h"

NSString* AXApplicationEnglishNameForm(NSString* displayName)
{
    if (![displayName isKindOfClass:[NSString class]]) {
        return @"";
    }

    return AXApplicationNameWords([displayName stringByReplacingOccurrencesOfString:@"&" withString:@" and "]);
}

static NSString* AXApplicationStripAppWords(NSString* query)
{
    NSString* normalized = AXApplicationEnglishNameForm(query);
    NSArray* parts = [normalized componentsSeparatedByString:@" "];
    NSUInteger first = 0;
    NSUInteger last = parts.count;
    if (first < last && ([parts[first] isEqualToString:@"the"] || [parts[first] isEqualToString:@"my"])) {
        first++;
    }

    if (first < last && ([parts[last - 1] isEqualToString:@"app"] || [parts[last - 1]
                                                                         isEqualToString:@"application"])) {
        last--;
    }
    if (first >= last) {
        return @"";
    }

    return [[parts subarrayWithRange:NSMakeRange(first, last - first)] componentsJoinedByString:@" "];
}

@implementation AXApplicationEnglish

- (id)requestForText:(NSString*)text
{
    NSString* trimmed = [[(text ?: @"") lowercaseString]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    for (NSString* prefix in @[ @"please ", @"can you ", @"could you " ]) {
        if ([trimmed hasPrefix:prefix]) {
            trimmed = [trimmed substringFromIndex:prefix.length];
            break;
        }
    }

    struct
    {
        NSString* prefix;
        BOOL definite;
    } verbs[] = {
        {@"open up ", YES}, {@"open ", YES}, {@"launch ", YES}, {@"start ", NO},
        {@"run ", NO},      {@"go to ", NO}, {@"play ", NO},
    };
    for (NSUInteger i = 0; i < sizeof(verbs) / sizeof(verbs[0]); i++) {
        if (![trimmed hasPrefix:verbs[i].prefix]) {
            continue;
        }

        NSString* query = [trimmed substringFromIndex:verbs[i].prefix.length];
        AXApplicationRequest* out = [[[AXApplicationRequest alloc] init] autorelease];
        out.definiteVerb = verbs[i].definite;
        out.spokenName = [query stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        out.name = AXApplicationStripAppWords(query);
        out.nameForm = AXApplicationEnglishNameForm;
        return out;
    }
    return nil;
}

@end
