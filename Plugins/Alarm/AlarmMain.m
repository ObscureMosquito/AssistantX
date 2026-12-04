#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"
#import "AXAlarmSetIntent.h"
#import "AXAlarmViewIntent.h"
#import "AXAlarmActionIntent.h"

const AXPluginInterface* AXPluginMain(const AXHostAPI* host, uint32_t hostABIVersion)
{
    if ((hostABIVersion >> 16) != AX_PLUGIN_ABI_MAJOR) {
        return NULL;
    }

    AXPluginSDKInit(host);

    AXRegisterIntent([[[AXAlarmSetIntent alloc] init] autorelease]);
    AXRegisterIntent([[[AXAlarmViewIntent alloc] init] autorelease]);
    AXRegisterIntent([[[AXAlarmActionIntent alloc] init] autorelease]);

    static AXPluginInterface iface;
    iface.structSize = sizeof(iface);
    iface.abiVersion = AX_PLUGIN_ABI_VERSION;
    iface.identifier = "com.skyglow.assistantx.plugin.alarm";
    iface.displayName = "Alarm";
    iface.version = "1.0";
    return &iface;
}
