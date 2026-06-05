#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"

@interface AXGreetingIntent : NSObject <AXIntent>
@end

@implementation AXGreetingIntent

// Reply ends with a question, so reopen the mic for the user's follow-up.
- (BOOL)listenAfterResponse { return YES; }

- (id)responseForText:(NSString *)text refId:(NSString *)refId {
    NSString *lower = [text lowercaseString];

    if (![lower hasPrefix:@"hello"] &&
        ![lower hasPrefix:@"hi"]    &&
        ![lower hasPrefix:@"hey"]) {
        return nil;
    }

    return AXSynthAddViewsWithUtterance(
        @"Hi there. What can I help you with?", refId);
}

@end

const AXPluginInterface *AXPluginMain(const AXHostAPI *host,
                                      uint32_t hostABIVersion)
{
    if ((hostABIVersion >> 16) != AX_PLUGIN_ABI_MAJOR) return NULL;
    AXPluginSDKInit(host);
    AXRegisterIntent([[[AXGreetingIntent alloc] init] autorelease]);

    static AXPluginInterface iface;
    iface.structSize  = sizeof(iface);
    iface.abiVersion  = AX_PLUGIN_ABI_VERSION;
    iface.identifier  = "com.skyglow.assistantx.plugin.greeting";
    iface.displayName = "Greeting";
    iface.version     = "1.0";
    return &iface;
}
