#import "AXCrashGuard.h"
#import <notify.h>

#define AX_LOG(...) NSLog(@"[AX/CrashGuard] " __VA_ARGS__)
#define AX_INFLIGHT @"/var/mobile/Library/Caches/AssistantX/inflight"
#define AX_PREFS    @"/var/mobile/Library/Preferences/com.skyglow.assistantx.plist"
#define AX_STATE_NOTE "com.skyglow.assistantx.statechanged"

@implementation AXCrashGuard

+ (NSMutableDictionary *)prefs {
    NSMutableDictionary *p =
        [[[NSDictionary dictionaryWithContentsOfFile:AX_PREFS] mutableCopy] autorelease];
    return p ?: [NSMutableDictionary dictionary];
}

+ (void)markCrashed:(NSString *)pluginID kind:(NSString *)kind {
    if (pluginID.length == 0) return;
    NSMutableDictionary *p = [self prefs];
    NSMutableDictionary *crashed = [[p[@"PluginsCrashed"] mutableCopy] autorelease]
                                ?: [NSMutableDictionary dictionary];
    crashed[pluginID] = kind;
    p[@"PluginsCrashed"] = crashed;
    [p writeToFile:AX_PREFS atomically:YES];
    notify_post(AX_STATE_NOTE);
    AX_LOG(@"marked %@ crashed (%@)", pluginID, kind);
}

+ (void)clearCrash:(NSString *)pluginID {
    if (pluginID.length == 0) return;
    NSMutableDictionary *p = [self prefs];
    NSMutableDictionary *crashed = [[p[@"PluginsCrashed"] mutableCopy] autorelease];
    if (!crashed[pluginID]) return;
    [crashed removeObjectForKey:pluginID];
    p[@"PluginsCrashed"] = crashed;
    [p writeToFile:AX_PREFS atomically:YES];
}

+ (BOOL)isCrashed:(NSString *)pluginID {
    return [self prefs][@"PluginsCrashed"][pluginID] != nil;
}

+ (void)detectPriorCrash {
    NSError *err = nil;
    NSString *marker = [NSString stringWithContentsOfFile:AX_INFLIGHT
                                                 encoding:NSUTF8StringEncoding error:&err];
    [[NSFileManager defaultManager] removeItemAtPath:AX_INFLIGHT error:NULL];
    if (marker.length < 3) return;
    NSString *kind = [marker hasPrefix:@"L:"] ? @"load" : @"run";
    [self markCrashed:[marker substringFromIndex:2] kind:kind];
}

+ (void)arm:(NSString *)marker {
    [[NSFileManager defaultManager]
        createDirectoryAtPath:[AX_INFLIGHT stringByDeletingLastPathComponent]
        withIntermediateDirectories:YES attributes:nil error:NULL];
    [marker writeToFile:AX_INFLIGHT atomically:YES
               encoding:NSUTF8StringEncoding error:NULL];
}

+ (void)armLoad:(NSString *)pluginID {
    if (pluginID.length) [self arm:[@"L:" stringByAppendingString:pluginID]];
}

+ (void)armRun:(NSString *)pluginID {
    if (pluginID.length) [self arm:[@"R:" stringByAppendingString:pluginID]];
}

+ (void)disarm {
    [[NSFileManager defaultManager] removeItemAtPath:AX_INFLIGHT error:NULL];
}

@end
