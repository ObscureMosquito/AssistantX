#ifndef ASSISTANTX_ASSISTANTX_PLUGIN_SDK_H
#define ASSISTANTX_ASSISTANTX_PLUGIN_SDK_H

/**
 * Optional convenience shim for plugin authors. Compile
 * AssistantXPluginSDK.m into your plugin to call the host API by plain C
 * names (AXAceMakeObject, ...) instead of threading `host->` everywhere;
 * each name is a thin forwarder to the vtable handed to AXPluginMain.
 * Using it is optional -- a plugin may call host-> directly.
 */

#import "AssistantXPlugin.h"
#import <objc/objc.h>

#ifdef __cplusplus
extern "C" {
#endif

/** Wire the shim to the host vtable. Call once from AXPluginMain first. */
void AXPluginSDKInit(const AXHostAPI *host);

/** The live host pointer, for fields the forwarders don't cover. NULL
 *  until AXPluginSDKInit runs. */
const AXHostAPI *AXPluginHost(void);

void AXRegisterIntent(id /*<AXIntent>*/ intent);
void AXPluginLog(const char *tag, NSString *message);

Class AXAceClass(const char *className);
id    AXAceMakeObject(const char *className, SEL factorySelector);

id AXSynthSpeechRecognized(NSString *text, NSString *refId);
id AXSynthAddViewsWithUtterance(NSString *text, NSString *refId);
id AXSynthRequestCompleted(NSString *refId);
id AXSynthCloseAssistant(NSString *refId);
id AXSynthResultCallback(NSInteger code, NSArray *commands);
id AXSynthRequestCompletedWithCallbacks(NSString *refId, NSArray *callbacks);
id AXSynthConfirmationResponse(NSString *spokenQuestion,
                               NSString *confirmText,
                               NSString *denyText,
                               NSArray *confirmCommands,
                               NSArray *denyCommands,
                               NSString *refId);

void      AXMarkRequestOutstanding(NSString *refId);
BOOL      AXInjectAceObject(id aceObject);
NSString *AXInjectCurrentSpeechRefId(void);
// AXDeferredResponseSentinel() is declared in AXIntent.h; the shim
// forwards it so plugins get the host's singleton for the pointer compare.

/** Generic builders (ABI minor 1). AXBuild* names drop into moved synth
 *  code with a one-line call-site swap. */
id        AXBuildUtterance(NSString *text, NSString *speakable,
                           NSString *identifier);
id        AXBuildUserUtterance(NSString *text);
id        AXBuildAddViews(NSArray *views, NSString *refId, BOOL scrollToTop);
id        AXBuildRequestCompleted(NSString *refId);
NSString *AXGenerateAceId(void);
id        AXCreateSAObject(NSString *className);
id        AXDeepMutableCopy(id object);

// AXReplyRouterRegister / AXReplyRouterUnregister are declared in
// AXReplyRouter.h; the shim forwards them too.

#ifdef __cplusplus
}
#endif

#endif /* ASSISTANTX_ASSISTANTX_PLUGIN_SDK_H */
