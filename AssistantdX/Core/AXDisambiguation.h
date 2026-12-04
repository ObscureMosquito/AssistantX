#ifndef ASSISTANTX_AX_DISAMBIGUATION_H
#define ASSISTANTX_AX_DISAMBIGUATION_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

void AXDisambiguationArm(NSArray* titles, NSArray* resolutionTexts);

BOOL AXDisambiguationPending(void);

void AXDisambiguationClear(void);

BOOL AXDisambiguationTryResolve(NSString* text, NSString* display, NSString* refId, BOOL showUserBubble);

#ifdef __cplusplus
}
#endif

#endif
