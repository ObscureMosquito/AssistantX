#import "AXAlarmSetIntent.h"
#import "AXAlarmSynth.h"
#import "AXAlarmEnglish.h"
#import "AssistantXPluginSDK.h"
#import <pthread.h>

#define AX_LOG(...) AXPluginLogf("Alarm", __VA_ARGS__)
#define AX_ALARM_TIMEOUT 10.0

static BOOL gWaitingForTime = NO;
static pthread_mutex_t gWaitLock = PTHREAD_MUTEX_INITIALIZER;

static BOOL AXTakeWaitingForTime(void)
{
    pthread_mutex_lock(&gWaitLock);
    BOOL was = gWaitingForTime;
    gWaitingForTime = NO;
    pthread_mutex_unlock(&gWaitLock);
    return was;
}

static BOOL AXIsWaitingForTime(void)
{
    pthread_mutex_lock(&gWaitLock);
    BOOL was = gWaitingForTime;
    pthread_mutex_unlock(&gWaitLock);
    return was;
}

static void AXSetWaitingForTime(BOOL v)
{
    pthread_mutex_lock(&gWaitLock);
    gWaitingForTime = v;
    pthread_mutex_unlock(&gWaitLock);
}

static id AXOfferReminder(NSString* when, AXAlarmRequest* request, NSString* refId)
{
    NSString* at =
        request.delay > 0 ? @"" : [@" at " stringByAppendingString:AXFormatAlarmTime(request.hour, request.minute)];
    NSString* remind = [NSString stringWithFormat:@"%@ %@%@", AXLocalizedString(@"set.later.request"), when, at];
    NSArray* yes = AXSendRequestCommands([remind stringByReplacingOccurrencesOfString:@"  " withString:@" "]);
    id kept = AXSynthAddViewsWithUtterance(AXLocalizedString(@"set.later.kept"), refId);
    id done = AXSynthRequestCompleted(refId);
    NSArray* no = kept && done ? @[ kept, done ] : nil;
    id prompt = yes ? AXSynthConfirmationResponse(AXLocalizedString(@"set.later"), AXLocalizedString(@"set.later.yes"),
                                                  AXLocalizedString(@"set.later.no"), yes, no, refId)
                    : nil;
    return prompt ?: AXSynthAddViewsWithUtterance(AXLocalizedString(@"set.later.only"), refId);
}

static void AXSetDone(NSString* ident, NSInteger hour, NSInteger minute, NSString* label, NSArray* days,
                      NSString* refId)
{
    AXAlarmSay([NSString stringWithFormat:AXLocalizedString(@"set.done.time"), AXFormatAlarmTime(hour, minute)],
               AXAlarmSnippetFor(ident, hour, minute, label, days, YES), refId);
}

static NSString* AXIdentString(id value)
{
    if ([value isKindOfClass:[NSURL class]]) {
        return [value absoluteString];
    }

    return [value isKindOfClass:[NSString class]] ? value : nil;
}

static void AXCreate(NSInteger hour, NSInteger minute, NSString* label, NSArray* days, NSString* refId)
{
    id create = AXSynthAlarmCreate(hour, minute, label, days, refId);
    if (!create) {
        AXAlarmSay(AXLocalizedString(@"set.unavailable"), nil, refId);
        return;
    }

    AX_LOG(@"creating alarm %02ld:%02ld", (long)hour, (long)minute);
    AXSendCommand(create, AX_ALARM_TIMEOUT, ^(id reply) {
        if (AXReplyFailed(reply)) {
            AXAlarmSay(AXLocalizedString(@"set.failed"), nil, refId);
            return;
        }

        AXSetDone(AXIdentString(AXAceValue(reply, @"alarmId")), hour, minute, label, days, refId);
    });
}

static BOOL AXLabelFits(NSString* existing, NSString* asked)
{
    return !asked.length || (existing && [existing caseInsensitiveCompare:asked] == NSOrderedSame);
}

static BOOL AXSameDays(NSArray* a, NSArray* b)
{
    return [[NSSet setWithArray:a ?: @[]] isEqualToSet:[NSSet setWithArray:b ?: @[]]];
}

static void AXSetAlarm(NSInteger hour, NSInteger minute, NSString* label, NSArray* days, NSString* refId)
{
    id search = AXSynthAlarmSearchAtTime(hour, minute, refId);
    if (!search) {
        AXCreate(hour, minute, label, days, refId);
        return;
    }

    AXSendCommand(search, AX_ALARM_TIMEOUT, ^(id reply) {
        for (id entry in AXAlarmResultsFromReply(reply)) {
            NSString* ident = nil;
            NSInteger h = 0, m = 0;
            BOOL on = YES;
            if (!AXAlarmEntryFields(entry, &ident, &h, &m, &on) || !ident.length || h != hour || m != minute ||
                !AXLabelFits(AXAlarmEntryLabel(entry), label) || !AXSameDays(AXAlarmEntryDays(entry), days)) {
                continue;
            }
            NSString* existingLabel = AXAlarmEntryLabel(entry);
            if (on) {
                AXSetDone(ident, hour, minute, existingLabel, days, refId);
                return;
            }

            id enable = AXSynthAlarmSetEnabled(ident, YES, refId);
            if (!enable) {
                break;
            }

            AX_LOG(@"turning on the existing %02ld:%02ld alarm", (long)hour, (long)minute);
            AXSendCommand(enable, AX_ALARM_TIMEOUT, ^(id enabled) {
                if (AXReplyFailed(enabled)) {
                    AXAlarmSay(AXLocalizedString(@"set.failed"), nil, refId);
                } else {
                    AXSetDone(ident, hour, minute, existingLabel, days, refId);
                }
            });
            return;
        }
        AXCreate(hour, minute, label, days, refId);
    });
}

@implementation AXAlarmSetIntent

- (NSInteger)priority
{
    return 16;
}

- (BOOL)listenAfterResponse
{
    return AXIsWaitingForTime();
}

- (void)contextCleared
{
    AXSetWaitingForTime(NO);
}

- (NSDictionary*)parsers
{
    return @{@"en" : [AXAlarmEnglish shared]};
}

- (id)responseForRequest:(id)request refId:(NSString*)refId
{
    AXAlarmRequest* alarmRequest = (AXAlarmRequest*)request;
    BOOL wasWaiting = AXTakeWaitingForTime();

    if (alarmRequest.otherAction) {
        return nil;
    }

    if (alarmRequest.action != AXAlarmRequestActionSet && !(wasWaiting && alarmRequest.onlyTime)) {
        return nil;
    }

    NSInteger hour = alarmRequest.hour, minute = alarmRequest.minute;
    if (!alarmRequest.hasTime) {
        AXSetWaitingForTime(YES);
        return AXSynthAddViewsWithUtterance(AXLocalizedString(@"set.ask"), refId);
    }

    if (alarmRequest.delay > 0) {
        if (alarmRequest.delay > 24 * 3600) {
            return AXOfferReminder(@"", alarmRequest, refId);
        }

        NSDateComponents* at =
            [[NSCalendar currentCalendar] components:NSHourCalendarUnit | NSMinuteCalendarUnit
                                            fromDate:[NSDate dateWithTimeIntervalSinceNow:alarmRequest.delay]];
        hour = at.hour;
        minute = at.minute;
    }

    if (alarmRequest.laterDay.length) {
        return AXOfferReminder(alarmRequest.laterDay, alarmRequest, refId);
    }

    AXSetAlarm(hour, minute, alarmRequest.label, alarmRequest.days, refId);
    return AXDeferredResponseSentinel();
}

@end
