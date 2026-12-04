#ifndef ASSISTANTX_AX_INJECT_H
#define ASSISTANTX_AX_INJECT_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

void AXInjectInstall(void);

void AXInjectAnswerSpeech(NSString* hyp, NSString* refId);

BOOL AXInjectAnswerRecognized(NSString* text, NSString* refId, NSSet* onlyPlugins);

BOOL AXInjectAwaitsAnswer(void);
BOOL AXInjectIsToken(NSString* utterance);

void AXInjectAnswerDictation(NSString* hyp, NSString* refId, NSString* language);

void AXInjectAnswerRequest(NSString* utterance, NSString* refId);

NSString* AXInjectCurrentSpeechRefId(void);

NSString* AXInjectShownText(void);

void AXInjectDeliverPick(NSString* resolution, NSString* visibleText, NSString* refId, BOOL showUserBubble);

void AXInjectArmConfirmation(NSArray* confirmCommands, NSArray* denyCommands, NSString* confirmText, NSString* denyText,
                             NSString* promptRefId, id prompt);

void AXInjectClearConfirmation(void);

NSString* AXInjectTakeSentPromptRefId(id object);

#ifdef __cplusplus
}
#endif

#endif
