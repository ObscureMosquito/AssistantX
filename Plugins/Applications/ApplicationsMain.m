#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"
#import "AXApplicationIntent.h"

const AXPluginInterface* AXPluginMain(const AXHostAPI* host, uint32_t hostABIVersion)
{
    if ((hostABIVersion >> 16) != AX_PLUGIN_ABI_MAJOR) {
        return NULL;
    }

    AXPluginSDKInit(host);
    AXRegisterIntent([[[AXApplicationIntent alloc] init] autorelease]);

    static AXPluginInterface interface;
    interface.structSize = sizeof(interface);
    interface.abiVersion = AX_PLUGIN_ABI_VERSION;
    interface.identifier = "com.skyglow.assistantx.plugin.applications";
    interface.displayName = "Applications";
    interface.version = "1.0";
    return &interface;
}
