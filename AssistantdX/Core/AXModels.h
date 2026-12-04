#ifndef ASSISTANTX_AX_MODELS_H
#define ASSISTANTX_AX_MODELS_H

#import <Foundation/Foundation.h>

#define AX_MODELS_DIRECTORY @"/var/mobile/Library/Application Support/AssistantX/ASR"
#define AX_MODELS_EXTENSION @"axm"

typedef NS_ENUM(NSInteger, AXModelState) {
    AXModelStateMissing = 0,
    AXModelStateReady,
    AXModelStateUnchecked,
};

#ifdef __cplusplus
extern "C" {
#endif

NSArray* AXModelLanguages(void);

NSString* AXModelPathForLanguage(NSString* language);

AXModelState AXModelStateOfPath(NSString* path);

NSString* AXModelCheck(NSString* path);

BOOL AXModelRecord(NSString* path);

NSString* AXModelInstall(NSString* source, NSString** language);

BOOL AXModelRemove(NSString* path);

void AXModelCleanUp(void);

NSString* AXModelLanguageOfPath(NSString* path);

#ifdef __cplusplus
}
#endif

#endif
