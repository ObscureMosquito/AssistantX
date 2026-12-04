#import <Foundation/Foundation.h>

#import "AXSettings.h"
#import "AXLanguage.h"
#import "AXModels.h"

#define AXS_PLUGINS_DIR @"/Library/Application Support/AssistantX/Plugins"

NSString* AXSLocalMode(void);

NSDictionary* AXSPrefs(void);
BOOL AXSPrefBool(NSString* key, BOOL fallback);
void AXSPrefSet(NSString* key, id value);
void AXSPrefsWrite(NSDictionary* prefs);
void AXSRestartSiri(void);

NSArray* AXSInstalledPlugins(void);

NSString* AXSPluginRequirement(NSDictionary* pluginInfo);

NSString* AXSLanguageFullName(NSString* language);

NSString* AXSLanguageState(BOOL* ready);

NSString* AXSNormalizedServerAddress(NSString* input);
