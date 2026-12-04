#import "AXAlarmActionIntent.h"
#import "AXAlarmSynth.h"
#import "AXAlarmEnglish.h"
#import "AssistantXPluginSDK.h"

#define AX_LOG(...) AXPluginLogf("Alarm", __VA_ARGS__)
#define AX_ALARM_TIMEOUT 10.0

static BOOL AXSameTime(NSInteger hour, NSInteger minute, NSInteger wantHour, NSInteger wantMinute, BOOL exact)
{
    if (minute != wantMinute) {
        return NO;
    }

    return exact ? hour == wantHour : hour % 12 == wantHour % 12;
}

static NSInteger AXNearestHour(NSInteger hour, NSInteger minute, NSInteger fromHour, NSInteger fromMinute)
{
    NSInteger from = fromHour * 60 + fromMinute, best = hour % 12, bestDistance = NSIntegerMax;
    for (NSInteger h = hour % 12; h < 24; h += 12) {
        NSInteger d = labs(h * 60 + minute - from);
        d = MIN(d, 24 * 60 - d);
        if (d < bestDistance) {
            best = h;
            bestDistance = d;
        }
    }
    return best;
}

static NSArray* AXMatches(NSArray* results, AXAlarmRequest* r, BOOL byTime, NSInteger hour, NSInteger minute,
                          BOOL exact)
{
    NSMutableArray* out = [NSMutableArray array];
    for (id entry in results) {
        NSString* ident = nil;
        NSInteger h = 0, m = 0;
        if (!AXAlarmEntryFields(entry, &ident, &h, &m, NULL) || !ident.length) {
            continue;
        }

        if (byTime && !AXSameTime(h, m, hour, minute, exact)) {
            continue;
        }

        NSString* label = AXAlarmEntryLabel(entry);
        if (r.label && !(label && [label caseInsensitiveCompare:r.label] == NSOrderedSame)) {
            continue;
        }

        [out addObject:entry];
    }
    return out;
}

static NSString* AXIdentOf(id entry)
{
    NSString* ident = nil;
    AXAlarmEntryFields(entry, &ident, NULL, NULL, NULL);
    return ident;
}

static void AXSayNotFound(NSArray* results, AXAlarmRequest* r, BOOL byTime, NSInteger hour, NSInteger minute,
                          NSString* refId)
{
    if (!results.count) {
        AXAlarmSay(AXLocalizedString(@"list.none"), nil, refId);
    } else if (byTime) {
        AXAlarmSay([NSString stringWithFormat:AXLocalizedString(@"find.none.time"), AXFormatAlarmTime(hour, minute)],
                   nil, refId);
    } else if (r.label) {
        AXAlarmSay([NSString stringWithFormat:AXLocalizedString(@"find.none.label"), r.label], nil, refId);
    } else {
        AXAlarmSay(AXLocalizedString(@"find.failed"), nil, refId);
    }
}

static void AXConfirmDelete(NSArray* ids, NSString* question, NSString* refId)
{
    id deleteCmd = AXSynthAlarmDelete(ids, refId);
    if (!deleteCmd) {
        AXAlarmSay(AXLocalizedString(@"delete.unavailable"), nil, refId);
        return;
    }

    NSMutableArray* yes = [NSMutableArray arrayWithObject:deleteCmd];
    id doneView = AXAlarmAddViews(AXLocalizedPluralString(@"delete.done", ids.count), nil, refId);
    if (doneView) {
        [yes addObject:doneView];
    }

    NSMutableArray* no = [NSMutableArray array];
    id kept = AXSynthAddViewsWithUtterance(AXLocalizedPluralString(@"delete.kept", ids.count), refId);
    if (kept) {
        [no addObject:kept];
    }

    id rc1 = AXSynthRequestCompleted(refId), rc2 = AXSynthRequestCompleted(refId);
    if (rc1) {
        [yes addObject:rc1];
    }

    if (rc2) {
        [no addObject:rc2];
    }

    id prompt = AXSynthConfirmationResponse(question, AXLocalizedString(@"delete.button.confirm"),
                                            AXLocalizedString(@"delete.button.deny"), yes, no, refId);
    if (prompt) {
        AXInjectAceObject(prompt);
    } else {
        AXAlarmSay(AXLocalizedString(@"delete.noconfirm"), nil, refId);
    }
}

static void AXSetEnabled(NSArray* entries, BOOL on, BOOL all, NSString* refId)
{
    NSMutableArray* cmds = [NSMutableArray array];
    for (id entry in entries) {
        id c = AXSynthAlarmSetEnabled(AXIdentOf(entry), on, refId);
        if (c) {
            [cmds addObject:c];
        }
    }
    if (!cmds.count) {
        AXAlarmSay(AXLocalizedString(@"change.failed"), nil, refId);
        return;
    }

    NSUInteger count = cmds.count;
    __block NSUInteger waiting = count, failed = 0;
    for (id c in cmds) {
        AXSendCommand(c, AX_ALARM_TIMEOUT, ^(id reply) {
            if (AXReplyFailed(reply)) {
                failed++;
            }

            if (--waiting) {
                return;
            }

            if (failed) {
                AXAlarmSay(AXLocalizedString(all ? @"change.all.failed" : @"change.failed"), nil, refId);
                return;
            }

            id card = AXAlarmListSnippetTurned(entries, on);
            if (all) {
                AXAlarmSay([NSString stringWithFormat:AXLocalizedPluralString(on ? @"change.all.on" : @"change.all.off",
                                                                              count),
                                                      (unsigned long)count],
                           card, refId);
            } else {
                AXAlarmSay(AXLocalizedString(on ? @"change.on" : @"change.off"), card, refId);
            }
        });
    }
}

static void AXChangeTime(id entry, AXAlarmRequest* r, NSString* refId)
{
    NSInteger fromHour = 0, fromMinute = 0;
    AXAlarmEntryFields(entry, NULL, &fromHour, &fromMinute, NULL);
    NSInteger hour = r.timeExact ? r.hour : AXNearestHour(r.hour, r.minute, fromHour, fromMinute);
    NSInteger minute = r.minute;
    NSString *ident = AXIdentOf(entry), *label = AXAlarmEntryLabel(entry);
    id update = AXSynthAlarmSetTime(ident, hour, minute, refId);
    if (!update) {
        AXAlarmSay(AXLocalizedString(@"change.failed"), nil, refId);
        return;
    }

    AX_LOG(@"moving alarm %02ld:%02ld to %02ld:%02ld", (long)fromHour, (long)fromMinute, (long)hour, (long)minute);
    AXSendCommand(update, AX_ALARM_TIMEOUT, ^(id reply) {
        if (AXReplyFailed(reply)) {
            AXAlarmSay(AXLocalizedString(@"change.failed"), nil, refId);
            return;
        }

        AXAlarmSay([NSString stringWithFormat:AXLocalizedString(@"change.time"), AXFormatAlarmTime(hour, minute)],
                   AXAlarmSnippetFor(ident, hour, minute, label, AXAlarmEntryDays(entry), YES), refId);
    });
}

static void AXAct(AXAlarmRequest* r, id reply, NSString* refId)
{
    if (AXReplyFailed(reply)) {
        AXAlarmSay(AXLocalizedString(@"find.failed"), nil, refId);
        return;
    }

    NSArray* results = AXAlarmResultsFromReply(reply);
    AXAlarmRequestAction action = r.action;
    BOOL change = action == AXAlarmRequestActionChange;
    BOOL byTime = change ? r.hasFromTime : (r.hasTime && !r.allAlarms);
    NSInteger hour = change ? r.fromHour : r.hour, minute = change ? r.fromMinute : r.minute;
    BOOL exact = change ? r.fromExact : r.timeExact;
    NSArray* matches =
        r.allAlarms ? AXMatches(results, r, NO, 0, 0, NO) : AXMatches(results, r, byTime, hour, minute, exact);
    if (!matches.count) {
        AXSayNotFound(results, r, byTime, hour, minute, refId);
        return;
    }

    if (r.allAlarms) {
        if (action == AXAlarmRequestActionDelete) {
            NSMutableArray* ids = [NSMutableArray array];
            for (id e in matches) {
                [ids addObject:AXIdentOf(e)];
            }
            AXConfirmDelete(ids,
                            [NSString stringWithFormat:AXLocalizedPluralString(@"delete.all.confirm", ids.count),
                                                       (unsigned long)ids.count],
                            refId);
        } else {
            AXSetEnabled(matches, action == AXAlarmRequestActionEnable, YES, refId);
        }

        return;
    }

    if (matches.count > 1 && (!byTime || change)) {
        AXAlarmSay(AXLocalizedString(@"find.ambiguous"), nil, refId);
        return;
    }

    if (matches.count > 1 && action == AXAlarmRequestActionDelete) {
        NSMutableArray* ids = [NSMutableArray array];
        for (id e in matches) {
            [ids addObject:AXIdentOf(e)];
        }
        NSInteger h = 0, m = 0;
        AXAlarmEntryFields(matches[0], NULL, &h, &m, NULL);
        AXConfirmDelete(ids,
                        [NSString stringWithFormat:AXLocalizedPluralString(@"delete.time.confirm", ids.count),
                                                   (unsigned long)ids.count, AXFormatAlarmTime(h, m)],
                        refId);
        return;
    }

    if (matches.count > 1) {
        AXSetEnabled(matches, action == AXAlarmRequestActionEnable, YES, refId);
        return;
    }

    id entry = matches[0];
    NSInteger h = 0, m = 0;
    AXAlarmEntryFields(entry, NULL, &h, &m, NULL);
    switch (action) {
    case AXAlarmRequestActionDelete:
        AXConfirmDelete(@[ AXIdentOf(entry) ],
                        [NSString stringWithFormat:AXLocalizedString(@"delete.confirm"), AXFormatAlarmTime(h, m)],
                        refId);
        break;
    case AXAlarmRequestActionChange:
        AXChangeTime(entry, r, refId);
        break;
    default:
        AXSetEnabled(@[ entry ], action == AXAlarmRequestActionEnable, NO, refId);
        break;
    }
}

@implementation AXAlarmActionIntent

- (NSInteger)priority
{
    return 22;
}

- (NSDictionary*)parsers
{
    return @{@"en" : [AXAlarmEnglish shared]};
}

- (id)responseForRequest:(id)request refId:(NSString*)refId
{
    AXAlarmRequest* r = (AXAlarmRequest*)request;
    switch (r.action) {
    case AXAlarmRequestActionDelete:
    case AXAlarmRequestActionDisable:
    case AXAlarmRequestActionEnable:
    case AXAlarmRequestActionChange:
        break;
    default:
        return nil;
    }
    id search = AXSynthAlarmSearch(refId);
    if (!search) {
        return AXSynthAddViewsWithUtterance(AXLocalizedString(@"change.unavailable"), refId);
    }

    AXSendCommand(search, AX_ALARM_TIMEOUT, ^(id reply) {
        AXAct(r, reply, refId);
    });
    return AXDeferredResponseSentinel();
}

@end
