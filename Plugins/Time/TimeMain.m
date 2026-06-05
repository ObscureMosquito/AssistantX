#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"
#import "AXTimeIntent.h"

const AXPluginInterface *AXPluginMain(const AXHostAPI *host,
                                      uint32_t hostABIVersion)
{
    if ((hostABIVersion >> 16) != AX_PLUGIN_ABI_MAJOR) return NULL;
    if ((hostABIVersion & 0xFFFF) < 1) return NULL;

    AXPluginSDKInit(host);
    AXRegisterIntent([[[AXTimeIntent alloc] init] autorelease]);

    static AXPluginInterface iface;
    iface.structSize  = sizeof(iface);
    iface.abiVersion  = AX_PLUGIN_ABI_VERSION;
    iface.identifier  = "com.skyglow.assistantx.plugin.time";
    iface.displayName = "Time & Date";
    iface.version     = "1.0";
    return &iface;
}
