#ifndef ASSISTANTX_ASSISTANTX_PLUGIN_H
#define ASSISTANTX_ASSISTANTX_PLUGIN_H

/**
 * AXPluginMain is the single exported symbol crossing the host/plugin
 * boundary. The host calls it (only after the user enables the plugin)
 * with its host vtable and ABI version. Contract: return NULL if the
 * host's ABI is too old; otherwise stash `host`, register your intents
 * and/or reply handlers, and return a static AXPluginInterface. Later
 * calls into plugin code are @try/@catch-guarded, but a hard crash
 * still takes the daemon down -- write defensively.
 */

#import <Foundation/Foundation.h>
#import <objc/objc.h>
#import "AXIntent.h"        // @protocol AXIntent + AXDeferredResponseSentinel
#import "AXReplyRouter.h"   // AXReplyHandlerFn + AXReplyHandlerToken

#ifdef __cplusplus
extern "C" {
#endif

/** ABI version: same MAJOR (high 16 bits) is compatible; MINOR (low 16
 *  bits) bumps are append-only and back-compatible. Bump on every ABI change. */
#define AX_PLUGIN_ABI_MAJOR  1u
#define AX_PLUGIN_ABI_MINOR  1u
#define AX_PLUGIN_ABI_VERSION  ((AX_PLUGIN_ABI_MAJOR << 16) | AX_PLUGIN_ABI_MINOR)

/** Host API vtable, handed to every plugin. Read-only; gate on
 *  `abiVersion`/`structSize` and only call fields your ABI guarantees. */
typedef struct AXHostAPI {
    uint32_t structSize;    // sizeof(AXHostAPI) as the host built it
    uint32_t abiVersion;    // AX_PLUGIN_ABI_VERSION the host implements

    void (*registerIntent)(id /*<AXIntent>*/ intent);

    AXReplyHandlerToken (*registerReplyHandler)(AXReplyHandlerFn handler,
                                                void *context,
                                                NSInteger priority,
                                                const char *label);
    void (*unregisterReplyHandler)(AXReplyHandlerToken token);

    // Response synthesis; return autoreleased AceObjects (or nil).
    id (*synthAddViewsWithUtterance)(NSString *text, NSString *refId);
    id (*synthSpeechRecognized)(NSString *text, NSString *refId);
    id (*synthRequestCompleted)(NSString *refId);
    id (*synthCloseAssistant)(NSString *refId);
    id (*synthResultCallback)(NSInteger code, NSArray *commands);
    id (*synthRequestCompletedWithCallbacks)(NSString *refId,
                                             NSArray *callbacks);
    // Confirmation prompt + arms the verbal yes/no resolver.
    id (*synthConfirmationResponse)(NSString *spokenQuestion,
                                    NSString *confirmText,
                                    NSString *denyText,
                                    NSArray *confirmCommands,
                                    NSArray *denyCommands,
                                    NSString *refId);
    // Generic Ace object: prefers `factorySelector` (NULL for alloc/init).
    id (*aceMakeObject)(const char *className, SEL factorySelector);

    void      (*markRequestOutstanding)(NSString *refId);
    BOOL      (*injectAceObject)(id aceObject);
    NSString *(*currentSpeechRefId)(void);
    // "Matched but answering asynchronously" sentinel for -responseForText:refId:.
    id        (*deferredResponseSentinel)(void);

    // Routed to the daemon log with a "[plugin:<tag>]" prefix.
    void (*logMessage)(const char *tag, NSString *message);

    // ABI minor 1: generic SAObject builders. NULL when built against
    // minor 0; check abiVersion's low 16 bits >= 1 before calling.
    Class     (*aceClass)(const char *className);
    id        (*buildUtterance)(NSString *text, NSString *speakable,
                                NSString *identifier);
    id        (*buildUserUtterance)(NSString *text);
    id        (*buildAddViews)(NSArray *views, NSString *refId, BOOL scrollToTop);
    id        (*buildRequestCompleted)(NSString *refId);
    NSString *(*generateAceId)(void);
    id        (*createSAObject)(NSString *className);
    id        (*deepMutableCopy)(id object);

    // Reserved for ABI growth; zero-filled, NULL to older-MINOR plugins.
    void *reserved[8];
} AXHostAPI;

/** Plugin self-description, returned (as a stable pointer) by AXPluginMain;
 *  used for logging, the prefs listing, and the ABI compatibility check. */
typedef struct AXPluginInterface {
    uint32_t    structSize;     // sizeof(AXPluginInterface) as you built it
    uint32_t    abiVersion;     // AX_PLUGIN_ABI_VERSION you built against
    const char *identifier;     // reverse-DNS; must match Info.plist AXBundleIdentifier
    const char *displayName;    // human-readable, for logs + prefs
    const char *version;        // your plugin's own version string
    void       *reserved[8];    // future: capability flags, lifecycle hooks
} AXPluginInterface;

/** The single exported entry point (see the contract above). */
const AXPluginInterface *AXPluginMain(const AXHostAPI *host,
                                      uint32_t hostABIVersion);

/** Matching function-pointer type, for the host's dlsym() cast. */
typedef const AXPluginInterface *(*AXPluginMainFn)(const AXHostAPI *host,
                                                   uint32_t hostABIVersion);

#ifdef __cplusplus
}
#endif

#endif /* ASSISTANTX_ASSISTANTX_PLUGIN_H */
