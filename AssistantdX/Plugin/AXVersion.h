#ifndef ASSISTANTX_AX_VERSION_H
#define ASSISTANTX_AX_VERSION_H

#include <stdint.h>

typedef uint32_t AXOSVersion;

#define AX_OS_VERSION_MAKE(major, minor, patch)                                                                        \
    ((((AXOSVersion)(major) & 0xFFu) << 16) | (((AXOSVersion)(minor) & 0xFFu) << 8) | ((AXOSVersion)(patch) & 0xFFu))

#define AX_OS_VERSION_MAJOR(version) (((version) >> 16) & 0xFFu)
#define AX_OS_VERSION_MINOR(version) (((version) >> 8) & 0xFFu)
#define AX_OS_VERSION_PATCH(version) ((version) & 0xFFu)

#define AX_IOS_5_0 AX_OS_VERSION_MAKE(5, 0, 0)
#define AX_IOS_6_0 AX_OS_VERSION_MAKE(6, 0, 0)
#define AX_IOS_7_0 AX_OS_VERSION_MAKE(7, 0, 0)

#endif
