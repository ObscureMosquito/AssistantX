#ifndef ASSISTANTX_AX_TRANSPORT_H
#define ASSISTANTX_AX_TRANSPORT_H

#import <Foundation/Foundation.h>
#import "AXSettings.h"

#ifdef __cplusplus
extern "C" {
#endif

void AXTransportInstall(AXLocalMode mode);

BOOL AXTransportDeliver(id aceObject);

BOOL AXTransportTakeServerFailure(void);

#ifdef __cplusplus
}
#endif

#endif
