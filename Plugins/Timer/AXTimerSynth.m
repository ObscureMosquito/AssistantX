#import "AXTimerSynth.h"
#import "AssistantXPluginSDK.h"

#define AX_LOG(...) AXPluginLogf("Timer", __VA_ARGS__)

@interface NSObject (AXAceObjectAccessors)
- (NSString*)encodedClassName;
- (id)propertyForKey:(NSString*)key;
- (NSDictionary*)dictionary;
@end

static NSDictionary* AXTimerFindProperties(id node, NSUInteger depth)
{
    if (!node || depth > 8) {
        return nil;
    }

    if ([node isKindOfClass:[NSDictionary class]]) {
        NSDictionary* dict = node;
        if ([dict[@"state"] isKindOfClass:[NSString class]] || [dict[@"timerValue"] isKindOfClass:[NSNumber class]]) {
            return dict;
        }

        for (id value in [dict objectEnumerator]) {
            NSDictionary* found = AXTimerFindProperties(value, depth + 1);
            if (found) {
                return found;
            }
        }
    } else if ([node isKindOfClass:[NSArray class]]) {
        for (id value in (NSArray*)node) {
            NSDictionary* found = AXTimerFindProperties(value, depth + 1);
            if (found) {
                return found;
            }
        }
    } else if ([node respondsToSelector:@selector(dictionary)]) {
        return AXTimerFindProperties([node dictionary], depth + 1);
    }

    return nil;
}

static NSDictionary* AXTimerPropertiesFromReply(id reply)
{
    if (!reply) {
        return nil;
    }

    NSDictionary* properties = nil;
    @try {
        if ([reply respondsToSelector:@selector(propertyForKey:)]) {
            properties = AXTimerFindProperties([reply propertyForKey:@"timer"], 0);
        }

        if (!properties && [reply respondsToSelector:@selector(dictionary)]) {
            properties = AXTimerFindProperties([reply dictionary], 0);
        }
    } @catch (NSException* exception) {
        AX_LOG(@"reading the timer from %@ threw: %@", NSStringFromClass([reply class]), exception.reason);
    }
    if (!properties) {
        NSString* dump =
            [reply respondsToSelector:@selector(dictionary)] ? [[reply dictionary] description] : [reply description];
        if (dump.length > 800) {
            dump = [dump substringToIndex:800];
        }

        AX_LOG(@"no timer in the %@ reply: %@", NSStringFromClass([reply class]), dump);
    }

    return properties;
}

static NSString* AXTimerStateString(AXTimerStateKind state)
{
    switch (state) {
    case AXTimerStateRunning:
        return @"Running";
    case AXTimerStatePaused:
        return @"Paused";
    case AXTimerStateStopped:
        return @"Stopped";
    default:
        return @"Undefined";
    }
}

static AXTimerStateKind AXTimerStateFromString(NSString* s)
{
    if ([s isEqualToString:@"Running"]) {
        return AXTimerStateRunning;
    }

    if ([s isEqualToString:@"Paused"]) {
        return AXTimerStatePaused;
    }

    if ([s isEqualToString:@"Stopped"]) {
        return AXTimerStateStopped;
    }

    return AXTimerStateUnknown;
}

static id AXBuildTimerObject(NSInteger seconds, NSString* state)
{
    id timerObj = AXAceMakeObject("SATimerObject", @selector(object));
    if (!timerObj) {
        return nil;
    }

    @try {
        [timerObj setValue:@(seconds) forKey:@"timerValue"];
        [timerObj setValue:state ?: @"Running" forKey:@"state"];
    } @catch (NSException* e) {
        AX_LOG(@"SATimerObject KVC failed: %@", e.reason);
        return nil;
    }
    return timerObj;
}

static id AXBuildTimerSnippet(NSInteger seconds, NSString* state)
{
    id snippet = AXAceMakeObject("SATimerSnippet", @selector(snippet));
    if (!snippet) {
        return nil;
    }

    id timerObj = AXBuildTimerObject(seconds, state);
    if (!timerObj) {
        return nil;
    }

    @try {
        [snippet setValue:@[ timerObj ] forKey:@"timers"];
    } @catch (NSException* e) {
        AX_LOG(@"SATimerSnippet KVC failed: %@", e.reason);
        return nil;
    }
    return snippet;
}

static id AXSynthSimpleTimerCommand(const char* className, SEL factorySelector, NSString* refId)
{
    id obj = AXAceMakeObject(className, factorySelector);
    if (!obj) {
        return nil;
    }

    @try {
        if (refId) {
            [obj setValue:refId forKey:@"refId"];
        }
    } @catch (NSException* e) {
        AX_LOG(@"%s KVC failed: %@", className, e.reason);
        return nil;
    }
    AX_LOG(@"built %s refId=%@", className, refId);
    return obj;
}

id AXSynthTimerSet(NSInteger seconds, NSString* refId)
{
    id timerObj = AXBuildTimerObject(seconds, @"Running");
    if (!timerObj) {
        return nil;
    }

    id setObj = AXAceMakeObject("SATimerSet", @selector(set));
    if (!setObj) {
        return nil;
    }

    @try {
        if (refId) {
            [setObj setValue:refId forKey:@"refId"];
        }

        [setObj setValue:timerObj forKey:@"timer"];
    } @catch (NSException* e) {
        AX_LOG(@"SATimerSet KVC failed: %@", e.reason);
        return nil;
    }
    AX_LOG(@"built SATimerSet seconds=%ld refId=%@", (long)seconds, refId);
    return setObj;
}

id AXSynthTimerCancel(NSString* refId)
{
    return AXSynthSimpleTimerCommand("SATimerCancel", @selector(cancel), refId);
}

id AXSynthTimerPause(NSString* refId)
{
    return AXSynthSimpleTimerCommand("SATimerPause", @selector(pause), refId);
}

id AXSynthTimerResume(NSString* refId)
{
    return AXSynthSimpleTimerCommand("SATimerResume", @selector(resume), refId);
}

id AXSynthTimerGet(NSString* refId)
{
    return AXSynthSimpleTimerCommand("SATimerGet", @selector(get), refId);
}

id AXSynthTimerStateResponse(AXTimerStateKind state, NSInteger seconds, NSString* spokenText, NSString* refId)
{
    if (spokenText.length == 0) {
        return nil;
    }

    id utterance = AXBuildUtterance(spokenText, spokenText, nil);
    if (!utterance) {
        AX_LOG(@"buildUtterance returned nil");
        return nil;
    }

    NSArray* views;
    if (state == AXTimerStateUnknown) {
        views = @[ utterance ];
    } else {
        id snippet = AXBuildTimerSnippet(seconds, AXTimerStateString(state));
        views = snippet ? @[ utterance, snippet ] : @[ utterance ];
    }

    id addViews = AXBuildAddViews(views, refId, NO);
    if (!addViews) {
        AX_LOG(@"buildAddViewsCommand returned nil");
        return nil;
    }

    AX_LOG(@"built timer state response: state=%@ seconds=%ld spoken=\"%@\"", AXTimerStateString(state), (long)seconds,
           spokenText);
    return addViews;
}

id AXBuildTimerSetSuccessResponse(NSInteger seconds, NSString* refId)
{
    NSString* spoken = [NSString stringWithFormat:AXLocalizedString(@"set.done"), AXFormatTimerDuration(seconds)];
    id resp = AXSynthTimerStateResponse(AXTimerStateRunning, seconds, spoken, refId);
    return resp ?: AXSynthAddViewsWithUtterance(spoken, refId);
}

static NSString* AXTimerUnitString(NSString* unit, NSInteger n)
{
    NSString* key = [@"unit." stringByAppendingString:unit];
    return [NSString stringWithFormat:AXLocalizedPluralString(key, n), (long)n];
}

NSString* AXFormatTimerDuration(NSInteger seconds)
{
    if (seconds <= 0) {
        return AXTimerUnitString(@"second", 0);
    }

    NSInteger h = seconds / 3600;
    NSInteger m = (seconds % 3600) / 60;
    NSInteger s = seconds % 60;
    NSMutableArray* parts = [NSMutableArray array];
    if (h > 0) {
        [parts addObject:AXTimerUnitString(@"hour", h)];
    }

    if (m > 0) {
        [parts addObject:AXTimerUnitString(@"minute", m)];
    }

    if (s > 0) {
        [parts addObject:AXTimerUnitString(@"second", s)];
    }

    return [parts componentsJoinedByString:AXLocalizedString(@"duration.joiner")];
}

AXTimerStateKind AXTimerStateOfReply(id reply, NSInteger* outSeconds)
{
    if (outSeconds) {
        *outSeconds = 0;
    }

    if (AXReplyFailed(reply)) {
        return AXTimerStateUnknown;
    }

    NSDictionary* timer = AXTimerPropertiesFromReply(reply);
    NSNumber* value = timer[@"timerValue"];
    if (outSeconds && [value isKindOfClass:[NSNumber class]]) {
        *outSeconds = value.integerValue;
    }

    NSString* state = timer[@"state"];
    return [state isKindOfClass:[NSString class]] ? AXTimerStateFromString(state) : AXTimerStateUnknown;
}

void AXTimerSay(NSString* spoken, AXTimerStateKind state, NSInteger seconds, NSString* refId)
{
    id views = AXSynthTimerStateResponse(state, seconds, spoken, refId) ?: AXSynthAddViewsWithUtterance(spoken, refId);
    if (views) {
        AXInjectAceObject(views);
    }

    id done = AXSynthRequestCompleted(refId);
    if (done) {
        AXInjectAceObject(done);
    }
}
