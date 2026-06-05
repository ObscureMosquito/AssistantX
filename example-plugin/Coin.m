#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"

@interface CoinIntent : NSObject <AXIntent>
@end

@implementation CoinIntent

- (id)responseForText:(NSString *)text refId:(NSString *)refId {
    NSString *lower = [text lowercaseString];
    if ([lower rangeOfString:@"coin"].location == NSNotFound &&
        [lower rangeOfString:@"heads or tails"].location == NSNotFound) {
        return nil;
    }
    NSString *side = (arc4random() & 1) ? @"Heads." : @"Tails.";
    return AXSynthAddViewsWithUtterance(side, refId);
}

@end

const AXPluginInterface *AXPluginMain(const AXHostAPI *host,
                                      uint32_t hostABIVersion)
{
    if ((hostABIVersion >> 16) != AX_PLUGIN_ABI_MAJOR) return NULL;
    AXPluginSDKInit(host);
    AXRegisterIntent([[[CoinIntent alloc] init] autorelease]);

    static AXPluginInterface iface;
    iface.structSize  = sizeof(iface);
    iface.abiVersion  = AX_PLUGIN_ABI_VERSION;
    iface.identifier  = "com.example.assistantx.plugin.coin";
    iface.displayName = "Coin Flip";
    iface.version     = "1.0";
    return &iface;
}
