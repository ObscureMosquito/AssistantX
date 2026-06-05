#ifndef ASSISTANTX_AX_INTENT_H
#define ASSISTANTX_AX_INTENT_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Sentinel returned from responseForText:refId: when an intent matched but
 * delivers its response asynchronously (e.g. side-inject an action and let
 * a reply hook build the visible AddViews later). Stops registry iteration;
 * AXInjectDeliverOffline skips its standard AddViews + RequestCompleted.
 */
id AXDeferredResponseSentinel(void);

#ifdef __cplusplus
}
#endif

@protocol AXIntent <NSObject>

@required

/**
 * Build a response for the recognized text. Returns nil (not handled), a
 * SAUIAddViews (deliver now), or AXDeferredResponseSentinel() (deliver
 * async). The registry walks intents high-to-low priority until non-nil.
 */
- (id)responseForText:(NSString *)text refId:(NSString *)refId;

@optional

/** Higher = checked first. Default 0. */
- (NSInteger)priority;

/**
 * If YES, send a dismiss-assistant command after the response is injected
 * (SpringBoard defers the dismiss until TTS finishes). Default NO.
 */
- (BOOL)dismissAfterResponse;

/**
 * If YES, mark the response utterance listenAfterSpeaking=YES so SpringBoard
 * reopens the mic after TTS -- for responses that expect a follow-up turn.
 * Default NO. (AXSynthConfirmationResponse sets this itself.)
 */
- (BOOL)listenAfterResponse;

@end

#endif
