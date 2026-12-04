#ifndef ASSISTANTX_AX_ACE_SYNTH_H
#define ASSISTANTX_AX_ACE_SYNTH_H

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

#ifdef __cplusplus
extern "C" {
#endif

Class AXAceClass(const char* className);

id AXAceMakeObject(const char* className, SEL factorySelector);

id AXSynthSpeechRecognized(NSString* text, NSString* refId);

id AXSynthAddViewsWithUtterance(NSString* text, NSString* refId);

id AXSynthAddViewsWithSpokenUtterance(NSString* text, NSString* spoken, NSString* refId);

typedef NS_OPTIONS(NSUInteger, AXAfterSpeaking) {
    AXAfterSpeakingNothing = 0,
    AXAfterSpeakingClose = 1 << 0,
    AXAfterSpeakingListen = 1 << 1,
};

void AXSynthSetAfterSpeaking(id addViews, AXAfterSpeaking after);
AXAfterSpeaking AXSynthAfterSpeaking(id addViews);

id AXSynthRequestCompleted(NSString* refId);

id AXSynthCloseAssistant(NSString* refId);

id AXSynthResultCallback(NSInteger code, NSArray* commands);

id AXSynthRequestCompletedWithCallbacks(NSString* refId, NSArray* callbacks);

NSArray* AXSynthSendStartRequest(NSString* utterance);

id AXSynthConfirmationResponse(NSString* spokenQuestion, NSString* confirmText, NSString* denyText,
                               NSArray* confirmCommands, NSArray* denyCommands, NSString* refId);

id AXAceValue(id object, NSString* key);
NSString* AXAceClassName(id object);

id AXSynthButton(NSString* text, NSArray* commands);

id AXSynthSnippetConfirmation(NSString* spokenQuestion, id snippet, NSString* confirmText, NSString* denyText,
                              NSArray* confirmCommands, NSArray* denyCommands, BOOL destructive, NSString* refId);

id AXSynthDisambiguation(NSString* prompt, NSArray* titles, NSArray* resolutionTexts, NSString* refId);

id AXSynthObjectDisambiguation(NSString* prompt, NSArray* titles, NSArray* resolutionTexts, NSArray* objects,
                               NSString* refId);

BOOL AXInjectAceObject(id aceObject);

#ifdef __cplusplus
}
#endif

#endif
