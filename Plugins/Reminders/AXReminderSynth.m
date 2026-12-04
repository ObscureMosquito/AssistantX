#import "AXReminderSynth.h"
#import "AssistantXPluginSDK.h"

id AXReminderObject(NSString* subject, NSDate* dueDate, NSString* repeatUnit)
{
    if (subject.length == 0) {
        return nil;
    }

    NSMutableDictionary* properties = [NSMutableDictionary dictionaryWithObject:subject forKey:@"subject"];
    if (dueDate) {
        id trigger = AXAceObject(@"SAReminderDateTimeTrigger", @{@"date" : dueDate});
        properties[@"dueDate"] = dueDate;
        properties[@"dueDateTimeZoneId"] = [[NSTimeZone localTimeZone] name];
        if (trigger) {
            properties[@"trigger"] = trigger;
        }
    }
    id recurrence = repeatUnit ? AXAceObject(
                                     @"SAReminderRecurrence",
                                     @{@"frequencyTimeUnit" : repeatUnit,
                                       @"interval" : @1})
                               : nil;
    if (recurrence) {
        properties[@"recurrence"] = recurrence;
    }

    return AXAceObject(AX_REMINDER_CLASS, properties);
}

id AXSynthReminderSearch(NSDate* dueAfter, NSDate* dueBefore, NSString* subject, NSString* refId)
{
    NSMutableDictionary* properties = [NSMutableDictionary dictionaryWithObject:@NO forKey:@"completionStatus"];
    if (dueAfter) {
        properties[@"dueAfter"] = dueAfter;
    }

    if (dueBefore) {
        properties[@"dueBefore"] = dueBefore;
    }

    if (subject.length) {
        properties[@"subject"] = subject;
    }

    if (refId) {
        properties[@"refId"] = refId;
    }

    return AXAceObject(@"SAReminderSearch", properties);
}

NSArray* AXReminderSearchResults(id reply)
{
    id results = AXAceValue(reply, @"results");
    if (![results isKindOfClass:[NSArray class]]) {
        return @[];
    }

    NSMutableArray* out = [NSMutableArray array];
    for (id result in results) {
        NSURL* identifier = AXReplyIdentifier(result);
        if (!identifier) {
            continue;
        }

        id subject = AXAceValue(result, @"subject");
        [out addObject:@{
            @"identifier" : identifier,
            @"subject" : [subject isKindOfClass:[NSString class]] ? subject : @""
        }];
    }
    return out;
}

id AXReminderSnippet(NSArray* identifiers)
{
    NSMutableArray* reminders = [NSMutableArray array];
    for (NSURL* identifier in identifiers) {
        id reminder = AXDomainReference(AX_REMINDER_CLASS, identifier);
        if (reminder) {
            [reminders addObject:reminder];
        }
    }
    return reminders.count ? AXAceObject(@"SAReminderSnippet", @{@"reminders" : reminders}) : nil;
}

id AXReminderAddViews(NSString* spoken, NSArray* views, NSString* dialogPhase, NSString* refId)
{
    if (spoken.length == 0) {
        return nil;
    }

    id utterance = AXBuildUtterance(spoken, spoken, nil);
    if (!utterance) {
        return nil;
    }

    NSArray* all = [@[ utterance ] arrayByAddingObjectsFromArray:views ?: @[]];
    id addViews = AXBuildAddViews(all, refId, NO);
    if (addViews && dialogPhase) {
        @try {
            [addViews setValue:dialogPhase forKey:@"dialogPhase"];
        } @catch (NSException* e) {
        }
    }

    return addViews;
}
