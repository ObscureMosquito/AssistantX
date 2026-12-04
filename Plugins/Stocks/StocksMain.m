#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"
#import "AXStocksIntent.h"

const AXPluginInterface* AXPluginMain(const AXHostAPI* host, uint32_t hostABIVersion)
{
    if ((hostABIVersion >> 16) != AX_PLUGIN_ABI_MAJOR) {
        return NULL;
    }

    AXPluginSDKInit(host);
    AXLoadCompanion(AX_COMPANION_WEATHERX);
    AXRegisterIntent([[[AXStocksIntent alloc] init] autorelease]);

    static AXPluginInterface iface;
    iface.structSize = sizeof(iface);
    iface.abiVersion = AX_PLUGIN_ABI_VERSION;
    iface.identifier = "com.skyglow.assistantx.plugin.stocks";
    iface.displayName = "Stocks";
    iface.version = "1.0";
    return &iface;
}
