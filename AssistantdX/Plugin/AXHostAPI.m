#import "AXHostAPI.h"
#import "AXLog.h"
#import "../Core/AXIntentRegistry.h"
#import "../Core/AXAceSynth.h"
#import "../Core/AXInject.h"
#import "../Core/AXResponseBuilder.h"
#import "../Core/AXLocation.h"
#import "../Core/AXNetwork.h"
#import "../Core/AXPlatform.h"
#import "../Core/AXDeviceState.h"
#import "../Server/AXServer.h"
#import "AXPluginStrings.h"

static void AXHostRegisterIntent(id intent)
{
    [[AXIntentRegistry sharedRegistry] registerIntent:intent];
}

static void AXHostLogMessage(const char* tag, NSString* message)
{
    AXLogWrite(@"[plugin:%s] %@", tag ? tag : "?", message ?: @"(nil)");
}

static id AXHostBuildUtterance(NSString* text, NSString* speakable, NSString* identifier)
{
    return [AXResponseBuilder buildUtteranceWithText:text speakable:speakable identifier:identifier];
}
static id AXHostBuildUserUtterance(NSString* text)
{
    return [AXResponseBuilder buildUserUtteranceWithText:text];
}
static id AXHostBuildAddViews(NSArray* views, NSString* refId, BOOL scrollToTop)
{
    return [AXResponseBuilder buildAddViewsCommandWithViews:views refId:refId scrollToTop:scrollToTop];
}
static id AXHostBuildRequestCompleted(NSString* refId)
{
    return [AXResponseBuilder buildRequestCompletedWithRefId:refId];
}
static NSString* AXHostGenerateAceId(void)
{
    return [AXResponseBuilder generateAceId];
}
static id AXHostCreateSAObject(NSString* className)
{
    return [AXResponseBuilder createSAObject:className];
}
static id AXHostDeepMutableCopy(id object)
{
    return [AXResponseBuilder deepMutableCopy:object];
}
static NSInteger AXHostLocationAuthorization(void)
{
    return (NSInteger)AXLocationAuthorization();
}
static void AXHostRequestLocation(double timeout, void (^completion)(id, NSInteger))
{
    if (!completion) {
        return;
    }

    AXLocationRequest(timeout, ^(CLLocation* loc, AXLocationStatus st) {
        completion(loc, (NSInteger)st);
    });
}
static AXNetworkReachabilityStatus AXHostNetworkReachability(void)
{
    return (AXNetworkReachabilityStatus)AXCoreNetworkReachabilityStatus();
}
static void AXHostPerformNetworkOperation(double timeout, AXNetworkStarterBlock starter,
                                          AXNetworkCompletionBlock completion)
{
    AXCorePerformNetworkOperation(timeout, starter, ^(id result, id error, AXCoreNetworkResult status) {
        if (completion) {
            completion(result, error, (AXNetworkOperationResult)status);
        }
    });
}
static AXOSVersion AXHostCurrentOSVersion(void)
{
    return AXPlatformVersion();
}
static BOOL AXHostDeviceIsLocked(void)
{
    return AXDeviceStateIsLocked();
}
static void AXHostWhenDeviceUnlocks(double timeout, void (^completion)(BOOL))
{
    AXDeviceStateWhenUnlocked(timeout, completion);
}
static NSDictionary* AXHostAssistantData(void)
{
    return AXServerAssistantData();
}

const AXHostAPI* AXHostAPIShared(void)
{
    static AXHostAPI api;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        memset(&api, 0, sizeof(api));

        api.structSize = (uint32_t)sizeof(AXHostAPI);
        api.abiVersion = AX_PLUGIN_ABI_VERSION;

        api.registerIntent = AXHostRegisterIntent;

        api.synthAddViewsWithUtterance = AXSynthAddViewsWithUtterance;
        api.synthSpeechRecognized = AXSynthSpeechRecognized;
        api.synthRequestCompleted = AXSynthRequestCompleted;
        api.synthCloseAssistant = AXSynthCloseAssistant;
        api.synthResultCallback = AXSynthResultCallback;
        api.synthRequestCompletedWithCallbacks = AXSynthRequestCompletedWithCallbacks;
        api.synthConfirmationResponse = AXSynthConfirmationResponse;
        api.aceMakeObject = AXAceMakeObject;

        api.injectAceObject = AXInjectAceObject;
        api.currentSpeechRefId = AXInjectCurrentSpeechRefId;
        api.deferredResponseSentinel = AXDeferredResponseSentinel;

        api.logMessage = AXHostLogMessage;

        api.aceClass = AXAceClass;
        api.buildUtterance = AXHostBuildUtterance;
        api.buildUserUtterance = AXHostBuildUserUtterance;
        api.buildAddViews = AXHostBuildAddViews;
        api.buildRequestCompleted = AXHostBuildRequestCompleted;
        api.generateAceId = AXHostGenerateAceId;
        api.createSAObject = AXHostCreateSAObject;
        api.deepMutableCopy = AXHostDeepMutableCopy;
        api.presentDisambiguation = AXSynthDisambiguation;

        api.locationAuthorization = AXHostLocationAuthorization;
        api.requestLocation = AXHostRequestLocation;

        api.networkReachability = AXHostNetworkReachability;
        api.performNetworkOperation = AXHostPerformNetworkOperation;

        api.presentObjectDisambiguation = AXSynthObjectDisambiguation;

        api.currentOSVersion = AXHostCurrentOSVersion;

        api.deviceIsLocked = AXHostDeviceIsLocked;
        api.whenDeviceUnlocks = AXHostWhenDeviceUnlocks;

        api.assistantData = AXHostAssistantData;

        api.language = AXServerLanguage;
        api.localizedString = AXPluginStringsLookup;
        api.localizedPluralString = AXPluginStringsPluralLookup;
        api.localizedList = AXPluginStringsList;
        api.languageChoice = AXPluginStringsLanguageChoice;

        api.shownText = AXInjectShownText;
        api.synthSendRequest = AXSynthSendStartRequest;
        api.synthButton = AXSynthButton;
        api.synthSnippetConfirmation = AXSynthSnippetConfirmation;
        api.sendCommand = AXServerSendCommand;
        api.aceValue = AXAceValue;
        api.aceClassName = AXAceClassName;
    });
    return &api;
}
