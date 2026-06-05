#ifndef ASSISTANTX_AX_HOST_API_H
#define ASSISTANTX_AX_HOST_API_H

#import "AssistantXPlugin.h"

#ifdef __cplusplus
extern "C" {
#endif

/** The singleton AXHostAPI vtable the loader hands to each plugin's
 *  AXPluginMain. Build-once, stable for the daemon's lifetime. */
const AXHostAPI *AXHostAPIShared(void);

#ifdef __cplusplus
}
#endif

#endif /* ASSISTANTX_AX_HOST_API_H */
