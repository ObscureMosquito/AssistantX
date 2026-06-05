#ifndef ASSISTANTX_AX_INJECT_H
#define ASSISTANTX_AX_INJECT_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/** Parallel-mode stash, consumed by the afSpeechTokenPhrases hook. nil/empty skips substitution. */
void AXInjectStorePendingHypothesis(NSString *text);

/**
 * Offline-mode success-path delivery: injects SASSpeechRecognized +
 * intent-matched SAUIAddViews + SARequestCompleted via ADSession ingress.
 * Returns early on nil/empty (failure handled via _recordingError elsewhere).
 */
void AXInjectDeliverOffline(NSString *hyp);

/**
 * Arm an offline delivery. Injection is deferred until the
 * adSpeechRecordingDidEnd hook fires. Pass nil to clear without arming.
 */
void AXInjectArmOfflineDelivery(NSString *hyp);

/** YES if there's an armed offline delivery pending. */
BOOL AXInjectHasArmedOffline(void);

/** Fire the armed delivery (if any) and clear the armed state. */
void AXInjectFireArmedOffline(void);

/** Install all daemon-side injection hooks. Call once from the daemon's %ctor. */
void AXInjectInstall(void);

/** Mint a fresh refId for an offline session and mark it outstanding. Call once per recording session. */
void AXInjectBeginOfflineSession(void);

/** RefId minted for the current speech session, or nil if none is active. */
NSString *AXInjectCurrentSpeechRefId(void);

/**
 * Arm the verbal yes/no resolver for SAUIConfirmationView. Each array holds
 * pre-built AceObjects; on a matching utterance the array is fired via session
 * ingress, mirroring the on-screen button taps. nil array = do nothing on that
 * branch. promptRefId is closed out with a stray SARequestCompleted if the user
 * says something unrelated.
 */
void AXInjectArmConfirmation(NSArray *confirmCommands,
                              NSArray *denyCommands,
                              NSString *promptRefId);

/** Clear any armed confirmation. Safe to call when none is armed. */
void AXInjectClearConfirmation(void);

/**
 * Try to consume `text` as a yes/no response. Returns YES if the resolver
 * matched (caller must not fall through to the intent registry). A NO clears
 * the arm if it was armed but unmatched.
 */
BOOL AXInjectMaybeResolveConfirmation(NSString *text);

#ifdef __cplusplus
}
#endif

#endif
