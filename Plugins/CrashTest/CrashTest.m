// CrashTest.asxplugin

#import <Foundation/Foundation.h>
#import "AssistantXPluginSDK.h"

#define AX_LOADFLAG @"/var/mobile/Library/Caches/AssistantX/crashtest_load"

static void AXCrashHard(void) { *(volatile int *)0 = 0x1234; }   // SIGSEGV

@interface CrashTestIntent : NSObject <AXIntent>
@end

@implementation CrashTestIntent

- (id)responseForText:(NSString *)text refId:(NSString *)refId {
    NSString *lower = [text lowercaseString];
    if ([lower rangeOfString:@"crash"].location == NSNotFound) return nil;

    if ([lower rangeOfString:@"load"].location != NSNotFound) {
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath:[AX_LOADFLAG stringByDeletingLastPathComponent]
            withIntermediateDirectories:YES attributes:nil error:NULL];
        [@"1" writeToFile:AX_LOADFLAG atomically:YES
                 encoding:NSUTF8StringEncoding error:NULL];
        return AXSynthAddViewsWithUtterance(
            @"Load crash armed. I'll crash on the next launch.", refId);
    }

    AXCrashHard();
    return nil;
}

@end

const AXPluginInterface *AXPluginMain(const AXHostAPI *host,
                                      uint32_t hostABIVersion)
{
    if ((hostABIVersion >> 16) != AX_PLUGIN_ABI_MAJOR) return NULL;

    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:AX_LOADFLAG]) {
        [fm removeItemAtPath:AX_LOADFLAG error:NULL];
        AXCrashHard();
    }

    AXPluginSDKInit(host);
    AXRegisterIntent([[[CrashTestIntent alloc] init] autorelease]);

    static AXPluginInterface iface;
    iface.structSize  = sizeof(iface);
    iface.abiVersion  = AX_PLUGIN_ABI_VERSION;
    iface.identifier  = "com.example.assistantx.plugin.crashtest";
    iface.displayName = "Crash Test";
    iface.version     = "1.0";
    return &iface;
}
