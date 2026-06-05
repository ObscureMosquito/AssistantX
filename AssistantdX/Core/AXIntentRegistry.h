#ifndef ASSISTANTX_AX_INTENT_REGISTRY_H
#define ASSISTANTX_AX_INTENT_REGISTRY_H

#import <Foundation/Foundation.h>
#import "AXIntent.h"

@interface AXIntentRegistry : NSObject

+ (instancetype)sharedRegistry;

/** Add an intent (retained). Re-sorts by priority on each registration. */
- (void)registerIntent:(id<AXIntent>)intent;

/** Set by the loader around a plugin's AXPluginMain so intents registered
 *  during it are attributed to that plugin for crash flagging; nil when idle. */
- (void)setLoadingPluginID:(NSString *)pluginID;

/** First non-nil response in priority order, or nil if none matches. */
- (id)responseForText:(NSString *)text refId:(NSString *)refId;

/** As above, also writing the matched intent to *outIntent (nil if none). */
- (id)responseForText:(NSString *)text
                refId:(NSString *)refId
        matchedIntent:(id<AXIntent> *)outIntent;

/**
 * Safe readers for the optional protocol methods: a missing selector or a
 * throw reads as NO, so a misbehaving plugin can't take down the inject path.
 */
+ (BOOL)dismissAfterResponseForIntent:(id<AXIntent>)intent;
+ (BOOL)listenAfterResponseForIntent:(id<AXIntent>)intent;

@end

#endif
