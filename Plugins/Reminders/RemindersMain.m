#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"
#import "AXReminderIntent.h"

const AXPluginInterface* AXPluginMain(const AXHostAPI* host, uint32_t hostABIVersion)
{
    if ((hostABIVersion >> 16) != AX_PLUGIN_ABI_MAJOR) {
        return NULL;
    }

    AXPluginSDKInit(host);
    AXRegisterIntent([[[AXReminderIntent alloc] init] autorelease]);

    static AXPluginInterface iface;
    iface.structSize = sizeof(iface);
    iface.abiVersion = AX_PLUGIN_ABI_VERSION;
    iface.identifier = "com.skyglow.assistantx.plugin.reminders";
    iface.displayName = "Reminders";
    iface.version = "1.0";
    return &iface;
}
