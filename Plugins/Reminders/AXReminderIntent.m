#import "AXReminderIntent.h"
#import "AXReminderEnglish.h"
#import "AXReminderSynth.h"
#import <pthread.h>

#define AX_LOG(...) AXPluginLogf("Reminders", __VA_ARGS__)

#define AX_REMINDER_TIMEOUT 10.0

static pthread_mutex_t gLock = PTHREAD_MUTEX_INITIALIZER;
static AXReminderRequest* gAwaitingSubject;
static NSURL* gLastSaved;

static void AXSetAwaiting(AXReminderRequest* request)
{
    pthread_mutex_lock(&gLock);
    [gAwaitingSubject release];
    gAwaitingSubject = [request retain];
    pthread_mutex_unlock(&gLock);
}

static AXReminderRequest* AXTakeAwaiting(void)
{
    pthread_mutex_lock(&gLock);
    AXReminderRequest* request = [gAwaitingSubject autorelease];
    gAwaitingSubject = nil;
    pthread_mutex_unlock(&gLock);
    return request;
}

static BOOL AXIsAwaiting(void)
{
    pthread_mutex_lock(&gLock);
    BOOL awaiting = gAwaitingSubject != nil;
    pthread_mutex_unlock(&gLock);
    return awaiting;
}

static void AXSetLastSaved(NSURL* identifier)
{
    pthread_mutex_lock(&gLock);
    [gLastSaved release];
    gLastSaved = [identifier retain];
    pthread_mutex_unlock(&gLock);
}

static NSURL* AXLastSaved(void)
{
    pthread_mutex_lock(&gLock);
    NSURL* identifier = [[gLastSaved retain] autorelease];
    pthread_mutex_unlock(&gLock);
    return identifier;
}

static void AXFinish(NSString* spoken, NSArray* views, NSString* phase, NSString* refId)
{
    id addViews = AXReminderAddViews(spoken, views, phase, refId);
    if (addViews) {
        AXInjectAceObject(addViews);
    }

    id done = AXSynthRequestCompleted(refId);
    if (done) {
        AXInjectAceObject(done);
    }
}

static NSCalendar* AXCalendar(void)
{
    NSCalendar* calendar = [[[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar] autorelease];
    calendar.timeZone = [NSTimeZone localTimeZone];
    return calendar;
}

static void AXAskRemove(NSURL* identifier, NSString* refId)
{
    NSMutableArray* confirm = [NSMutableArray array];
    id remove = AXDomainDeleteCommand(AXDomainReference(AX_REMINDER_CLASS, identifier), refId);
    if (remove) {
        [confirm addObject:remove];
    }

    id removed = AXReminderAddViews(AXLocalizedString(@"remove.done"), nil, @"Summary", refId);
    if (removed) {
        [confirm addObject:removed];
    }

    id confirmDone = AXSynthRequestCompleted(refId);
    if (confirmDone) {
        [confirm addObject:confirmDone];
    }

    NSMutableArray* deny = [NSMutableArray array];
    id kept = AXReminderAddViews(AXLocalizedString(@"remove.kept"), nil, nil, refId);
    if (kept) {
        [deny addObject:kept];
    }

    id denyDone = AXSynthRequestCompleted(refId);
    if (denyDone) {
        [deny addObject:denyDone];
    }

    id snippet = AXReminderSnippet(@[ identifier ]);
    id prompt = remove && snippet
                    ? AXSynthSnippetConfirmation(AXLocalizedString(@"remove.ask"), snippet,
                                                 AXLocalizedString(@"remove.button.confirm"),
                                                 AXLocalizedString(@"remove.button.deny"), confirm, deny, YES, refId)
                    : nil;
    if (prompt) {
        AXInjectAceObject(prompt);
    } else {
        AXFinish(AXLocalizedString(@"remove.failed"), nil, nil, refId);
    }
}

static void AXRemoveIfThere(NSURL* identifier, NSString* refId)
{
    AXDomainExists(AX_REMINDER_CLASS, identifier, refId, ^(BOOL exists) {
        if (exists) {
            AXAskRemove(identifier, refId);
        } else {
            AXFinish(AXLocalizedString(@"remove.gone"), nil, nil, refId);
        }
    });
}

static void AXSaved(NSURL* saved, NSString* refId)
{
    if (!saved) {
        AXFinish(AXLocalizedString(@"create.failed"), nil, nil, refId);
        return;
    }

    AXSetLastSaved(saved);
    NSMutableArray* views = [NSMutableArray array];
    id snippet = AXReminderSnippet(@[ saved ]);
    if (snippet) {
        [views addObject:snippet];
    }

    id button = snippet ? AXBuildTokenButton(AXLocalizedString(@"create.button.remove"),
                                             [AXReminderRequest removeTokenFor:saved])
                        : nil;
    if (button) {
        [views addObject:button];
    }

    AXFinish(AXLocalizedString(@"create.done"), views, @"Confirmed", refId);
}

static void AXShown(id reply, NSString* refId, NSInteger dayOffset)
{
    if (AXReplyFailed(reply)) {
        AXFinish(AXLocalizedString(@"show.failed"), nil, nil, refId);
        return;
    }

    NSArray* results = AXReminderSearchResults(reply);
    NSString* range = dayOffset == 0 ? @"today" : dayOffset == 1 ? @"tomorrow" : @"all";
    if (results.count == 0) {
        AXFinish(AXLocalizedString([@"show.none." stringByAppendingString:range]), nil, nil, refId);
        return;
    }

    NSString* spoken = [NSString
        stringWithFormat:AXLocalizedPluralString([@"show.some." stringByAppendingString:range], results.count),
                         (long)results.count];
    id snippet = AXReminderSnippet([results valueForKey:@"identifier"]);
    AXFinish(spoken, snippet ? @[ snippet ] : nil, nil, refId);
}

static void AXFound(id reply, NSString* refId, NSString* subject)
{
    if (AXReplyFailed(reply)) {
        AXFinish(AXLocalizedString(@"remove.failed"), nil, nil, refId);
        return;
    }

    NSArray* results = AXReminderSearchResults(reply);
    if (results.count == 1) {
        AXAskRemove(results[0][@"identifier"], refId);
        return;
    }

    if (results.count == 0) {
        AXFinish([NSString stringWithFormat:AXLocalizedString(@"remove.none"), subject], nil, nil, refId);
        return;
    }

    NSString* spoken = [NSString
        stringWithFormat:AXLocalizedPluralString(@"remove.several", results.count), subject, (long)results.count];
    id snippet = AXReminderSnippet([results valueForKey:@"identifier"]);
    AXFinish(spoken, snippet ? @[ snippet ] : nil, nil, refId);
}

@implementation AXReminderIntent

- (NSInteger)priority
{
    return 16;
}

- (BOOL)listenAfterResponse
{
    return AXIsAwaiting();
}

- (void)contextCleared
{
    AXSetAwaiting(nil);
}

- (NSDictionary*)parsers
{
    return @{@"en" : [AXReminderEnglish shared]};
}

- (id)requestForToken:(NSString*)text
{
    return [AXReminderRequest requestForToken:text];
}

- (NSString*)shownSubjectFor:(AXReminderRequest*)request
{
    NSString* shown = AXRequestShownText();
    NSString* code = AXPluginLanguageChoice([[self parsers] allKeys]);
    id<AXParser> parser = code ? [self parsers][code] : nil;
    AXReminderRequest* again = shown && parser ? [parser requestForText:shown] : nil;
    if ([again isKindOfClass:[AXReminderRequest class]] && again.action == request.action && again.subject.length) {
        return again.subject;
    }

    return request.subject;
}

- (id)responseForRequest:(id)request refId:(NSString*)refId
{
    AXReminderRequest* r = (AXReminderRequest*)request;
    AXReminderRequest* awaiting = AXTakeAwaiting();
    if (awaiting && r.action == AXReminderActionNone && r.subject.length) {
        awaiting.subject = [self shownSubjectFor:r];
        if ([r hasWhen]) {
            [awaiting takeWhenFrom:r];
        }

        r = awaiting;
        r.action = AXReminderActionCreate;
    }

    switch (r.action) {
    case AXReminderActionCreate: {
        if (r.subject.length == 0) {
            AXSetAwaiting(r);
            return AXSynthAddViewsWithUtterance(AXLocalizedString(@"create.ask"), refId);
        }

        NSString* subject = r == awaiting ? r.subject : [self shownSubjectFor:r];
        NSDate* due = [r dueDateFrom:[NSDate date] calendar:AXCalendar()];
        id reminder = AXReminderObject(subject, due, r.repeatUnit);
        if (!reminder) {
            return AXSynthAddViewsWithUtterance(AXLocalizedString(@"create.failed"), refId);
        }

        AX_LOG(@"creating \"%@\" due %@", subject, due);
        AXDomainSave(reminder, refId, ^(NSURL* saved) {
            AXSaved(saved, refId);
        });
        return AXDeferredResponseSentinel();
    }
    case AXReminderActionShow: {
        NSDate *after = nil, *before = nil;
        if (r.dayOffset >= 0) {
            NSCalendar* calendar = AXCalendar();
            NSDateComponents* day = [calendar components:NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit
                                                fromDate:[NSDate date]];
            day.day += r.dayOffset;
            after = [calendar dateFromComponents:day];
            day.day += 1;
            before = [calendar dateFromComponents:day];
        }

        id search = AXSynthReminderSearch(after, before, nil, refId);
        if (!search) {
            return AXSynthAddViewsWithUtterance(AXLocalizedString(@"show.failed"), refId);
        }

        NSInteger dayOffset = r.dayOffset;
        AXSendCommand(search, AX_REMINDER_TIMEOUT, ^(id reply) {
            AXShown(reply, refId, dayOffset);
        });
        return AXDeferredResponseSentinel();
    }
    case AXReminderActionRemove: {
        NSURL* identifier = r.identifier ?: (r.subject.length ? nil : AXLastSaved());
        if (identifier) {
            AXRemoveIfThere(identifier, refId);
            return AXDeferredResponseSentinel();
        }

        if (r.subject.length == 0) {
            return nil;
        }

        NSString* subject = [self shownSubjectFor:r];
        id search = AXSynthReminderSearch(nil, nil, subject, refId);
        if (!search) {
            return AXSynthAddViewsWithUtterance(AXLocalizedString(@"remove.failed"), refId);
        }

        AXSendCommand(search, AX_REMINDER_TIMEOUT, ^(id reply) {
            AXFound(reply, refId, subject);
        });
        return AXDeferredResponseSentinel();
    }
    default:
        return nil;
    }
}

@end
