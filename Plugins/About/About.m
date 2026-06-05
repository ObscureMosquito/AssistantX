#import <Foundation/Foundation.h>
#import "AssistantXPlugin.h"

static const AXHostAPI *gHost = NULL;

@interface AXAboutPluginIntent : NSObject <AXIntent>
@end

@implementation AXAboutPluginIntent

- (NSInteger)priority { return 5; }

- (id)responseForText:(NSString *)text refId:(NSString *)refId {
#ifdef AXDEMO_FAULT
    [NSException raise:@"AXDemoFault" format:@"intentional fault for isolation test"];
#endif

    NSString *lower = [text lowercaseString];
    BOOL whatYou = [lower rangeOfString:@"what are you"].location  != NSNotFound;
    BOOL whoYou  = [lower rangeOfString:@"who are you"].location   != NSNotFound;
    BOOL tellMe  = [lower rangeOfString:@"tell me about"].location != NSNotFound;
    if (!(whatYou || whoYou || tellMe)) return nil;

    NSString *spoken =
        @"I'm still Siri, but thanks to Assistant-X, now running fully offline "
        @"on this device. Speech recognition uses PocketSphinx with a "
        @"custom language model, and responses are crafted and routed locally "
        @"without ever touching the network. Built by hand by Requis.";
    return gHost->synthAddViewsWithUtterance(spoken, refId);
}

@end

const AXPluginInterface *AXPluginMain(const AXHostAPI *host,
                                      uint32_t hostABIVersion)
{
    if ((hostABIVersion >> 16) != AX_PLUGIN_ABI_MAJOR) {
        return NULL;
    }
    gHost = host;

    host->registerIntent([[[AXAboutPluginIntent alloc] init] autorelease]);
    host->logMessage("about", @"registered About intent via plugin ABI");

    static AXPluginInterface iface;
    iface.structSize  = sizeof(iface);
    iface.abiVersion  = AX_PLUGIN_ABI_VERSION;
    iface.identifier  = "com.skyglow.assistantx.plugin.about";
    iface.displayName = "About";
    iface.version     = "1.0";
    return &iface;
}
