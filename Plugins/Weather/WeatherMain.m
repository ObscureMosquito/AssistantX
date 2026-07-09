#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import "AssistantXPluginSDK.h"
#import "AXWeatherIntent.h"

// assistantd doesn't link Weather.framework; load it so the City /
// WeatherPreferences classes resolve at runtime.
static void AXLoadWeatherFramework(void) {
    if (objc_getClass("WeatherPreferences")) return;
    const char *path =
        "/System/Library/PrivateFrameworks/Weather.framework/Weather";
    if (!dlopen(path, RTLD_LAZY | RTLD_GLOBAL)) {
        NSLog(@"[AX/Weather] dlopen Weather.framework failed: %s", dlerror());
    }
}

const AXPluginInterface *AXPluginMain(const AXHostAPI *host,
                                      uint32_t hostABIVersion)
{
    if ((hostABIVersion >> 16) != AX_PLUGIN_ABI_MAJOR) return NULL;
    if ((hostABIVersion & 0xFFFF) < 1) return NULL;   // needs the AXBuild* API

    AXPluginSDKInit(host);
    AXLoadWeatherFramework();
    AXRegisterIntent([[[AXWeatherIntent alloc] init] autorelease]);

    static AXPluginInterface iface;
    iface.structSize  = sizeof(iface);
    iface.abiVersion  = AX_PLUGIN_ABI_VERSION;
    iface.identifier  = "com.skyglow.assistantx.plugin.weather";
    iface.displayName = "Weather";
    iface.version     = "1.0";
    return &iface;
}
