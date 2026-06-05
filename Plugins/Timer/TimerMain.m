#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"
#import "AXTimerIntent.h"
#import "AXTimerCheckIntent.h"
#import "AXTimerCancelIntent.h"
#import "AXTimerPauseIntent.h"
#import "AXTimerResumeIntent.h"
#import "AXTimerReplyHandlers.h"

const AXPluginInterface *AXPluginMain(const AXHostAPI *host,
                                      uint32_t hostABIVersion)
{
    if ((hostABIVersion >> 16) != AX_PLUGIN_ABI_MAJOR) return NULL;
    if ((hostABIVersion & 0xFFFF) < 1) return NULL;

    AXPluginSDKInit(host);

    AXRegisterIntent([[[AXTimerIntent       alloc] init] autorelease]);
    AXRegisterIntent([[[AXTimerCheckIntent  alloc] init] autorelease]);
    AXRegisterIntent([[[AXTimerCancelIntent alloc] init] autorelease]);
    AXRegisterIntent([[[AXTimerPauseIntent  alloc] init] autorelease]);
    AXRegisterIntent([[[AXTimerResumeIntent alloc] init] autorelease]);

    AXTimerInstallReplyHandlers();

    static AXPluginInterface iface;
    iface.structSize  = sizeof(iface);
    iface.abiVersion  = AX_PLUGIN_ABI_VERSION;
    iface.identifier  = "com.skyglow.assistantx.plugin.timer";
    iface.displayName = "Timer";
    iface.version     = "1.0";
    return &iface;
}
