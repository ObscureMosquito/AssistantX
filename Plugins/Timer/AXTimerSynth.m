#import "AXTimerSynth.h"
#import "AXTimerCancelIntent.h"
#import "AssistantXPluginSDK.h"

#define AX_LOG(...) NSLog(@"[AX/TimerSynth] " __VA_ARGS__)

@interface NSObject (AXAceObjectAccessors)
- (NSString *)encodedClassName;
- (id)propertyForKey:(NSString *)key;
@end

static NSString *AXTimerStateString(AXTimerStateKind state) {
    switch (state) {
        case AXTimerStateRunning: return @"Running";
        case AXTimerStatePaused:  return @"Paused";
        case AXTimerStateStopped: return @"Stopped";
        default:                  return @"Undefined";
    }
}

static AXTimerStateKind AXTimerStateFromString(NSString *s) {
    if ([s isEqualToString:@"Running"]) return AXTimerStateRunning;
    if ([s isEqualToString:@"Paused"])  return AXTimerStatePaused;
    if ([s isEqualToString:@"Stopped"]) return AXTimerStateStopped;
    return AXTimerStateUnknown;
}

static id AXBuildTimerObject(NSInteger seconds, NSString *state) {
    id timerObj = AXAceMakeObject("SATimerObject", @selector(object));
    if (!timerObj) return nil;
    @try {
        [timerObj setValue:@(seconds) forKey:@"timerValue"];
        [timerObj setValue:state ?: @"Running" forKey:@"state"];
    } @catch (NSException *e) {
        AX_LOG(@"SATimerObject KVC failed: %@", e.reason);
        return nil;
    }
    return timerObj;
}

static id AXBuildTimerSnippet(NSInteger seconds, NSString *state) {
    id snippet = AXAceMakeObject("SATimerSnippet", @selector(snippet));
    if (!snippet) return nil;
    id timerObj = AXBuildTimerObject(seconds, state);
    if (!timerObj) return nil;
    @try {
        [snippet setValue:@[ timerObj ] forKey:@"timers"];
    } @catch (NSException *e) {
        AX_LOG(@"SATimerSnippet KVC failed: %@", e.reason);
        return nil;
    }
    return snippet;
}

static id AXSynthSimpleTimerCommand(const char *className,
                                     SEL factorySelector,
                                     NSString *refId) {
    id obj = AXAceMakeObject(className, factorySelector);
    if (!obj) return nil;
    @try {
        if (refId) [obj setValue:refId forKey:@"refId"];
    } @catch (NSException *e) {
        AX_LOG(@"%s KVC failed: %@", className, e.reason);
        return nil;
    }
    AX_LOG(@"built %s refId=%@", className, refId);
    return obj;
}

id AXSynthTimerSet(NSInteger seconds, NSString *refId) {
    id timerObj = AXBuildTimerObject(seconds, @"Running");
    if (!timerObj) return nil;

    id setObj = AXAceMakeObject("SATimerSet", @selector(set));
    if (!setObj) return nil;
    @try {
        if (refId) [setObj setValue:refId forKey:@"refId"];
        [setObj setValue:timerObj forKey:@"timer"];
    } @catch (NSException *e) {
        AX_LOG(@"SATimerSet KVC failed: %@", e.reason);
        return nil;
    }
    AX_LOG(@"built SATimerSet seconds=%ld refId=%@", (long)seconds, refId);
    return setObj;
}

id AXSynthTimerCancel(NSString *refId) {
    return AXSynthSimpleTimerCommand("SATimerCancel", @selector(cancel), refId);
}

id AXSynthTimerPause(NSString *refId) {
    return AXSynthSimpleTimerCommand("SATimerPause", @selector(pause), refId);
}

id AXSynthTimerResume(NSString *refId) {
    return AXSynthSimpleTimerCommand("SATimerResume", @selector(resume), refId);
}

id AXSynthTimerGet(NSString *refId) {
    return AXSynthSimpleTimerCommand("SATimerGet", @selector(get), refId);
}

id AXSynthTimerStateResponse(AXTimerStateKind state, NSInteger seconds,
                              NSString *spokenText, NSString *refId) {
    if (spokenText.length == 0) return nil;

    id utterance = AXBuildUtterance(spokenText, spokenText, nil);
    if (!utterance) {
        AX_LOG(@"buildUtterance returned nil");
        return nil;
    }

    NSArray *views;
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
    AX_LOG(@"built timer state response: state=%@ seconds=%ld spoken=\"%@\"",
           AXTimerStateString(state), (long)seconds, spokenText);
    return addViews;
}

id AXBuildTimerSetSuccessResponse(NSInteger seconds, NSString *refId) {
    NSString *spoken = [NSString stringWithFormat:@"Your %@ timer is set.",
                        AXFormatTimerDuration(seconds)];
    id resp = AXSynthTimerStateResponse(AXTimerStateRunning, seconds,
                                         spoken, refId);
    return resp ?: AXSynthAddViewsWithUtterance(spoken, refId);
}

NSString *AXFormatTimerDuration(NSInteger seconds) {
    if (seconds <= 0) return @"0 seconds";
    NSInteger h = seconds / 3600;
    NSInteger m = (seconds % 3600) / 60;
    NSInteger s = seconds % 60;
    NSMutableArray *parts = [NSMutableArray array];
    if (h > 0) [parts addObject:[NSString stringWithFormat:@"%ld hour%s",
                                  (long)h, h == 1 ? "" : "s"]];
    if (m > 0) [parts addObject:[NSString stringWithFormat:@"%ld minute%s",
                                  (long)m, m == 1 ? "" : "s"]];
    if (s > 0) [parts addObject:[NSString stringWithFormat:@"%ld second%s",
                                  (long)s, s == 1 ? "" : "s"]];
    return [parts componentsJoinedByString:@" "];
}

id AXBuildTimerReplyResponse(id reply, id error, id command) {
    if (!command) return nil;
    NSString *cmdClass = NSStringFromClass([command class]);

    BOOL isCancel = [cmdClass isEqualToString:@"SATimerCancel"];
    BOOL isPause  = [cmdClass isEqualToString:@"SATimerPause"];
    BOOL isResume = [cmdClass isEqualToString:@"SATimerResume"];
    BOOL isGet    = [cmdClass isEqualToString:@"SATimerGet"];
    if (!(isCancel || isPause || isResume || isGet)) return nil;

    NSString *refId = nil;
    @try { refId = [command valueForKey:@"refId"]; } @catch (NSException *e) {}
    if (refId.length == 0) return nil;

    NSString *replyEncoded = nil;
    if ([reply respondsToSelector:@selector(encodedClassName)]) {
        replyEncoded = [reply encodedClassName];
    }
    BOOL isFailure = (error != nil) || !reply
                  || [replyEncoded isEqualToString:@"CommandFailed"];

    NSString *cancelVerb = isCancel ? AXTimerCancelTakePendingVerb() : nil;

    if (isFailure) {
        NSString *msg;
        if (isCancel) {
            msg = [NSString stringWithFormat:@"There's no timer to %@.",
                   cancelVerb ?: @"cancel"];
        }
        else if (isPause)  msg = @"There's no timer to pause.";
        else if (isResume) msg = @"There's no timer to resume.";
        else               msg = @"There's no timer running.";
        AX_LOG(@"reply failure for %@ (encoded=%@): %@",
               cmdClass, replyEncoded ?: @"(nil)", msg);
        return AXSynthAddViewsWithUtterance(msg, refId);
    }

    if (isCancel) {
        NSString *msg;
        if      ([cancelVerb isEqualToString:@"reset"]) msg = @"Okay, your timer is reset.";
        else if ([cancelVerb isEqualToString:@"stop"])  msg = @"Okay, your timer is stopped.";
        else                                            msg = @"Okay, your timer is canceled.";
        return AXSynthAddViewsWithUtterance(msg, refId);
    }

    NSDictionary *timerDict = nil;
    if ([reply respondsToSelector:@selector(propertyForKey:)]) {
        id v = [reply propertyForKey:@"timer"];
        if ([v isKindOfClass:[NSDictionary class]]) timerDict = v;
    }

    NSInteger seconds = 0;
    NSString *stateStr = nil;
    NSDictionary *timerProps = timerDict[@"properties"];
    if ([timerProps isKindOfClass:[NSDictionary class]]) {
        NSNumber *val = timerProps[@"timerValue"];
        if ([val isKindOfClass:[NSNumber class]]) seconds = [val integerValue];
        NSString *s = timerProps[@"state"];
        if ([s isKindOfClass:[NSString class]]) stateStr = s;
    }
    AXTimerStateKind state = AXTimerStateFromString(stateStr);

    if (isPause) {
        return AXSynthAddViewsWithUtterance(@"Timer paused.", refId);
    }
    if (isResume) {
        NSString *spoken = (seconds > 0)
            ? [NSString stringWithFormat:@"Timer resumed, %@ left.",
                AXFormatTimerDuration(seconds)]
            : @"Timer resumed.";
        return AXSynthTimerStateResponse(AXTimerStateRunning, seconds,
                                          spoken, refId);
    }
    if (state == AXTimerStateRunning) {
        NSString *spoken = [NSString stringWithFormat:@"%@ left.",
                            AXFormatTimerDuration(seconds)];
        return AXSynthTimerStateResponse(state, seconds, spoken, refId);
    }
    if (state == AXTimerStatePaused) {
        NSString *spoken = [NSString stringWithFormat:
            @"Your timer is paused at %@.", AXFormatTimerDuration(seconds)];
        return AXSynthAddViewsWithUtterance(spoken, refId);
    }
    return AXSynthAddViewsWithUtterance(@"There's no timer running.", refId);
}
