#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"

@interface CoinToss : NSObject
@end
@implementation CoinToss
@end

@interface CoinEnglish : NSObject <AXParser>
@end

@implementation CoinEnglish
- (id)requestForText:(NSString*)text
{
    if (AXTextHasWord(text, @"coin") || AXTextHasPhrase(text, @"heads or tails")) {
        return [[[CoinToss alloc] init] autorelease];
    }

    return nil;
}
@end

@interface CoinIntent : NSObject <AXLocalizedIntent>
@end

@implementation CoinIntent

- (NSDictionary*)parsers
{
    return @{@"en" : [[[CoinEnglish alloc] init] autorelease]};
}

- (id)responseForRequest:(id)request refId:(NSString*)refId
{
    NSString* side = AXLocalizedString((arc4random() & 1) ? @"heads" : @"tails");
    return AXSynthAddViewsWithUtterance(side, refId);
}

@end

const AXPluginInterface* AXPluginMain(const AXHostAPI* host, uint32_t hostABIVersion)
{
    if ((hostABIVersion >> 16) != AX_PLUGIN_ABI_MAJOR) {
        return NULL;
    }

    AXPluginSDKInit(host);
    AXRegisterIntent([[[CoinIntent alloc] init] autorelease]);

    static AXPluginInterface iface;
    iface.structSize = sizeof(iface);
    iface.abiVersion = AX_PLUGIN_ABI_VERSION;
    iface.identifier = "com.example.assistantx.plugin.coin";
    iface.displayName = "Coin Flip";
    iface.version = "1.0";
    return &iface;
}
