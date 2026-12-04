#import <Foundation/Foundation.h>
#import "AXLog.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <pthread.h>

#import "AXTransport.h"
#import "AXServer.h"
#import "AXNetwork.h"
#import "AXPlatform.h"
#import "AXInject.h"
#import "../Plugin/AXPluginLoader.h"

#define AX_LOG(...) AXLogWrite(@"[AX/Transport] " __VA_ARGS__)

#define AX_CONNECTION_TECHNOLOGY_WIFI 1000

static pthread_mutex_t sLinkLock = PTHREAD_MUTEX_INITIALIZER;
static id sConnection;
static id sConnectionDelegate;

static AXLocalMode sMode;
static NSString* sServerURL;
static BOOL sServerRecognition;

static volatile BOOL sServerFailed;

typedef NS_ENUM(NSInteger, AXRoute) {
    AXRouteNone = 0,
    AXRouteServer,
    AXRouteServerAnswered,
    AXRouteBuiltIn,
};
static char kAXRouteKey;

static id sNewestConnection;

static volatile BOOL sBuiltInActive;

static AXRoute AXTransportRouteOf(id connection)
{
    return (AXRoute)[objc_getAssociatedObject(connection, &kAXRouteKey) integerValue];
}

static void AXTransportSetRoute(id connection, AXRoute route)
{
    objc_setAssociatedObject(connection, &kAXRouteKey, [NSNumber numberWithInteger:route], OBJC_ASSOCIATION_RETAIN);
}

static NSString* AXTransportServerName(void)
{
    return sServerURL ?: @"Apple's server";
}

static void AXTransportRemember(id connection)
{
    id delegate = ((id (*)(id, SEL))objc_msgSend)(connection, @selector(delegate));
    // A server-closed connection drops its delegate after the close callback
    if (!delegate) {
        return;
    }

    pthread_mutex_lock(&sLinkLock);
    if (sConnection != connection) {
        [sConnection release];
        sConnection = [connection retain];
    }

    if (sConnectionDelegate != delegate) {
        [sConnectionDelegate release];
        sConnectionDelegate = [delegate retain];
    }

    pthread_mutex_unlock(&sLinkLock);
}

static void AXTransportReportOpen(id connection)
{
    id delegate = ((id (*)(id, SEL))objc_msgSend)(connection, @selector(delegate));
    AX_LOG(@"connected to the built-in server");
    if (AXPlatformIsAtLeast(7, 0, 0)) {
        Class typeClass = objc_getClass("ADConnectionType");
        id type = nil;
        if (typeClass) {
            type = ((id (*)(id, SEL, int))objc_msgSend)([typeClass alloc], @selector(initWithTechnology:),
                                                        AX_CONNECTION_TECHNOLOGY_WIFI);
            [type autorelease];
        }

        if (AXPlatformIsAtLeast(7, 1, 0)) {
            SEL opened = @selector(siriConnectionDidOpen:withConnectionType:routeId:delay:);
            if ([delegate respondsToSelector:opened]) {
                ((void (*)(id, SEL, id, id, id, double))objc_msgSend)(delegate, opened, connection, type, nil, 0.0);
                return;
            }
        } else {
            SEL opened = @selector(siriConnectionDidOpen:withConnectionType:);
            if ([delegate respondsToSelector:opened]) {
                ((void (*)(id, SEL, id, id))objc_msgSend)(delegate, opened, connection, type);
                return;
            }
        }
    } else {
        SEL opened = @selector(aceConnectionDidOpen:);
        if ([delegate respondsToSelector:opened]) {
            ((void (*)(id, SEL, id))objc_msgSend)(delegate, opened, connection);
            return;
        }
    }

    AX_LOG(@"ERROR: connection delegate %@ can't be told it opened", delegate);
}

static SEL AXTransportReceiveSelector(void)
{
    return AXPlatformIsAtLeast(7, 0, 0) ? @selector(siriConnection:didReceiveAceObject:)
                                        : @selector(aceConnection:didReceiveAceObject:);
}

BOOL AXTransportTakeServerFailure(void)
{
    if (!sServerFailed) {
        return NO;
    }

    sServerFailed = NO;
    return YES;
}

static void AXTransportUseBuiltIn(id connection)
{
    AXTransportSetRoute(connection, AXRouteBuiltIn);
    sBuiltInActive = YES;
    AXTransportRemember(connection);
    AXTransportReportOpen(connection);
}

static BOOL AXTransportStartBuiltIn(id connection)
{
    BOOL serverSilent = sNewestConnection && AXTransportRouteOf(sNewestConnection) == AXRouteServer;
    [sNewestConnection release];
    sNewestConnection = [connection retain];

    if (sMode == AXLocalModeAlways && !sServerRecognition) {
        AXTransportUseBuiltIn(connection);
        return YES;
    }

    if (serverSilent) {
        AX_LOG(@"%@ did not answer (answering on this device)", AXTransportServerName());
        sServerFailed = sServerURL != nil;
        AXTransportUseBuiltIn(connection);
        return YES;
    }

    if (AXCoreNetworkReachabilityStatus() == AXCoreNetworkReachabilityUnavailable) {
        AX_LOG(@"offline (answering on this device)");
        AXTransportUseBuiltIn(connection);
        return YES;
    }

    AX_LOG(@"connecting to %@", AXTransportServerName());
    AXTransportSetRoute(connection, AXRouteServer);
    sBuiltInActive = NO;
    return NO;
}

@interface AXSharedRequest : NSObject
@property (nonatomic, copy) NSString* refId;
@property (nonatomic, retain) id connection;
@property (nonatomic, copy) NSString* text;
@property (nonatomic, retain) NSMutableArray* audio;
@property (nonatomic, retain) NSMutableArray* held;
@property (nonatomic, assign) BOOL dictation;
@property (nonatomic, assign) BOOL holding;
@property (nonatomic, assign) BOOL local;
@property (nonatomic, assign) BOOL serverAnswered;
@property (nonatomic, assign) BOOL finished;
@property (nonatomic, assign) BOOL fallBack;
@property (nonatomic, assign) NSUInteger heard;
@end

@implementation AXSharedRequest
- (void)dealloc
{
    [_refId release];
    [_connection release];
    [_text release];
    [_audio release];
    [_held release];
    [super dealloc];
}
@end

#define AX_SHARED_LIMIT 8

#define AX_SHARED_PATIENCE 7.0

static pthread_mutex_t sSharedLock = PTHREAD_MUTEX_INITIALIZER;
static NSMutableDictionary* sShared;
static NSMutableArray* sSharedOrder;
static AXSharedRequest* sSharedSpeech;
static char kAXOwnKey;
static char kAXReleasedKey;

static NSString* AXTransportString(id object, SEL getter)
{
    if (![object respondsToSelector:getter]) {
        return nil;
    }

    id value = ((id (*)(id, SEL))objc_msgSend)(object, getter);
    return [value isKindOfClass:[NSString class]] ? value : nil;
}

static id AXTransportValue(id object, NSString* key)
{
    @try {
        return [object valueForKey:key];
    } @catch (NSException* exception) {
        return nil;
    }
}

static BOOL AXTransportCoversServer(void)
{
    return sServerRecognition || sMode == AXLocalModeWhenServerFails;
}

// Call with sSharedLock held
static AXSharedRequest* AXTransportShare(NSString* refId, id connection)
{
    AXSharedRequest* request = [[[AXSharedRequest alloc] init] autorelease];
    request.refId = refId;
    request.connection = connection;
    if (!sShared) {
        sShared = [[NSMutableDictionary alloc] init];
        sSharedOrder = [[NSMutableArray alloc] init];
    }

    if (![sShared objectForKey:refId]) {
        [sSharedOrder addObject:refId];
    }

    [sShared setObject:request forKey:refId];
    while (sSharedOrder.count > AX_SHARED_LIMIT) {
        [sShared removeObjectForKey:[sSharedOrder objectAtIndex:0]];
        [sSharedOrder removeObjectAtIndex:0];
    }
    return request;
}

static NSString* AXTransportRecognizedText(id recognized)
{
    NSMutableString* text = [NSMutableString string];
    @try {
        id recognition = [recognized valueForKey:@"recognition"];
        BOOL glue = YES;
        for (id phrase in [recognition valueForKey:@"phrases"]) {
            NSArray* interpretations = [phrase valueForKey:@"interpretations"];
            if (![interpretations isKindOfClass:[NSArray class]] || interpretations.count == 0) {
                continue;
            }

            for (id token in [[interpretations objectAtIndex:0] valueForKey:@"tokens"]) {
                NSString* word = [token valueForKey:@"text"];
                if (![word isKindOfClass:[NSString class]] || word.length == 0) {
                    continue;
                }

                id before = [token valueForKey:@"removeSpaceBefore"];
                id after = [token valueForKey:@"removeSpaceAfter"];
                if (!glue && ![before boolValue]) {
                    [text appendString:@" "];
                }

                [text appendString:word];
                glue = [after boolValue];
            }
        }
    } @catch (NSException* exception) {
        AX_LOG(@"can't read the server's recognition: %@", exception.reason);
        return nil;
    }
    return text;
}

// Call with sSharedLock held and run the returned block without it
static void (^AXTransportTakeOver(AXSharedRequest* request, NSString* why))(void)
{
    id connection = request.connection;
    NSString* refId = request.refId;
    if (request.text.length > 0 && !request.dictation) {
        NSString* text = request.text;
        request.local = YES;
        return [[^{
            AX_LOG(@"request %@ not answerable by the server (%@), local answer \"%@\"", refId, why, text);
            AXTransportRemember(connection);
            AXServerAnswerRecognized(text, refId, nil, nil);
        } copy] autorelease];
    }

    if (request.audio.count > 0) {
        NSArray* replay = [[request.audio copy] autorelease];
        request.audio = nil;
        request.local = YES;
        return [[^{
            AX_LOG(@"request %@ server recognition failed (%@), recognizing %lu audio objects locally", refId, why,
                   (unsigned long)replay.count);
            AXTransportRemember(connection);
            for (id command in replay) {
                AXServerReceive(command);
            }
        } copy] autorelease];
    }

    return nil;
}

// Call with sSharedLock held
static void AXTransportWatchSilence(AXSharedRequest* request)
{
    if (!AXTransportCoversServer()) {
        return;
    }

    NSUInteger heard = request.heard;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(AX_SHARED_PATIENCE * NSEC_PER_SEC)),
                   dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                       pthread_mutex_lock(&sSharedLock);
                       void (^work)(void) = nil;
                       if (!request.local && !request.finished && !request.serverAnswered && !request.holding &&
                           request.heard == heard && AXTransportRouteOf(request.connection) != AXRouteBuiltIn) {
                           work = AXTransportTakeOver(
                               request, [NSString stringWithFormat:@"silent for %.0f s", AX_SHARED_PATIENCE]);
                       }
                       pthread_mutex_unlock(&sSharedLock);
                       if (work) {
                           work();
                       }
                   });
}

static void AXTransportTryHere(AXSharedRequest* request, NSString* text);

static BOOL AXTransportSendShared(id connection, id command)
{
    NSString* className = NSStringFromClass([command class]);
    NSString* aceId = AXTransportString(command, @selector(aceId));
    NSString* refId = AXTransportString(command, @selector(refId));

    if ([className isEqualToString:@"SASSpeechPacket"] || [className isEqualToString:@"SASFinishSpeech"]) {
        pthread_mutex_lock(&sSharedLock);
        AXSharedRequest* request = refId ? [sShared objectForKey:refId] : nil;
        if (!request) {
            request = sSharedSpeech;
        }

        BOOL local = request.local;
        if (!local) {
            [request.audio addObject:command];
            if (request && [className isEqualToString:@"SASFinishSpeech"]) {
                AXTransportWatchSilence(request);
            }
        }

        pthread_mutex_unlock(&sSharedLock);
        if (local) {
            AXServerReceive(command);
        }

        return local;
    }

    if (AXServerOwnsReply(refId)) {
        AXServerReceive(command);
        return YES;
    }

    if ([className isEqualToString:@"SASStartSpeechRequest"] ||
        [className isEqualToString:@"SASStartSpeechDictation"]) {
        if (aceId.length == 0) {
            return NO;
        }

        pthread_mutex_lock(&sSharedLock);
        AXSharedRequest* request = AXTransportShare(aceId, connection);
        request.dictation = [className isEqualToString:@"SASStartSpeechDictation"];
        if (AXTransportCoversServer()) {
            request.audio = [NSMutableArray arrayWithObject:command];
        }

        [sSharedSpeech release];
        sSharedSpeech = [request retain];
        pthread_mutex_unlock(&sSharedLock);
        return NO;
    }
    if (([className isEqualToString:@"SAUIConfirmSnippet"] || [className isEqualToString:@"SAUICancelSnippet"]) &&
        AXInjectAwaitsAnswer()) {
        AXServerReceive(command);
        return YES;
    }
    if ([className isEqualToString:@"SAStartRequest"] ||
        [className isEqualToString:@"SASStartCorrectedSpeechRequest"]) {
        id utterance = AXTransportValue(command, @"utterance");
        if (aceId.length == 0 || ![utterance isKindOfClass:[NSString class]] || [(NSString*)utterance length] == 0) {
            return NO;
        }

        BOOL local = sServerRecognition || AXInjectAwaitsAnswer() || AXInjectIsToken(utterance);
        pthread_mutex_lock(&sSharedLock);
        AXSharedRequest* request = AXTransportShare(aceId, connection);
        request.text = utterance;
        request.local = local;
        request.holding = !local;
        pthread_mutex_unlock(&sSharedLock);
        if (!local) {
            AXTransportTryHere(request, utterance);
            return NO;
        }

        AX_LOG(@"request %@ (\"%@\") is answered on this device", aceId, utterance);
        AXTransportRemember(connection);
        AXServerReceive(command);
        return YES;
    }
    if ([className isEqualToString:@"SACancelRequest"] || [className isEqualToString:@"SASCancelSpeech"]) {
        pthread_mutex_lock(&sSharedLock);
        AXSharedRequest* request = refId ? [sShared objectForKey:refId] : nil;
        BOOL local = request.local;
        request.finished = YES;
        pthread_mutex_unlock(&sSharedLock);
        if (local) {
            AXServerReceive(command);
        }

        return local;
    }

    if ([className isEqualToString:@"SALoadAssistant"] || [className isEqualToString:@"SACreateAssistant"] ||
        [className isEqualToString:@"SASetAssistantData"] || [className isEqualToString:@"SASetRestrictions"] ||
        [className isEqualToString:@"SASetRequestOrigin"] || [className isEqualToString:@"SAClearContext"]) {
        AXServerNote(command);
    }
    return NO;
}

static void AXTransportDecided(AXSharedRequest* request, BOOL answered)
{
    if (!answered) {
        pthread_mutex_lock(&sSharedLock);
        void (^take)(void) = nil;
        if (request.fallBack && !request.local && !request.finished) {
            request.holding = NO;
            request.held = nil;
            take = AXTransportTakeOver(request, @"the connection failed");
        }

        pthread_mutex_unlock(&sSharedLock);
        if (take) {
            take();
            return;
        }
    }

    if (answered) {
        pthread_mutex_lock(&sSharedLock);
        request.local = YES;
        request.holding = NO;
        NSUInteger dropped = request.held.count;
        request.held = nil;
        pthread_mutex_unlock(&sSharedLock);
        AX_LOG(@"request %@ is answered on this device (%lu of the server's "
               @"objects dropped so far)",
               request.refId, (unsigned long)dropped);
        return;
    }

    id connection = request.connection;
    id delegate = ((id (*)(id, SEL))objc_msgSend)(connection, @selector(delegate));
    SEL received = AXTransportReceiveSelector();
    for (;;) {
        pthread_mutex_lock(&sSharedLock);
        id object = nil;
        if (request.held.count > 0) {
            object = [[[request.held objectAtIndex:0] retain] autorelease];
            [request.held removeObjectAtIndex:0];
        } else {
            request.holding = NO;
            request.held = nil;
            if (!request.local && !request.finished && !request.serverAnswered) {
                AXTransportWatchSilence(request);
            }
        }

        pthread_mutex_unlock(&sSharedLock);
        if (!object) {
            break;
        }

        objc_setAssociatedObject(object, &kAXReleasedKey, [NSNumber numberWithBool:YES], OBJC_ASSOCIATION_RETAIN);
        @try {
            if ([delegate respondsToSelector:received]) {
                ((void (*)(id, SEL, id, id))objc_msgSend)(delegate, received, connection, object);
            }
        } @catch (NSException* exception) {
            AX_LOG(@"handing over %@ threw: %@", NSStringFromClass([object class]), exception.reason);
        }
    }
}

static void AXTransportTryHere(AXSharedRequest* request, NSString* text)
{
    text = [[text copy] autorelease];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        @autoreleasepool {
            AXPluginLoaderWaitUntilLoaded(8.0);
            NSSet* plugins = AXPluginLoaderAnswerLocallyIDs();
            if (plugins.count == 0 && !AXInjectAwaitsAnswer()) {
                AXTransportDecided(request, NO);
                return;
            }

            AXTransportRemember(request.connection);
            AXServerAnswerRecognized(text, request.refId, plugins, ^(BOOL answered) {
                AXTransportDecided(request, answered);
            });
        }
    });
}

static BOOL AXTransportReceiveShared(id connection, id object, void (^*after)(void))
{
    if (objc_getAssociatedObject(object, &kAXOwnKey)) {
        return YES;
    }

    AXRoute route = AXTransportRouteOf(connection);
    if (route != AXRouteServer && route != AXRouteServerAnswered) {
        return YES;
    }

    BOOL released = objc_getAssociatedObject(object, &kAXReleasedKey) != nil;
    NSString* className = NSStringFromClass([object class]);
    NSString* refId = AXTransportString(object, @selector(refId));
    if (!released) {
        if (route == AXRouteServer) {
            AXTransportSetRoute(connection, AXRouteServerAnswered);
        }

        AX_LOG(@"%@ sent %@%@", AXTransportServerName(), className,
               refId ? [@" for " stringByAppendingString:refId] : @"");
    }

    if (refId.length == 0) {
        return YES;
    }

    BOOL pass = YES;
    BOOL answer = NO, attempt = NO;
    void (^takeOver)(void) = nil;
    NSString* text = nil;
    pthread_mutex_lock(&sSharedLock);
    AXSharedRequest* request = [[[sShared objectForKey:refId] retain] autorelease];
    if (!released) {
        request.heard += 1;
    }

    if (!request) {
    } else if (request.local) {
        pass = NO;
    } else if (request.holding && !released) {
        if (!request.held) {
            request.held = [NSMutableArray array];
        }

        [request.held addObject:object];
        pass = NO;
    } else if ([className isEqualToString:@"SASSpeechRecognized"]) {
        if (request.dictation) {
            request.serverAnswered = YES;
        } else if (!request.text) {
            text = AXTransportRecognizedText(object);
            if (text.length > 0) {
                request.text = text;
                if (sServerRecognition) {
                    request.local = YES;
                    answer = YES;
                } else {
                    request.holding = YES;
                    attempt = YES;
                }
            }
        }
    } else if ([className isEqualToString:@"SACommandFailed"] || [className isEqualToString:@"SASSpeechFailure"] ||
               ([className isEqualToString:@"SARequestCompleted"] &&
                [AXTransportValue(object, @"callbacks") count] == 0)) {
        if (!request.serverAnswered && AXTransportCoversServer()) {
            takeOver = AXTransportTakeOver(request, className);
        }

        if (takeOver) {
            pass = NO;
        } else {
            request.finished = YES;
        }
    } else {
        request.serverAnswered = YES;
        request.audio = nil;
    }

    pthread_mutex_unlock(&sSharedLock);

    if (!request) {
        return YES;
    }

    if (answer) {
        AX_LOG(@"request %@ recognized by the server, answered locally as \"%@\"", refId, text);
        *after = [[^{
            AXTransportRemember(connection);
            AXServerAnswerRecognized(text, refId, nil, nil);
        } copy] autorelease];
    } else if (attempt) {
        *after = [[^{
            AXTransportTryHere(request, text);
        } copy] autorelease];
    } else if (takeOver) {
        *after = takeOver;
    } else if (!pass && !request.holding) {
        AX_LOG(@"request %@ answered locally, server %@ dropped", refId, className);
    }

    return pass;
}

static BOOL AXTransportResentInHand(id command)
{
    NSString* className = NSStringFromClass([command class]);
    if (![className isEqualToString:@"SAStartRequest"] &&
        ![className isEqualToString:@"SASStartCorrectedSpeechRequest"]) {
        return NO;
    }
    NSString* aceId = AXTransportString(command, @selector(aceId));
    if (aceId.length == 0) {
        return NO;
    }

    BOOL drop = NO;
    pthread_mutex_lock(&sSharedLock);
    AXSharedRequest* request = [sShared objectForKey:aceId];
    if (request.local) {
        drop = YES;
    } else if (request.holding) {
        request.fallBack = YES;
        drop = YES;
    } else if (request) {
        request.local = YES;
    }

    pthread_mutex_unlock(&sSharedLock);
    if (drop) {
        AX_LOG(@"request %@ already handled, session resend ignored", aceId);
    }

    return drop;
}

static BOOL AXTransportSendBuiltIn(id connection, id command)
{
    switch (AXTransportRouteOf(connection)) {
    case AXRouteBuiltIn:
        if (!AXTransportResentInHand(command)) {
            AXServerReceive(command);
        }

        return YES;
    case AXRouteServer:
    case AXRouteServerAnswered:
        return AXTransportSendShared(connection, command);
    default:
        return NO;
    }
}

static BOOL AXTransportFallBack(id connection, NSError* error)
{
    NSString* why =
        error ? [NSString stringWithFormat:@"%@ %ld", error.domain, (long)error.code] : @"closed the connection";
    switch (AXTransportRouteOf(connection)) {
    case AXRouteServer:
        AX_LOG(@"%@ did not answer (%@), answering on this device", AXTransportServerName(), why);
        sServerFailed = sServerURL != nil;
        AXTransportUseBuiltIn(connection);
        return YES;
    case AXRouteBuiltIn:
        return YES;
    case AXRouteServerAnswered: {
        AX_LOG(@"%@ failed (%@)", AXTransportServerName(), why);
        if (!AXTransportCoversServer()) {
            return NO;
        }

        NSMutableArray* work = [NSMutableArray array];
        BOOL deciding = NO;
        pthread_mutex_lock(&sSharedLock);
        for (NSString* refId in sSharedOrder) {
            AXSharedRequest* request = [sShared objectForKey:refId];
            if (request.connection != connection || request.local || request.finished || request.serverAnswered) {
                continue;
            }

            if (request.holding) {
                request.fallBack = YES;
                deciding = YES;
                continue;
            }

            void (^take)(void) = AXTransportTakeOver(request, @"the connection failed");
            if (take) {
                [work addObject:take];
            }
        }
        pthread_mutex_unlock(&sSharedLock);
        if (work.count == 0 && !deciding) {
            return NO;
        }

        sServerFailed = sServerURL != nil;
        AXTransportSetRoute(connection, AXRouteBuiltIn);
        sBuiltInActive = YES;
        AXTransportRemember(connection);
        for (void (^take)(void) in work) {
            take();
        }
        return YES;
    }
    default:
        return NO;
    }
}

%group AXServerSession

%hook ADSession

- (BOOL)_authenticationDisabled
{
    if (sBuiltInActive || sServerURL) {
        return YES;
    }

    return %orig;
}

%end

%end

%group AXServerAddress

%hook ADAccount

- (NSString*)hostname
{
    return sServerURL;
}

%end

%end

%group AXServerSiriConnection

%hook ADSiriConnection

- (void)start
{
    if (AXTransportStartBuiltIn(self)) {
        return;
    }

    %orig;
}

- (void)sendCommand:(id)command errorHandler:(id)errorHandler
{
    if (AXTransportSendBuiltIn(self, command)) {
        return;
    }

    %orig;
}

%end

%end

%group AXServerAceConnection

%hook ADAceConnection

- (BOOL)sendCommand:(id)command error:(NSError**)error
{
    if (!AXTransportSendBuiltIn(self, command)) {
        return %orig;
    }

    if (error) {
        *error = nil;
    }

    return YES;
}

%end

%end

%group AXServerAceStart6

%hook ADAceConnection

- (void)startWithAceHost:(id)aceHost languageCode:(id)languageCode timeout:(double)timeout preferWWAN:(BOOL)preferWWAN
{
    if (AXTransportStartBuiltIn(self)) {
        return;
    }

    %orig;
}

%end

%end

%group AXServerAceStart51

%hook ADAceConnection

- (void)startWithAceHost:(id)aceHost timeout:(double)timeout preferWWAN:(BOOL)preferWWAN
{
    if (AXTransportStartBuiltIn(self)) {
        return;
    }

    %orig;
}

%end

%end

%group AXServerAceStart50

%hook ADAceConnection

- (void)startWithAceHost:(id)aceHost timeout:(double)timeout
{
    if (AXTransportStartBuiltIn(self)) {
        return;
    }

    %orig;
}

%end

%end

%group AXFallback7

%hook ADSession

- (void)siriConnection:(id)connection didReceiveAceObject:(id)object
{
    void (^after)(void) = nil;
    if (AXTransportReceiveShared(connection, object, &after)) {
        %orig;
    }

    if (after) {
        after();
    }
}

- (void)siriConnection:(id)connection didEncounterError:(NSError*)error analysisInfo:(id)analysisInfo
{
    if (AXTransportFallBack(connection, error)) {
        return;
    }

    %orig;
}

- (void)siriConnectionDidClose:(id)connection
{
    if (AXTransportFallBack(connection, nil)) {
        return;
    }

    %orig;
}

%end

%end

%group AXFallback6

%hook ADSession

- (void)aceConnection:(id)connection didReceiveAceObject:(id)object
{
    void (^after)(void) = nil;
    if (AXTransportReceiveShared(connection, object, &after)) {
        %orig;
    }

    if (after) {
        after();
    }
}

- (void)aceConnection:(id)connection didEncounterError:(NSError*)error analysisInfo:(id)analysisInfo
{
    if (AXTransportFallBack(connection, error)) {
        return;
    }

    %orig;
}

- (void)aceConnectionDidClose:(id)connection
{
    if (AXTransportFallBack(connection, nil)) {
        return;
    }

    %orig;
}

%end

%end

%group AXFallback5

%hook ADSession

- (void)aceConnection:(id)connection didReceiveAceObject:(id)object
{
    void (^after)(void) = nil;
    if (AXTransportReceiveShared(connection, object, &after)) {
        %orig;
    }

    if (after) {
        after();
    }
}

- (void)aceConnection:(id)connection didEncounterError:(NSError*)error
{
    if (AXTransportFallBack(connection, error)) {
        return;
    }

    %orig;
}

- (void)aceConnectionDidClose:(id)connection
{
    if (AXTransportFallBack(connection, nil)) {
        return;
    }

    %orig;
}

%end

%end

BOOL AXTransportDeliver(id aceObject)
{
    if (!aceObject) {
        return NO;
    }

    pthread_mutex_lock(&sLinkLock);
    id connection = [sConnection retain];
    id delegate = [sConnectionDelegate retain];
    pthread_mutex_unlock(&sLinkLock);

    SEL received = AXTransportReceiveSelector();
    if (!connection || ![delegate respondsToSelector:received]) {
        AX_LOG(@"ERROR: no open connection, %@ dropped", NSStringFromClass([aceObject class]));
        [connection release];
        [delegate release];
        return NO;
    }

    objc_setAssociatedObject(aceObject, &kAXOwnKey, [NSNumber numberWithBool:YES], OBJC_ASSOCIATION_RETAIN);
    id object = [aceObject retain];
    // Never deliver from inside the daemon's own send call
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            ((void (*)(id, SEL, id, id))objc_msgSend)(delegate, received, connection, object);
        } @catch (NSException* exception) {
            AX_LOG(@"delivering %@ threw: %@", NSStringFromClass([object class]), exception.reason);
        }
        [object release];
        [connection release];
        [delegate release];
    });
    return YES;
}

void AXTransportInstall(AXLocalMode mode)
{
    sMode = mode;
    sServerURL = [AXSettingsServerURL() copy];
    sServerRecognition = mode == AXLocalModeAlways && AXSettingsServerRecognition();
    if (!objc_getClass("ADSession") || !objc_getClass("ADAccount")) {
        AX_LOG(@"ERROR: ADSession or ADAccount missing, Siri unchanged");
        return;
    }

    if (sServerURL) {
        %init(AXServerAddress);
        AX_LOG(@"server: %@", sServerURL);
    }

    if (mode != AXLocalModeNever || sServerURL) {
        %init(AXServerSession);
    }

    if (mode == AXLocalModeNever) {
        AX_LOG(@"answering on the server only");
        return;
    }

    const char* connectionClass = AXPlatformIsAtLeast(7, 0, 0) ? "ADSiriConnection" : "ADAceConnection";
    if (!objc_getClass(connectionClass)) {
        AX_LOG(@"ERROR: %s missing, built-in server not connected", connectionClass);
        return;
    }

    if (AXPlatformIsAtLeast(7, 0, 0)) {
        %init(AXServerSiriConnection);
    } else {
        %init(AXServerAceConnection);
        if (AXPlatformIsAtLeast(6, 0, 0)) {
            %init(AXServerAceStart6);
        } else if (AXPlatformIsAtLeast(5, 1, 0)) {
            %init(AXServerAceStart51);
        } else {
            %init(AXServerAceStart50);
        }
    }

    if (mode == AXLocalModeAlways && !sServerRecognition) {
        AX_LOG(@"%s -> built-in server", connectionClass);
        return;
    }

    if (AXPlatformIsAtLeast(7, 0, 0)) {
        %init(AXFallback7);
    } else if (AXPlatformIsAtLeast(6, 0, 0)) {
        %init(AXFallback6);
    } else {
        %init(AXFallback5);
    }

    if (sServerRecognition) {
        AX_LOG(@"%s -> %@ for recognition, built-in server answers (fully local when unreachable)", connectionClass,
               AXTransportServerName());
        return;
    }

    AX_LOG(@"%s -> %@ (built-in server when unreachable)%@", connectionClass, AXTransportServerName(),
           mode == AXLocalModeWhenServerFails ? @" or can't answer" : @"");
}
