#ifndef ASSISTANTX_AX_PLATFORM_H
#define ASSISTANTX_AX_PLATFORM_H

#import <Foundation/Foundation.h>
#import "../Plugin/AXVersion.h"

#ifdef __cplusplus
extern "C" {
#endif

AXOSVersion AXPlatformVersion(void);

BOOL AXPlatformIsAtLeast(NSUInteger major, NSUInteger minor, NSUInteger patch);
BOOL AXPlatformIsBefore(NSUInteger major, NSUInteger minor, NSUInteger patch);

// Adds the subscripting methods missing on iOS 5, call before plugins load
void AXPlatformInstallCompatibility(void);

#ifdef __cplusplus
}
#endif

#endif
