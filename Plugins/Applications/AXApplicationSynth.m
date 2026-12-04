#import "AXApplicationSynth.h"
#import "AXApplicationCatalog.h"
#import "AssistantXPluginSDK.h"

#define AX_LOG(...) AXPluginLogf("Applications", __VA_ARGS__)

static NSString* const AXApplicationResolutionPrefix = @"assistantx launch app ";

id AXSynthApplicationLaunch(NSString* bundleIdentifier, NSString* refId)
{
    if (bundleIdentifier.length == 0 || refId.length == 0) {
        return nil;
    }

    id command = AXAceMakeObject("SAAppsLaunchApp", @selector(launchApp));
    if (!command) {
        return nil;
    }

    @try {
        [command setValue:refId forKey:@"refId"];
        [command setValue:bundleIdentifier forKey:@"launchId"];
    } @catch (NSException* exception) {
        AX_LOG(@"SAAppsLaunchApp KVC failed: %@", exception.reason);
        return nil;
    }
    return command;
}

id AXSynthApplicationPunchOut(NSString* bundleIdentifier, NSString* displayName, NSString* refId)
{
    if (bundleIdentifier.length == 0 || refId.length == 0) {
        return nil;
    }

    id command = AXAceMakeObject("SAUIAppPunchOut", @selector(appPunchOut));
    if (!command) {
        return nil;
    }

    @try {
        [command setValue:refId forKey:@"refId"];
        [command setValue:bundleIdentifier forKey:@"bundleId"];
        if (displayName.length > 0) {
            [command setValue:displayName forKey:@"appDisplayName"];
        }

        [command setValue:@YES forKey:@"appAvailableInStorefront"];
        if ([command respondsToSelector:@selector(setAceId:)]) {
            [command setValue:AXGenerateAceId() forKey:@"aceId"];
        }
    } @catch (NSException* exception) {
        AX_LOG(@"SAUIAppPunchOut KVC failed: %@", exception.reason);
        return nil;
    }
    return command;
}

id AXSynthApplicationInfo(NSDictionary* application)
{
    NSString* bundleIdentifier = application[AXApplicationBundleIdentifierKey];
    NSString* displayName = application[AXApplicationDisplayNameKey];
    if (bundleIdentifier.length == 0 || displayName.length == 0) {
        return nil;
    }

    id appInfo = AXAceMakeObject("SAAppInfo", @selector(appInfo));
    if (!appInfo) {
        return nil;
    }

    @try {
        [appInfo setValue:bundleIdentifier forKey:@"appId"];
        [appInfo setValue:displayName forKey:@"appName"];
        [appInfo setValue:displayName forKey:@"displayAppName"];
    } @catch (NSException* exception) {
        AX_LOG(@"SAAppInfo KVC failed: %@", exception.reason);
        return nil;
    }
    return appInfo;
}

id AXBuildApplicationDisambiguation(NSArray* applications, NSString* refId)
{
    if (applications.count == 0) {
        return nil;
    }

    NSMutableArray* titles = [NSMutableArray array];
    NSMutableArray* resolutions = [NSMutableArray array];
    NSMutableArray* objects = [NSMutableArray array];
    for (NSDictionary* application in applications) {
        NSString* bundleIdentifier = application[AXApplicationBundleIdentifierKey];
        NSString* displayName = application[AXApplicationDisplayNameKey];
        if (bundleIdentifier.length == 0 || displayName.length == 0) {
            continue;
        }

        [titles addObject:displayName];
        [resolutions addObject:[AXApplicationResolutionPrefix stringByAppendingString:bundleIdentifier]];
        id appInfo = AXSynthApplicationInfo(application);
        [objects addObject:appInfo ?: [NSNull null]];
    }
    if (titles.count == 0) {
        return nil;
    }

    NSString* prompt = AXLocalizedString(@"find.which");
    id result = AXPresentObjectDisambiguation(prompt, titles, resolutions, objects, refId);
    if (!result) {
        result = AXPresentDisambiguation(prompt, titles, resolutions, refId);
    }

    return result;
}

NSString* AXApplicationBundleIdentifierFromResolution(NSString* text)
{
    if (![text hasPrefix:AXApplicationResolutionPrefix]) {
        return nil;
    }

    NSString* bundleIdentifier = [text substringFromIndex:AXApplicationResolutionPrefix.length];
    bundleIdentifier =
        [bundleIdentifier stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return bundleIdentifier.length ? bundleIdentifier : nil;
}
