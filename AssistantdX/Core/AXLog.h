#ifndef ASSISTANTX_AX_LOG_H
#define ASSISTANTX_AX_LOG_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

void AXLogWrite(NSString* format, ...) NS_FORMAT_FUNCTION(1, 2);

#ifndef DEBUG
#define AXLogWrite(...)                                                                                                \
    do {                                                                                                               \
        if (0)                                                                                                         \
            AXLogWrite(__VA_ARGS__);                                                                                   \
    } while (0)
#endif

#define AX_LOG_DIRECTORY @"/var/mobile/Library/Logs/AssistantX"

#ifdef __cplusplus
}
#endif

#endif
