#ifndef ASSISTANTX_AX_INTENT_REGISTRY_H
#define ASSISTANTX_AX_INTENT_REGISTRY_H

#import <Foundation/Foundation.h>
#import "AXIntent.h"

@interface AXIntentRegistry : NSObject

+ (instancetype)sharedRegistry;

- (void)registerIntent:(id)intent;

- (void)setLoadingPluginID:(NSString*)pluginID;

- (void)setLanguages:(NSArray*)languages forPlugin:(NSString*)pluginID;

- (NSArray*)parserLanguagesForPlugin:(NSString*)pluginID;

- (void)contextCleared;

- (BOOL)claimsToken:(NSString*)text;

- (id)responseForText:(NSString*)text
                refId:(NSString*)refId
        matchedIntent:(id*)outIntent
          onlyPlugins:(NSSet*)plugins
             language:(NSString*)language;

+ (BOOL)dismissAfterResponseForIntent:(id)intent;
+ (BOOL)listenAfterResponseForIntent:(id)intent;

@end

#endif
