#ifndef ASSISTANTX_ASSISTANTX_PLUGIN_SDK_H
#define ASSISTANTX_ASSISTANTX_PLUGIN_SDK_H

#import "AssistantXPlugin.h"
#import <objc/objc.h>

#ifdef __cplusplus
extern "C" {
#endif

void AXPluginSDKInit(const AXHostAPI* host);

const AXHostAPI* AXPluginHost(void);

void AXRegisterIntent(id intent);
void AXPluginLog(const char* tag, NSString* message);
void AXPluginLogf(const char* tag, NSString* format, ...) NS_FORMAT_FUNCTION(2, 3);
#ifndef DEBUG
#define AXPluginLog(...)                                                                                               \
    do {                                                                                                               \
        if (0)                                                                                                         \
            AXPluginLog(__VA_ARGS__);                                                                                  \
    } while (0)
#define AXPluginLogf(...)                                                                                              \
    do {                                                                                                               \
        if (0)                                                                                                         \
            AXPluginLogf(__VA_ARGS__);                                                                                 \
    } while (0)
#endif

Class AXAceClass(const char* className);
id AXAceMakeObject(const char* className, SEL factorySelector);

id AXSynthSpeechRecognized(NSString* text, NSString* refId);
id AXSynthAddViewsWithUtterance(NSString* text, NSString* refId);
id AXSynthRequestCompleted(NSString* refId);
id AXSynthCloseAssistant(NSString* refId);
id AXSynthResultCallback(NSInteger code, NSArray* commands);
id AXSynthRequestCompletedWithCallbacks(NSString* refId, NSArray* callbacks);
id AXSynthConfirmationResponse(NSString* spokenQuestion, NSString* confirmText, NSString* denyText,
                               NSArray* confirmCommands, NSArray* denyCommands, NSString* refId);

id AXPresentDisambiguation(NSString* prompt, NSArray* titles, NSArray* resolutionTexts, NSString* refId);

id AXPresentObjectDisambiguation(NSString* prompt, NSArray* titles, NSArray* resolutionTexts, NSArray* objects,
                                 NSString* refId);

NSInteger AXLocationAuthorizationStatus(void);
void AXRequestLocation(double timeoutSeconds, void (^completion)(id location, NSInteger status));

AXNetworkReachabilityStatus AXNetworkReachability(void);

void AXPerformNetworkOperation(double timeoutSeconds, AXNetworkStarterBlock starter,
                               AXNetworkCompletionBlock completion);

AXOSVersion AXCurrentOSVersion(void);
BOOL AXRunningOnOrAfterIOS(NSUInteger major, NSUInteger minor, NSUInteger patch);
BOOL AXRunningBeforeIOS(NSUInteger major, NSUInteger minor, NSUInteger patch);

BOOL AXDeviceIsLocked(void);
void AXWhenDeviceUnlocks(double timeoutSeconds, void (^completion)(BOOL unlocked));

NSDictionary* AXAssistantData(void);

NSString* AXPluginLanguage(void);

NSLocale* AXPluginLocale(void);

NSString* AXLocalizedString(NSString* key);

NSString* AXLocalizedSpokenString(NSString* key);

NSString* AXLocalizedPluralString(NSString* key, long long count);

NSString* AXLocalizedList(NSArray* items);

NSString* AXPluginLanguageChoice(NSArray* codes);

NSString* AXRequestShownText(void);
NSString* AXRequestShownSpan(NSString* words);

NSArray* AXSendRequestCommands(NSString* utterance);

id AXBuildButton(NSString* text, NSArray* commands);
id AXBuildTokenButton(NSString* text, NSString* token);

id AXSynthSnippetConfirmation(NSString* spokenQuestion, id snippet, NSString* confirmText, NSString* denyText,
                              NSArray* confirmCommands, NSArray* denyCommands, BOOL destructive, NSString* refId);

void AXSendCommand(id command, double timeout, void (^reply)(id reply));

id AXAceValue(id object, NSString* key);
NSString* AXAceClassName(id object);
BOOL AXReplyFailed(id reply);
NSURL* AXReplyIdentifier(id reply);

id AXAceObject(NSString* className, NSDictionary* properties);

id AXDomainReference(NSString* objectClass, NSURL* identifier);
id AXDomainCreateCommand(id object, NSString* refId);
id AXDomainCommitCommand(id reference, NSString* refId);
id AXDomainRetrieveCommand(NSArray* references, NSString* refId);
id AXDomainDeleteCommand(id reference, NSString* refId);

void AXDomainSave(id object, NSString* refId, void (^done)(NSURL* saved));
void AXDomainExists(NSString* objectClass, NSURL* identifier, NSString* refId, void (^done)(BOOL exists));

BOOL AXTextHasWord(NSString* text, NSString* word);
BOOL AXTextHasPhrase(NSString* text, NSString* phrase);
BOOL AXTextHasAnyPhrase(NSString* text, NSArray* phrases);
NSString* AXTextAfterPhrase(NSString* text, NSString* phrase);

BOOL AXInjectAceObject(id aceObject);
NSString* AXInjectCurrentSpeechRefId(void);

id AXBuildUtterance(NSString* text, NSString* speakable, NSString* identifier);
id AXBuildUserUtterance(NSString* text);
id AXBuildAddViews(NSArray* views, NSString* refId, BOOL scrollToTop);
id AXBuildRequestCompleted(NSString* refId);
NSString* AXGenerateAceId(void);
id AXCreateSAObject(NSString* className);
id AXDeepMutableCopy(id object);

#define AX_COMPANION_WEATHERX @"/Library/MobileSubstrate/DynamicLibraries/WeatherX.dylib"
#define AX_COMPANION_WEATHERX_SOURCE @"cydia://url/https://cydia.saurik.com/api/share#?source=http://cydia.skyglow.es"

BOOL AXCompanionInstalled(NSString* dylibPath);

BOOL AXLoadCompanion(NSString* dylibPath);

id AXSynthAppPunchOutWithURL(NSString* bundleIdentifier, NSString* punchOutUri, NSString* displayName, NSString* refId);

#ifdef __cplusplus
}
#endif

#endif
