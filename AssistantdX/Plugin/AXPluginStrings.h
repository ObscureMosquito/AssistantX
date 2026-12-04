#ifndef ASSISTANTX_AX_PLUGIN_STRINGS_H
#define ASSISTANTX_AX_PLUGIN_STRINGS_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

NSString* AXPluginStringsLookup(NSString* bundlePath, NSString* key);

NSString* AXPluginStringsPluralLookup(NSString* bundlePath, NSString* key, long long count);

NSString* AXPluginStringsList(NSArray* items);

NSString* AXPluginStringsLanguageChoice(NSArray* codes);

#ifdef __cplusplus
}
#endif

#endif
