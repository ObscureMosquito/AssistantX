#ifndef ASSISTANTX_AX_CRASH_GUARD_H
#define ASSISTANTX_AX_CRASH_GUARD_H

#import <Foundation/Foundation.h>

@interface AXCrashGuard : NSObject

/**
 * At startup, before loading plugins: if a risky operation was in flight when
 * the daemon last died, mark the plugin that owned it as crashed (in the
 * prefs plist's PluginsCrashed). Clears the in-flight marker.
 */
+ (void)detectPriorCrash;

/** Mark the start/end of a risky operation, so a hard crash is attributable. */
+ (void)armLoad:(NSString *)pluginID;
+ (void)armRun:(NSString *)pluginID;
+ (void)disarm;

/** YES if `pluginID` is flagged as crashed (load or run) and should be
 *  skipped this run, until the user clears it in Settings. */
+ (BOOL)isCrashed:(NSString *)pluginID;

/** Record / clear a plugin's crash flag. `kind` is "load" or "run". */
+ (void)markCrashed:(NSString *)pluginID kind:(NSString *)kind;
+ (void)clearCrash:(NSString *)pluginID;

@end

#endif
