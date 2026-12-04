#import "AXDisambiguation.h"
#import "AXLog.h"
#import "AXInject.h"
#import "AXAceSynth.h"
#import "AXPersonality.h"
#import <pthread.h>

#define AX_LOG(...) AXLogWrite(@"[AX/Disambig] " __VA_ARGS__)

static NSArray* sTitles = nil;
static NSArray* sResolutions = nil;
static pthread_mutex_t sLock = PTHREAD_MUTEX_INITIALIZER;

void AXDisambiguationArm(NSArray* titles, NSArray* resolutionTexts)
{
    pthread_mutex_lock(&sLock);
    [sTitles release];
    sTitles = [titles copy];
    [sResolutions release];
    sResolutions = [resolutionTexts copy];
    pthread_mutex_unlock(&sLock);
    AX_LOG(@"armed %lu options", (unsigned long)titles.count);
}

BOOL AXDisambiguationPending(void)
{
    pthread_mutex_lock(&sLock);
    BOOL p = (sTitles.count > 0);
    pthread_mutex_unlock(&sLock);
    return p;
}

void AXDisambiguationClear(void)
{
    pthread_mutex_lock(&sLock);
    [sTitles release];
    sTitles = nil;
    [sResolutions release];
    sResolutions = nil;
    pthread_mutex_unlock(&sLock);
}

static NSString* AXNormalize(NSString* s)
{
    return [[s lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static BOOL AXIsAbandon(NSString* lower)
{
    return AXUnderstands(@"core.no", lower);
}

static NSInteger AXOrdinalIndex(NSString* lower, NSInteger count)
{
    for (NSInteger i = 0; i < 5 && i < count; i++) {
        NSString* topic = [NSString stringWithFormat:@"core.pick.%ld", (long)i + 1];
        if (AXUnderstands(topic, lower)) {
            return i;
        }
    }
    if (count > 0 && AXUnderstands(@"core.pick.last", lower)) {
        return count - 1;
    }

    return -1;
}

static NSString* AXWithoutName(NSString* text, NSString* name)
{
    if (name.length == 0) {
        return nil;
    }

    NSString* padded = [NSString stringWithFormat:@" %@ ", text];
    NSRange r = [padded rangeOfString:[NSString stringWithFormat:@" %@ ", name]];
    if (r.location == NSNotFound) {
        return nil;
    }

    return AXNormalize([padded stringByReplacingCharactersInRange:r withString:@" "]);
}

static NSInteger AXMatchIndex(NSString* text, NSArray* titles, NSArray* resolutions)
{
    NSString* t = AXNormalize(text);
    if (t.length == 0) {
        return -1;
    }

    for (NSUInteger i = 0; i < resolutions.count; i++) {
        if ([t isEqualToString:AXNormalize(resolutions[i])]) {
            return i;
        }
    }

    for (NSUInteger i = 0; i < titles.count; i++) {
        NSString* title = AXNormalize(titles[i]);
        NSString* lead = title;
        NSRange comma = [title rangeOfString:@","];
        if (comma.location != NSNotFound) {
            lead = [title substringToIndex:comma.location];
        }

        lead = [lead stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];

        if ([t isEqualToString:title] || [t isEqualToString:lead]) {
            return i;
        }

        if (AXWithoutName(lead, t)) {
            return i;
        }

        for (NSString* name in @[ title, lead ]) {
            NSString* rest = AXWithoutName(t, name);
            if (rest && (rest.length == 0 || AXUnderstands(@"core.pick.around", rest))) {
                return i;
            }
        }
    }
    return AXOrdinalIndex(t, titles.count);
}

static BOOL AXResolveWithText(NSString* resolution, NSString* title, NSString* visibleText, NSString* refId,
                              BOOL showUserBubble)
{
    if (resolution.length == 0 || refId.length == 0) {
        return NO;
    }

    AXDisambiguationClear();
    AX_LOG(@"resolved to \"%@\" -> \"%@\" (request %@)", title, resolution, refId);
    AXInjectDeliverPick(resolution, visibleText ?: title, refId, showUserBubble);
    return YES;
}

static BOOL AXResolveAtIndex(NSInteger index, NSString* visibleText, NSString* refId, BOOL showUserBubble)
{
    pthread_mutex_lock(&sLock);
    NSArray* titles = [[sTitles retain] autorelease];
    NSArray* resolutions = [[sResolutions retain] autorelease];
    pthread_mutex_unlock(&sLock);
    if (index < 0 || index >= (NSInteger)resolutions.count) {
        return NO;
    }

    return AXResolveWithText(resolutions[index], titles[index], visibleText, refId, showUserBubble);
}

BOOL AXDisambiguationTryResolve(NSString* text, NSString* display, NSString* refId, BOOL showUserBubble)
{
    pthread_mutex_lock(&sLock);
    NSUInteger n = sTitles.count;
    NSArray* titles = [[sTitles retain] autorelease];
    NSArray* resolutions = [[sResolutions retain] autorelease];
    pthread_mutex_unlock(&sLock);
    if (n == 0) {
        return NO;
    }

    NSString* lower = AXNormalize(text);
    if (AXIsAbandon(lower)) {
        AX_LOG(@"abandoned by \"%@\"", text);
        AXDisambiguationClear();
        return NO;
    }

    NSInteger idx = AXMatchIndex(text, titles, resolutions);
    if (idx >= 0) {
        return AXResolveAtIndex(idx, display ?: text, refId, showUserBubble);
    }

    AX_LOG(@"list dropped (\"%@\" matches no option)", text);
    AXDisambiguationClear();
    return NO;
}
