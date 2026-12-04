#import "AXNoteIntent.h"
#import "AXNoteEnglish.h"
#import "AXNoteSynth.h"
#import <pthread.h>

#define AX_LOG(...) AXPluginLogf("Notes", __VA_ARGS__)
#define AX_NOTE_TIMEOUT 10.0

static pthread_mutex_t gLock = PTHREAD_MUTEX_INITIALIZER;
static BOOL gAsked;

static BOOL AXAsked(void)
{
    pthread_mutex_lock(&gLock);
    BOOL asked = gAsked;
    pthread_mutex_unlock(&gLock);
    return asked;
}

static BOOL AXSetAsked(BOOL asked)
{
    pthread_mutex_lock(&gLock);
    BOOL was = gAsked;
    gAsked = asked;
    pthread_mutex_unlock(&gLock);
    return was;
}

static void AXFinish(NSString* spoken, id snippet, NSString* phase, NSString* refId)
{
    id views = AXNoteAddViews(spoken, snippet, phase, refId);
    if (views) {
        AXInjectAceObject(views);
    }

    id done = AXSynthRequestCompleted(refId);
    if (done) {
        AXInjectAceObject(done);
    }
}

static void AXCreate(NSString* contents, NSString* refId)
{
    id create = AXSynthNoteCreate(contents, refId);
    if (!create) {
        AXFinish(AXLocalizedString(@"create.failed"), nil, nil, refId);
        return;
    }

    AX_LOG(@"saving a note");
    AXSendCommand(create, AX_NOTE_TIMEOUT, ^(id reply) {
        NSURL* saved = AXReplyFailed(reply) ? nil : AXReplyIdentifier(reply);
        if (!saved) {
            AXFinish(AXLocalizedString(@"create.failed"), nil, nil, refId);
            return;
        }

        id note = AXNoteObject(saved, contents);
        AXFinish(AXLocalizedString(@"create.done"), note ? AXNoteSnippet(@[ note ]) : nil, @"Summary", refId);
    });
}

static NSString* AXRangeKey(AXNoteRange range)
{
    switch (range) {
    case AXNoteRangeToday:
        return @"today";
    case AXNoteRangeYesterday:
        return @"yesterday";
    case AXNoteRangeThisWeek:
        return @"this-week";
    case AXNoteRangeLastWeek:
        return @"last-week";
    default:
        return @"all";
    }
}

static void AXShown(id reply, AXNoteRequest* r, NSString* refId)
{
    if (AXReplyFailed(reply)) {
        AXFinish(AXLocalizedString(@"show.failed"), nil, nil, refId);
        return;
    }

    NSArray* notes = AXNoteSearchResults(reply);
    NSString* spoken;
    if (!notes.count) {
        spoken = r.query ? [NSString stringWithFormat:AXLocalizedString(@"show.none.query"), r.query]
                         : AXLocalizedString([@"show.none." stringByAppendingString:AXRangeKey(r.range)]);
    } else if (notes.count == 1) {
        spoken = AXLocalizedString(@"show.one");
    } else if (!r.query && r.range == AXNoteRangeAll) {
        spoken = AXLocalizedString(@"show.all");
    } else {
        spoken = AXLocalizedString(@"show.some");
    }

    AXFinish(spoken, AXNoteSnippet(notes), @"Summary", refId);
}

@implementation AXNoteIntent

- (NSInteger)priority
{
    return 15;
}

- (BOOL)listenAfterResponse
{
    return AXAsked();
}

- (void)contextCleared
{
    AXSetAsked(NO);
}

- (NSDictionary*)parsers
{
    return @{@"en" : [AXNoteEnglish shared]};
}

- (NSString*)shownContentsFor:(AXNoteRequest*)request
{
    NSString* shown = AXRequestShownText();
    NSString* code = AXPluginLanguageChoice([[self parsers] allKeys]);
    id<AXParser> parser = code ? [self parsers][code] : nil;
    AXNoteRequest* again = shown && parser ? [parser requestForText:shown] : nil;
    if ([again isKindOfClass:[AXNoteRequest class]] && again.action == request.action && again.contents.length) {
        return again.contents;
    }

    return request.contents;
}

- (id)responseForRequest:(id)request refId:(NSString*)refId
{
    AXNoteRequest* r = (AXNoteRequest*)request;
    BOOL answer = AXSetAsked(NO) && r.action == AXNoteActionNone && r.contents.length;
    if (answer) {
        AXCreate([self shownContentsFor:r], refId);
        return AXDeferredResponseSentinel();
    }

    switch (r.action) {
    case AXNoteActionCreate:
        if (!r.contents.length) {
            AXSetAsked(YES);
            return AXSynthAddViewsWithUtterance(AXLocalizedString(@"create.ask"), refId);
        }

        AXCreate([self shownContentsFor:r], refId);
        return AXDeferredResponseSentinel();
    case AXNoteActionShow: {
        NSDate *from = nil, *to = nil;
        [r getRangeFrom:&from to:&to now:[NSDate date]];
        id search = AXSynthNoteSearch(r.query, from, to, refId);
        if (!search) {
            return AXSynthAddViewsWithUtterance(AXLocalizedString(@"show.failed"), refId);
        }

        AXSendCommand(search, AX_NOTE_TIMEOUT, ^(id reply) {
            AXShown(reply, r, refId);
        });
        return AXDeferredResponseSentinel();
    }
    default:
        return nil;
    }
}

@end
