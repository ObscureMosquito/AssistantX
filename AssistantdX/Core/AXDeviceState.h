#ifndef ASSISTANTX_AX_DEVICE_STATE_H
#define ASSISTANTX_AX_DEVICE_STATE_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

BOOL AXDeviceStateIsLocked(void);

void AXDeviceStateWhenUnlocked(NSTimeInterval timeoutSeconds, void (^completion)(BOOL unlocked));

void AXDeviceStateDidChange(BOOL locked);

#ifdef __cplusplus
}
#endif

#endif
