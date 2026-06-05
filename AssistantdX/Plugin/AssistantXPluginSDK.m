#import "AssistantXPluginSDK.h"

static const AXHostAPI *gAXHost = NULL;

void AXPluginSDKInit(const AXHostAPI *host) { gAXHost = host; }
const AXHostAPI *AXPluginHost(void) { return gAXHost; }

#define AX_HOST (gAXHost)
#define AX_FWD(field, ...) \
    do { if (AX_HOST && AX_HOST->field) return AX_HOST->field(__VA_ARGS__); } while (0)

void AXRegisterIntent(id intent) {
    if (gAXHost && gAXHost->registerIntent) gAXHost->registerIntent(intent);
}
void AXPluginLog(const char *tag, NSString *message) {
    if (gAXHost && gAXHost->logMessage) gAXHost->logMessage(tag, message);
}

Class AXAceClass(const char *className) {
    if (gAXHost && gAXHost->aceClass) return gAXHost->aceClass(className);
    return Nil;
}
id AXAceMakeObject(const char *className, SEL factorySelector) {
    AX_FWD(aceMakeObject, className, factorySelector);
    return nil;
}

id AXSynthSpeechRecognized(NSString *text, NSString *refId) {
    AX_FWD(synthSpeechRecognized, text, refId);
    return nil;
}
id AXSynthAddViewsWithUtterance(NSString *text, NSString *refId) {
    AX_FWD(synthAddViewsWithUtterance, text, refId);
    return nil;
}
id AXSynthRequestCompleted(NSString *refId) {
    AX_FWD(synthRequestCompleted, refId);
    return nil;
}
id AXSynthCloseAssistant(NSString *refId) {
    AX_FWD(synthCloseAssistant, refId);
    return nil;
}
id AXSynthResultCallback(NSInteger code, NSArray *commands) {
    AX_FWD(synthResultCallback, code, commands);
    return nil;
}
id AXSynthRequestCompletedWithCallbacks(NSString *refId, NSArray *callbacks) {
    AX_FWD(synthRequestCompletedWithCallbacks, refId, callbacks);
    return nil;
}
id AXSynthConfirmationResponse(NSString *spokenQuestion, NSString *confirmText,
                               NSString *denyText, NSArray *confirmCommands,
                               NSArray *denyCommands, NSString *refId) {
    AX_FWD(synthConfirmationResponse, spokenQuestion, confirmText, denyText,
           confirmCommands, denyCommands, refId);
    return nil;
}

void AXMarkRequestOutstanding(NSString *refId) {
    if (gAXHost && gAXHost->markRequestOutstanding)
        gAXHost->markRequestOutstanding(refId);
}
BOOL AXInjectAceObject(id aceObject) {
    if (gAXHost && gAXHost->injectAceObject)
        return gAXHost->injectAceObject(aceObject);
    return NO;
}
NSString *AXInjectCurrentSpeechRefId(void) {
    if (gAXHost && gAXHost->currentSpeechRefId)
        return gAXHost->currentSpeechRefId();
    return nil;
}
id AXDeferredResponseSentinel(void) {
    if (gAXHost && gAXHost->deferredResponseSentinel)
        return gAXHost->deferredResponseSentinel();
    return nil;
}

id AXBuildUtterance(NSString *text, NSString *speakable, NSString *identifier) {
    AX_FWD(buildUtterance, text, speakable, identifier);
    return nil;
}
id AXBuildUserUtterance(NSString *text) {
    AX_FWD(buildUserUtterance, text);
    return nil;
}
id AXBuildAddViews(NSArray *views, NSString *refId, BOOL scrollToTop) {
    AX_FWD(buildAddViews, views, refId, scrollToTop);
    return nil;
}
id AXBuildRequestCompleted(NSString *refId) {
    AX_FWD(buildRequestCompleted, refId);
    return nil;
}
NSString *AXGenerateAceId(void) {
    if (gAXHost && gAXHost->generateAceId) return gAXHost->generateAceId();
    return nil;
}
id AXCreateSAObject(NSString *className) {
    AX_FWD(createSAObject, className);
    return nil;
}
id AXDeepMutableCopy(id object) {
    AX_FWD(deepMutableCopy, object);
    return nil;
}

AXReplyHandlerToken AXReplyRouterRegister(AXReplyHandlerFn handler, void *context,
                                          NSInteger priority, const char *label) {
    if (gAXHost && gAXHost->registerReplyHandler)
        return gAXHost->registerReplyHandler(handler, context, priority, label);
    return 0;
}
void AXReplyRouterUnregister(AXReplyHandlerToken token) {
    if (gAXHost && gAXHost->unregisterReplyHandler)
        gAXHost->unregisterReplyHandler(token);
}
