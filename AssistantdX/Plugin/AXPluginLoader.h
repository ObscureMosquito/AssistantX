#ifndef ASSISTANTX_AX_PLUGIN_LOADER_H
#define ASSISTANTX_AX_PLUGIN_LOADER_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

void AXPluginLoaderLoadAll(void);

void AXPluginLoaderLoadAllAsync(dispatch_queue_t queue);

BOOL AXPluginLoaderWaitUntilLoaded(NSTimeInterval seconds);

NSSet* AXPluginLoaderAnswerLocallyIDs(void);

#ifdef __cplusplus
}
#endif

#endif
