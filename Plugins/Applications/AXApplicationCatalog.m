#import "AXApplicationCatalog.h"
#import <CoreFoundation/CoreFoundation.h>
#import "AssistantXPluginSDK.h"

extern CFArrayRef SBSCopyApplicationDisplayIdentifiers(Boolean activeOnly, Boolean debuggableOnly);
extern CFStringRef SBSCopyLocalizedApplicationNameForDisplayIdentifier(CFStringRef displayIdentifier);

#define AX_LOG(...) AXPluginLogf("Applications", __VA_ARGS__)

NSString* const AXApplicationBundleIdentifierKey = @"bundleIdentifier";
NSString* const AXApplicationDisplayNameKey = @"displayName";

NSString* AXApplicationNameWords(NSString* value)
{
    if (![value isKindOfClass:[NSString class]]) {
        return @"";
    }

    NSString* folded = [value stringByFoldingWithOptions:(NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch)
                                                  locale:[NSLocale currentLocale]];

    NSMutableString* result = [NSMutableString string];
    NSCharacterSet* allowed = [NSCharacterSet alphanumericCharacterSet];
    BOOL pendingSpace = NO;
    for (NSUInteger i = 0; i < folded.length; i++) {
        unichar c = [folded characterAtIndex:i];
        if ([allowed characterIsMember:c]) {
            if (pendingSpace && result.length > 0) {
                [result appendString:@" "];
            }

            [result appendFormat:@"%C", c];
            pendingSpace = NO;
        } else {
            pendingSpace = (result.length > 0);
        }
    }
    return [result lowercaseString];
}

NSArray* AXApplicationCatalog(void)
{
    CFArrayRef identifiersRef = SBSCopyApplicationDisplayIdentifiers(0, 0);
    if (!identifiersRef) {
        AX_LOG(@"SpringBoard returned no application identifiers");
        return @[];
    }

    NSArray* identifiers = [(NSArray*)identifiersRef autorelease];
    NSMutableArray* apps = [NSMutableArray arrayWithCapacity:identifiers.count];
    NSMutableSet* seen = [NSMutableSet set];

    for (id value in identifiers) {
        if (![value isKindOfClass:[NSString class]]) {
            continue;
        }

        NSString* bundleIdentifier = (NSString*)value;
        if (bundleIdentifier.length == 0 || [seen containsObject:bundleIdentifier]) {
            continue;
        }

        CFStringRef nameRef = SBSCopyLocalizedApplicationNameForDisplayIdentifier((CFStringRef)bundleIdentifier);
        NSString* displayName = nameRef ? [(NSString*)nameRef autorelease] : nil;
        if (![displayName isKindOfClass:[NSString class]] || displayName.length == 0) {
            continue;
        }

        [seen addObject:bundleIdentifier];
        [apps addObject:@{
            AXApplicationBundleIdentifierKey : bundleIdentifier,
            AXApplicationDisplayNameKey : displayName,
        }];
    }

    [apps sortUsingComparator:^NSComparisonResult(NSDictionary* left, NSDictionary* right) {
        return [left[AXApplicationDisplayNameKey] localizedCaseInsensitiveCompare:right[AXApplicationDisplayNameKey]];
    }];
    AX_LOG(@"refreshed catalog: %lu applications", (unsigned long)apps.count);
    return apps;
}

NSDictionary* AXApplicationWithBundleIdentifier(NSArray* catalog, NSString* bundleIdentifier)
{
    if (bundleIdentifier.length == 0) {
        return nil;
    }

    for (NSDictionary* app in catalog) {
        NSString* candidate = app[AXApplicationBundleIdentifierKey];
        if ([candidate caseInsensitiveCompare:bundleIdentifier] == NSOrderedSame) {
            return app;
        }
    }
    return nil;
}

NSArray* AXApplicationsMatchingName(NSArray* catalog, NSString* needle, AXApplicationNameForm nameForm)
{
    if (needle.length == 0 || !nameForm) {
        return @[];
    }

    NSMutableArray* names = [NSMutableArray arrayWithCapacity:catalog.count];
    for (NSDictionary* app in catalog) {
        [names addObject:nameForm(app[AXApplicationDisplayNameKey]) ?: @""];
    }

    NSMutableArray* exact = [NSMutableArray array];
    NSString* compactNeedle = [needle stringByReplacingOccurrencesOfString:@" " withString:@""];
    for (NSUInteger i = 0; i < catalog.count; i++) {
        NSDictionary* app = catalog[i];
        NSString* name = names[i];
        if (name.length == 0) {
            continue;
        }

        NSString* compactName = [name stringByReplacingOccurrencesOfString:@" " withString:@""];
        if ([name isEqualToString:needle] || [compactName isEqualToString:compactNeedle]) {
            [exact addObject:app];
        }
    }
    if (exact.count > 0) {
        return exact;
    }

    NSMutableArray* partial = [NSMutableArray array];
    for (NSUInteger i = 0; i < catalog.count; i++) {
        NSDictionary* app = catalog[i];
        NSString* name = names[i];
        if (name.length == 0) {
            continue;
        }

        NSRange wordRange = [name rangeOfString:needle];
        if (wordRange.location == NSNotFound) {
            continue;
        }

        BOOL leftBoundary = (wordRange.location == 0) || [name characterAtIndex:wordRange.location - 1] == ' ';
        NSUInteger end = NSMaxRange(wordRange);
        BOOL rightBoundary = (end == name.length) || [name characterAtIndex:end] == ' ';
        if (leftBoundary && rightBoundary) {
            [partial addObject:app];
        }
    }
    return partial;
}
