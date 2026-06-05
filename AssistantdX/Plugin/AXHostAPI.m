#import "AXHostAPI.h"
#import "../Core/AXIntentRegistry.h"
#import "../Core/AXAceSynth.h"
#import "../Core/AXInject.h"
#import "../Core/AXReplyRouter.h"
#import "../Core/AXResponseBuilder.h"

static void AXHostRegisterIntent(id intent) {
    [[AXIntentRegistry sharedRegistry] registerIntent:intent];
}

static void AXHostLogMessage(const char *tag, NSString *message) {
    NSLog(@"[plugin:%s] %@", tag ? tag : "?", message ?: @"(nil)");
}

static id AXHostBuildUtterance(NSString *text, NSString *speakable,
                               NSString *identifier) {
    return [AXResponseBuilder buildUtteranceWithText:text
                                           speakable:speakable
                                          identifier:identifier];
}
static id AXHostBuildUserUtterance(NSString *text) {
    return [AXResponseBuilder buildUserUtteranceWithText:text];
}
static id AXHostBuildAddViews(NSArray *views, NSString *refId, BOOL scrollToTop) {
    return [AXResponseBuilder buildAddViewsCommandWithViews:views
                                                     refId:refId
                                               scrollToTop:scrollToTop];
}
static id AXHostBuildRequestCompleted(NSString *refId) {
    return [AXResponseBuilder buildRequestCompletedWithRefId:refId];
}
static NSString *AXHostGenerateAceId(void) {
    return [AXResponseBuilder generateAceId];
}
static id AXHostCreateSAObject(NSString *className) {
    return [AXResponseBuilder createSAObject:className];
}
static id AXHostDeepMutableCopy(id object) {
    return [AXResponseBuilder deepMutableCopy:object];
}

const AXHostAPI *AXHostAPIShared(void) {
    static AXHostAPI api;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // memset first so reserved[] (and any unset future-minor field) is NULL.
        memset(&api, 0, sizeof(api));

        api.structSize  = (uint32_t)sizeof(AXHostAPI);
        api.abiVersion  = AX_PLUGIN_ABI_VERSION;

        api.registerIntent          = AXHostRegisterIntent;
        api.registerReplyHandler    = AXReplyRouterRegister;
        api.unregisterReplyHandler  = AXReplyRouterUnregister;

        api.synthAddViewsWithUtterance       = AXSynthAddViewsWithUtterance;
        api.synthSpeechRecognized            = AXSynthSpeechRecognized;
        api.synthRequestCompleted            = AXSynthRequestCompleted;
        api.synthCloseAssistant              = AXSynthCloseAssistant;
        api.synthResultCallback              = AXSynthResultCallback;
        api.synthRequestCompletedWithCallbacks =
                                        AXSynthRequestCompletedWithCallbacks;
        api.synthConfirmationResponse        = AXSynthConfirmationResponse;
        api.aceMakeObject                    = AXAceMakeObject;

        api.markRequestOutstanding  = AXMarkRequestOutstanding;
        api.injectAceObject         = AXInjectAceObject;
        api.currentSpeechRefId      = AXInjectCurrentSpeechRefId;
        api.deferredResponseSentinel = AXDeferredResponseSentinel;

        api.logMessage              = AXHostLogMessage;

        // ABI minor 1: generic SAObject builders.
        api.aceClass                = AXAceClass;
        api.buildUtterance          = AXHostBuildUtterance;
        api.buildUserUtterance      = AXHostBuildUserUtterance;
        api.buildAddViews           = AXHostBuildAddViews;
        api.buildRequestCompleted   = AXHostBuildRequestCompleted;
        api.generateAceId           = AXHostGenerateAceId;
        api.createSAObject          = AXHostCreateSAObject;
        api.deepMutableCopy         = AXHostDeepMutableCopy;
    });
    return &api;
}
