#ifndef ASSISTANTX_AX_ACE_SYNTH_H
#define ASSISTANTX_AX_ACE_SYNTH_H

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * objc_getClass wrapper that logs on miss; returns Nil if the class
 * isn't registered.
 */
Class AXAceClass(const char *className);

/**
 * Returns an autoreleased instance of `className`, preferring
 * `factorySelector` if it names an existing class method, else
 * alloc/init. Pass NULL to force alloc/init. nil if class unreachable.
 */
id AXAceMakeObject(const char *className, SEL factorySelector);

/**
 * Build a SASSpeechRecognized carrying `text` as its single recognized
 * phrase, tagged with `refId`. nil if SAS classes unreachable or text empty.
 */
id AXSynthSpeechRecognized(NSString *text, NSString *refId);

/**
 * Build a SAUIAddViews containing one SAUIAssistantUtteranceView with
 * `text` -- the simplest "Siri says X" response shape.
 */
id AXSynthAddViewsWithUtterance(NSString *text, NSString *refId);

/**
 * Build a SARequestCompleted with the given refId to close out the request.
 */
id AXSynthRequestCompleted(NSString *refId);

/**
 * Build a SAUICloseAssistant AceObject. SpringBoard dismisses the overlay
 * immediately on receipt, so don't inject until you actually want to dismiss.
 */
id AXSynthCloseAssistant(NSString *refId);

/**
 * Build a SAResultCallback. `code` is the reply-code that fires the callback
 * (-1 = wildcard); `commands` are dispatched in sequence when it fires.
 */
id AXSynthResultCallback(NSInteger code, NSArray *commands);

/**
 * Build a SARequestCompleted with an attached callbacks array, driving the
 * daemon's native "do X after TTS" chain via SARequestCompleted.callbacks.
 */
id AXSynthRequestCompletedWithCallbacks(NSString *refId,
                                         NSArray *callbacks);

/**
 * Build a confirmation prompt (utterance + SAUIConfirmationView) and arm the
 * speech-side resolver so verbal yes/no fires the same confirmCommands /
 * denyCommands the on-screen buttons would. Pass nil for either array to mean
 * "do nothing on that branch". nil if SAUIConfirmationView is unreachable.
 */
id AXSynthConfirmationResponse(NSString *spokenQuestion,
                                NSString *confirmText,
                                NSString *denyText,
                                NSArray *confirmCommands,
                                NSArray *denyCommands,
                                NSString *refId);

/**
 * Mark `refId` outstanding on ADCommandCenter so the daemon's
 * _hasOutstandingRequestId: gate accepts AceObjects tagged with it. Call
 * once per session before injecting any AceObjects.
 */
void AXMarkRequestOutstanding(NSString *refId);

/**
 * Inject a synthesized Ace object into the daemon via
 * -[ADSession aceConnection:didReceiveAceObject:] on the current session.
 * YES if the session was reachable and the call was made.
 */
BOOL AXInjectAceObject(id aceObject);

#ifdef __cplusplus
}
#endif

#endif
