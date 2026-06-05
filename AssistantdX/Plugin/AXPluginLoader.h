#ifndef ASSISTANTX_AX_PLUGIN_LOADER_H
#define ASSISTANTX_AX_PLUGIN_LOADER_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/** Load every enabled, ABI-compatible plugin in the discovery directory.
 *  Idempotent: only the first call does work. */
void AXPluginLoaderLoadAll(void);

#ifdef __cplusplus
}
#endif

#endif /* ASSISTANTX_AX_PLUGIN_LOADER_H */
