#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"

@interface AXGoodbyeIntent : NSObject <AXIntent>
@end

@implementation AXGoodbyeIntent

- (NSInteger)priority { return 10; }

// Host holds the dismiss XPC SpringBoard-side until TTS finishes.
- (BOOL)dismissAfterResponse { return YES; }

- (id)responseForText:(NSString *)text refId:(NSString *)refId {
    NSString *lower = [text lowercaseString];

    BOOL isGoodbye =
        [lower isEqualToString:@"goodbye"] ||
        [lower isEqualToString:@"bye"] ||
        [lower hasSuffix:@" bye"] ||
        [lower hasSuffix:@" goodbye"];
    if (!isGoodbye) return nil;

    return AXSynthAddViewsWithUtterance(@"Goodbye.", refId);
}

@end

const AXPluginInterface *AXPluginMain(const AXHostAPI *host,
                                      uint32_t hostABIVersion)
{
    if ((hostABIVersion >> 16) != AX_PLUGIN_ABI_MAJOR) return NULL;
    AXPluginSDKInit(host);
    AXRegisterIntent([[[AXGoodbyeIntent alloc] init] autorelease]);

    static AXPluginInterface iface;
    iface.structSize  = sizeof(iface);
    iface.abiVersion  = AX_PLUGIN_ABI_VERSION;
    iface.identifier  = "com.skyglow.assistantx.plugin.goodbye";
    iface.displayName = "Goodbye";
    iface.version     = "1.0";
    return &iface;
}
