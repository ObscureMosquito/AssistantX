#import "AXAlarmSynth.h"
#import "AssistantXPluginSDK.h"

#define AX_LOG(...) AXPluginLogf("Alarm", __VA_ARGS__)

@interface NSObject (AXAceObjectAccessors)
- (NSString*)encodedClassName;
- (id)propertyForKey:(NSString*)key;
@end

static id AXAlarmMake(const char* className, SEL factory)
{
    id obj = AXAceMakeObject(className, factory);
    if (obj && AXRunningOnOrAfterIOS(7, 0, 0) && [obj respondsToSelector:@selector(setAceId:)]) {
        @try {
            [obj setValue:AXGenerateAceId() forKey:@"aceId"];
        } @catch (NSException* e) {
            AX_LOG(@"setAceId: threw on %s: %@", className, e.reason);
        }
    }

    return obj;
}

// The id setters call -absoluteString and drop plain strings
static id AXAlarmIdURL(NSString* identifier)
{
    if (identifier.length == 0) {
        return nil;
    }

    if ([identifier isKindOfClass:[NSURL class]]) {
        return identifier;
    }

    return [NSURL URLWithString:identifier];
}

NSString* AXFormatAlarmTime(NSInteger hour, NSInteger minute)
{
    NSDate* date = [NSDate dateWithTimeIntervalSinceReferenceDate:(NSTimeInterval)(hour * 3600 + minute * 60)];
    NSDateFormatter* df = [[[NSDateFormatter alloc] init] autorelease];
    [df setLocale:AXPluginLocale()];
    [df setTimeZone:[NSTimeZone timeZoneForSecondsFromGMT:0]];
    [df setDateStyle:NSDateFormatterNoStyle];
    [df setTimeStyle:NSDateFormatterShortStyle];
    return [df stringFromDate:date];
}

static id AXBuildAlarmObject(NSString* identifier, NSInteger hour, NSInteger minute, NSString* label, NSArray* days,
                             BOOL enabled)
{
    id obj = AXAlarmMake("SAAlarmObject", @selector(object));
    if (!obj) {
        return nil;
    }

    @try {
        [obj setValue:@(hour) forKey:@"hour"];
        [obj setValue:@(minute) forKey:@"minute"];
        [obj setValue:@(enabled) forKey:@"enabled"];
    } @catch (NSException* e) {
        AX_LOG(@"SAAlarmObject time KVC failed: %@", e.reason);
        return nil;
    }

    id identURL = AXAlarmIdURL(identifier);
    if (identURL) {
        @try {
            [obj setValue:identURL forKey:@"identifier"];
        } @catch (NSException* e) {
            AX_LOG(@"identifier KVC failed: %@", e.reason);
        }
    }

    if (label.length > 0) {
        @try {
            [obj setValue:label forKey:@"label"];
        } @catch (NSException* e) {
            AX_LOG(@"label KVC failed: %@", e.reason);
        }
    }

    if (days.count) {
        @try {
            [obj setValue:days forKey:@"frequency"];
        } @catch (NSException* e) {
            AX_LOG(@"frequency KVC failed: %@", e.reason);
        }
    }

    return obj;
}

id AXSynthAlarmCreate(NSInteger hour, NSInteger minute, NSString* label, NSArray* days, NSString* refId)
{
    id alarmObj = AXBuildAlarmObject(nil, hour, minute, label, days, YES);
    if (!alarmObj) {
        return nil;
    }

    id createObj = AXAlarmMake("SAAlarmCreate", @selector(create));
    if (!createObj) {
        return nil;
    }

    @try {
        if (refId) {
            [createObj setValue:refId forKey:@"refId"];
        }

        [createObj setValue:alarmObj forKey:@"alarmToCreate"];
    } @catch (NSException* e) {
        AX_LOG(@"SAAlarmCreate KVC failed: %@", e.reason);
        return nil;
    }
    AX_LOG(@"built SAAlarmCreate %02ld:%02ld refId=%@", (long)hour, (long)minute, refId);
    return createObj;
}

id AXSynthAlarmSearch(NSString* refId)
{
    id searchObj = AXAlarmMake("SAAlarmSearch", @selector(search));
    if (!searchObj) {
        return nil;
    }

    @try {
        if (refId) {
            [searchObj setValue:refId forKey:@"refId"];
        }
    } @catch (NSException* e) {
        AX_LOG(@"SAAlarmSearch KVC failed: %@", e.reason);
        return nil;
    }
    AX_LOG(@"built SAAlarmSearch (unfiltered) refId=%@", refId);
    return searchObj;
}

id AXSynthAlarmSearchAtTime(NSInteger hour, NSInteger minute, NSString* refId)
{
    id searchObj = AXAlarmMake("SAAlarmSearch", @selector(search));
    if (!searchObj) {
        return nil;
    }

    @try {
        if (refId) {
            [searchObj setValue:refId forKey:@"refId"];
        }

        [searchObj setValue:@(hour) forKey:@"hour"];
        [searchObj setValue:@(minute) forKey:@"minute"];
    } @catch (NSException* e) {
        AX_LOG(@"SAAlarmSearch(time) KVC failed: %@", e.reason);
        return nil;
    }
    AX_LOG(@"built SAAlarmSearch %02ld:%02ld refId=%@", (long)hour, (long)minute, refId);
    return searchObj;
}

id AXSynthAlarmSetEnabled(NSString* alarmId, BOOL enabled, NSString* refId)
{
    id idURL = AXAlarmIdURL(alarmId);
    if (!idURL) {
        return nil;
    }

    id updateObj = AXAlarmMake("SAAlarmUpdate", @selector(update));
    if (!updateObj) {
        return nil;
    }

    @try {
        if (refId) {
            [updateObj setValue:refId forKey:@"refId"];
        }

        [updateObj setValue:idURL forKey:@"alarmId"];
        [updateObj setValue:@(enabled) forKey:@"enabled"];
    } @catch (NSException* e) {
        AX_LOG(@"SAAlarmUpdate KVC failed: %@", e.reason);
        return nil;
    }
    AX_LOG(@"built SAAlarmUpdate enabled=%d refId=%@", enabled, refId);
    return updateObj;
}

id AXSynthAlarmDelete(NSArray* alarmIds, NSString* refId)
{
    NSMutableArray* urls = [NSMutableArray array];
    for (NSString* ident in alarmIds) {
        id u = AXAlarmIdURL(ident);
        if (u) {
            [urls addObject:u];
        }
    }
    if (urls.count == 0) {
        return nil;
    }

    id deleteObj = AXAlarmMake("SAAlarmDelete", @selector(delete));
    if (!deleteObj) {
        return nil;
    }

    @try {
        if (refId) {
            [deleteObj setValue:refId forKey:@"refId"];
        }

        [deleteObj setValue:urls forKey:@"alarmIds"];
    } @catch (NSException* e) {
        AX_LOG(@"SAAlarmDelete KVC failed: %@", e.reason);
        return nil;
    }
    AX_LOG(@"built SAAlarmDelete count=%lu refId=%@", (unsigned long)urls.count, refId);
    return deleteObj;
}

id AXSynthAlarmSetTime(NSString* alarmId, NSInteger hour, NSInteger minute, NSString* refId)
{
    id idURL = AXAlarmIdURL(alarmId);
    if (!idURL) {
        return nil;
    }

    id updateObj = AXAlarmMake("SAAlarmUpdate", @selector(update));
    if (!updateObj) {
        return nil;
    }

    @try {
        if (refId) {
            [updateObj setValue:refId forKey:@"refId"];
        }

        [updateObj setValue:idURL forKey:@"alarmId"];
        [updateObj setValue:@(hour) forKey:@"hour"];
        [updateObj setValue:@(minute) forKey:@"minute"];
        [updateObj setValue:@YES forKey:@"enabled"];
    } @catch (NSException* e) {
        AX_LOG(@"SAAlarmUpdate(time) KVC failed: %@", e.reason);
        return nil;
    }
    AX_LOG(@"built SAAlarmUpdate %02ld:%02ld refId=%@", (long)hour, (long)minute, refId);
    return updateObj;
}

static NSDictionary* AXAlarmEntryProperties(id entry)
{
    if ([entry isKindOfClass:[NSDictionary class]]) {
        id nested = ((NSDictionary*)entry)[@"properties"];
        if ([nested isKindOfClass:[NSDictionary class]]) {
            return nested;
        }

        return (NSDictionary*)entry;
    }

    return nil;
}

static id AXAlarmEntryValue(id entry, NSDictionary* props, NSString* key)
{
    if (props) {
        return props[key];
    }

    if ([entry respondsToSelector:@selector(propertyForKey:)]) {
        return [entry propertyForKey:key];
    }

    if (entry) {
        @try {
            return [entry valueForKey:key];
        } @catch (NSException* e) {
            return nil;
        }
    }

    return nil;
}

BOOL AXAlarmEntryFields(id entry, NSString** outIdentifier, NSInteger* outHour, NSInteger* outMinute, BOOL* outEnabled)
{
    NSDictionary* props = AXAlarmEntryProperties(entry);
    id h = AXAlarmEntryValue(entry, props, @"hour");
    if (![h isKindOfClass:[NSNumber class]]) {
        return NO;
    }

    id m = AXAlarmEntryValue(entry, props, @"minute");
    id en = AXAlarmEntryValue(entry, props, @"enabled");
    id ident = AXAlarmEntryValue(entry, props, @"identifier");

    if (outHour) {
        *outHour = [h integerValue];
    }

    if (outMinute) {
        *outMinute = [m isKindOfClass:[NSNumber class]] ? [m integerValue] : 0;
    }

    if (outEnabled) {
        *outEnabled = [en isKindOfClass:[NSNumber class]] ? [en boolValue] : YES;
    }

    if (outIdentifier) {
        if ([ident isKindOfClass:[NSString class]]) {
            *outIdentifier = ident;
        } else if ([ident isKindOfClass:[NSURL class]]) {
            *outIdentifier = [(NSURL*)ident absoluteString];
        } else {
            *outIdentifier = nil;
        }
    }

    return YES;
}

NSString* AXAlarmEntryLabel(id entry)
{
    id label = AXAlarmEntryValue(entry, AXAlarmEntryProperties(entry), @"label");
    return [label isKindOfClass:[NSString class]] && [label length] ? label : nil;
}

NSArray* AXAlarmEntryDays(id entry)
{
    id days = AXAlarmEntryValue(entry, AXAlarmEntryProperties(entry), @"frequency");
    if (![days isKindOfClass:[NSArray class]] || ![days count] || [days containsObject:@"Never"]) {
        return nil;
    }

    return days;
}

NSArray* AXAlarmResultsFromReply(id reply)
{
    if (![reply respondsToSelector:@selector(propertyForKey:)]) {
        return nil;
    }

    id results = [reply propertyForKey:@"results"];
    return [results isKindOfClass:[NSArray class]] ? (NSArray*)results : nil;
}

static id AXBuildAlarmSnippetFromObjects(NSArray* alarmObjects)
{
    if (alarmObjects.count == 0) {
        return nil;
    }

    id snippet = AXAlarmMake("SAAlarmSnippet", @selector(snippet));
    if (!snippet) {
        return nil;
    }

    @try {
        [snippet setValue:alarmObjects forKey:@"alarms"];
    } @catch (NSException* e) {
        AX_LOG(@"SAAlarmSnippet KVC failed: %@", e.reason);
        return nil;
    }
    return snippet;
}

static id AXAlarmCard(NSArray* entries, int turned)
{
    NSMutableArray* alarms = [NSMutableArray array];
    for (id entry in entries) {
        NSString* ident = nil;
        NSInteger hour = 0, minute = 0;
        BOOL enabled = YES;
        if (!AXAlarmEntryFields(entry, &ident, &hour, &minute, &enabled)) {
            continue;
        }

        if (turned) {
            enabled = turned == 2;
        }

        NSDictionary* props = AXAlarmEntryProperties(entry);
        id label = AXAlarmEntryValue(entry, props, @"label");
        id obj = AXBuildAlarmObject(ident, hour, minute, [label isKindOfClass:[NSString class]] ? label : nil,
                                    AXAlarmEntryDays(entry), enabled);
        if (obj) {
            [alarms addObject:obj];
        }
    }
    return AXBuildAlarmSnippetFromObjects(alarms);
}

id AXAlarmListSnippet(NSArray* entries)
{
    return AXAlarmCard(entries, 0);
}

id AXAlarmListSnippetTurned(NSArray* entries, BOOL enabled)
{
    return AXAlarmCard(entries, enabled ? 2 : 1);
}

id AXAlarmSnippetFor(NSString* alarmId, NSInteger hour, NSInteger minute, NSString* label, NSArray* days, BOOL enabled)
{
    id obj = AXBuildAlarmObject(alarmId, hour, minute, label, days, enabled);
    return obj ? AXBuildAlarmSnippetFromObjects(@[ obj ]) : nil;
}

NSString* AXAlarmSpokenList(NSArray* entries)
{
    NSMutableArray* times = [NSMutableArray array];
    for (id entry in entries) {
        NSInteger hour = 0, minute = 0;
        BOOL enabled = YES;
        if (!AXAlarmEntryFields(entry, NULL, &hour, &minute, &enabled)) {
            continue;
        }

        NSString* t = AXFormatAlarmTime(hour, minute);
        [times addObject:enabled ? t : [NSString stringWithFormat:AXLocalizedString(@"list.off"), t]];
    }
    if (times.count == 0) {
        return AXLocalizedString(@"list.none");
    }

    return [NSString stringWithFormat:AXLocalizedPluralString(@"list", times.count), AXLocalizedList(times),
                                      (unsigned long)times.count];
}

id AXAlarmAddViews(NSString* spoken, id snippet, NSString* refId)
{
    if (spoken.length == 0) {
        return nil;
    }

    id utterance = AXBuildUtterance(spoken, spoken, nil);
    if (!utterance) {
        AX_LOG(@"buildUtterance returned nil");
        return nil;
    }

    NSMutableArray* views = [NSMutableArray arrayWithObject:utterance];
    if (snippet) {
        [views addObject:snippet];
    }

    return AXBuildAddViews(views, refId, NO);
}

void AXAlarmSay(NSString* spoken, id snippet, NSString* refId)
{
    id views = AXAlarmAddViews(spoken, snippet, refId);
    if (views) {
        AXInjectAceObject(views);
    }

    id done = AXSynthRequestCompleted(refId);
    if (done) {
        AXInjectAceObject(done);
    }
}
