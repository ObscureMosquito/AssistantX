#ifndef ASSISTANTX_ASSISTANTX_PLUGIN_H
#define ASSISTANTX_ASSISTANTX_PLUGIN_H

#import <Foundation/Foundation.h>
#import <objc/objc.h>
#import "AXVersion.h"
#import "AXIntent.h"

#ifdef __cplusplus
extern "C" {
#endif

// Same major version is compatible, a new minor only appends fields
#define AX_PLUGIN_ABI_MAJOR 1u
#define AX_PLUGIN_ABI_MINOR 0u
#define AX_PLUGIN_ABI_VERSION ((AX_PLUGIN_ABI_MAJOR << 16) | AX_PLUGIN_ABI_MINOR)

typedef NS_ENUM(NSInteger, AXNetworkReachabilityStatus) {
    AXNetworkReachabilityUnknown = 0,
    AXNetworkReachabilityUnavailable = 1,
    AXNetworkReachabilityAvailable = 2,
};
typedef NS_ENUM(NSInteger, AXNetworkOperationResult) {
    AXNetworkOperationSucceeded = 0,
    AXNetworkOperationUnavailable = 1,
    AXNetworkOperationTimedOut = 2,
    AXNetworkOperationFailed = 3,
};
typedef void (^AXNetworkFinishBlock)(id result, id error);
typedef void (^AXNetworkStarterBlock)(AXNetworkFinishBlock finish);
typedef void (^AXNetworkCompletionBlock)(id result, id error, AXNetworkOperationResult status);

typedef struct AXHostAPI
{
    uint32_t structSize;
    uint32_t abiVersion;

    void (*registerIntent)(id intent);

    id (*synthAddViewsWithUtterance)(NSString* text, NSString* refId);
    id (*synthSpeechRecognized)(NSString* text, NSString* refId);
    id (*synthRequestCompleted)(NSString* refId);
    id (*synthCloseAssistant)(NSString* refId);
    id (*synthResultCallback)(NSInteger code, NSArray* commands);
    id (*synthRequestCompletedWithCallbacks)(NSString* refId, NSArray* callbacks);
    id (*synthConfirmationResponse)(NSString* spokenQuestion, NSString* confirmText, NSString* denyText,
                                    NSArray* confirmCommands, NSArray* denyCommands, NSString* refId);
    id (*aceMakeObject)(const char* className, SEL factorySelector);

    BOOL (*injectAceObject)(id aceObject);
    NSString* (*currentSpeechRefId)(void);
    id (*deferredResponseSentinel)(void);

    void (*logMessage)(const char* tag, NSString* message);

    Class (*aceClass)(const char* className);
    id (*buildUtterance)(NSString* text, NSString* speakable, NSString* identifier);
    id (*buildUserUtterance)(NSString* text);
    id (*buildAddViews)(NSArray* views, NSString* refId, BOOL scrollToTop);
    id (*buildRequestCompleted)(NSString* refId);
    NSString* (*generateAceId)(void);
    id (*createSAObject)(NSString* className);
    id (*deepMutableCopy)(id object);
    id (*presentDisambiguation)(NSString* prompt, NSArray* titles, NSArray* resolutionTexts, NSString* refId);

    NSInteger (*locationAuthorization)(void);
    void (*requestLocation)(double timeoutSeconds, void (^completion)(id location, NSInteger status));

    AXNetworkReachabilityStatus (*networkReachability)(void);
    void (*performNetworkOperation)(double timeoutSeconds, AXNetworkStarterBlock starter,
                                    AXNetworkCompletionBlock completion);

    id (*presentObjectDisambiguation)(NSString* prompt, NSArray* titles, NSArray* resolutionTexts, NSArray* objects,
                                      NSString* refId);

    AXOSVersion (*currentOSVersion)(void);

    BOOL (*deviceIsLocked)(void);
    void (*whenDeviceUnlocks)(double timeoutSeconds, void (^completion)(BOOL unlocked));

    NSDictionary* (*assistantData)(void);

    NSString* (*language)(void);
    NSString* (*localizedString)(NSString* bundlePath, NSString* key);
    NSString* (*localizedPluralString)(NSString* bundlePath, NSString* key, long long count);
    NSString* (*localizedList)(NSArray* items);
    NSString* (*languageChoice)(NSArray* codes);

    NSString* (*shownText)(void);

    NSArray* (*synthSendRequest)(NSString* utterance);
    id (*synthButton)(NSString* text, NSArray* commands);
    id (*synthSnippetConfirmation)(NSString* spokenQuestion, id snippet, NSString* confirmText, NSString* denyText,
                                   NSArray* confirmCommands, NSArray* denyCommands, BOOL destructive, NSString* refId);

    void (*sendCommand)(id command, double timeout, void (^reply)(id reply));
    id (*aceValue)(id object, NSString* key);
    NSString* (*aceClassName)(id object);

    void* reserved[1];
} AXHostAPI;

typedef struct AXPluginInterface
{
    uint32_t structSize;
    uint32_t abiVersion;
    const char* identifier;
    const char* displayName;
    const char* version;
    void* reserved[8];
} AXPluginInterface;

const AXPluginInterface* AXPluginMain(const AXHostAPI* host, uint32_t hostABIVersion);

typedef const AXPluginInterface* (*AXPluginMainFn)(const AXHostAPI* host, uint32_t hostABIVersion);

#ifdef __cplusplus
}
#endif

#endif
