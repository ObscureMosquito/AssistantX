#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"

@interface AXThanksIntent : NSObject <AXIntent>
@end

@implementation AXThanksIntent

- (id)responseForText:(NSString *)text refId:(NSString *)refId {
    NSString *lower = [text lowercaseString];

    if ([lower rangeOfString:@"thank"].location == NSNotFound &&
        [lower rangeOfString:@"best"].location  == NSNotFound) {
        return nil;
    }

    return AXSynthAddViewsWithUtterance(@"You're welcome.", refId);
}

@end

const AXPluginInterface *AXPluginMain(const AXHostAPI *host,
                                      uint32_t hostABIVersion)
{
    if ((hostABIVersion >> 16) != AX_PLUGIN_ABI_MAJOR) return NULL;
    AXPluginSDKInit(host);
    AXRegisterIntent([[[AXThanksIntent alloc] init] autorelease]);

    static AXPluginInterface iface;
    iface.structSize  = sizeof(iface);
    iface.abiVersion  = AX_PLUGIN_ABI_VERSION;
    iface.identifier  = "com.skyglow.assistantx.plugin.thanks";
    iface.displayName = "Thanks";
    iface.version     = "1.0";
    return &iface;
}
