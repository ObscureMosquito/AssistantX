#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"
#import "AXTimerIntent.h"
#import "AXTimerActionIntent.h"

const AXPluginInterface* AXPluginMain(const AXHostAPI* host, uint32_t hostABIVersion)
{
    if ((hostABIVersion >> 16) != AX_PLUGIN_ABI_MAJOR) {
        return NULL;
    }

    AXPluginSDKInit(host);

    AXRegisterIntent([[[AXTimerIntent alloc] init] autorelease]);
    AXRegisterIntent([[[AXTimerActionIntent alloc] init] autorelease]);

    static AXPluginInterface iface;
    iface.structSize = sizeof(iface);
    iface.abiVersion = AX_PLUGIN_ABI_VERSION;
    iface.identifier = "com.skyglow.assistantx.plugin.timer";
    iface.displayName = "Timer";
    iface.version = "1.0";
    return &iface;
}
