#ifndef ASSISTANTX_AX_RECOGNIZER_H
#define ASSISTANTX_AX_RECOGNIZER_H

#import <Foundation/Foundation.h>

/** Outcome of the most recent recognizer load attempt. */
typedef NS_ENUM(NSInteger, AXRecognizerLoadOutcome) {
    AXRecognizerLoadOutcomeNeverAttempted = 0,
    AXRecognizerLoadOutcomeLoaded,
    AXRecognizerLoadOutcomeFailedFilesMissing,
    AXRecognizerLoadOutcomeFailedInitError,
};

/**
 * Surface of the offline recognizer (AXVosk today; the abstraction is the
 * seam for any future engine). The audio thread feeds samples while ObjC
 * threads drive the utterance lifecycle (startUtterance -> processSamples*
 * -> endUtterance). Implementations are singletons and thread-safe.
 */
@protocol AXRecognizer <NSObject>

- (BOOL)ensureLoaded;
- (BOOL)startUtterance;
- (void)processSamples:(const int16_t *)samples count:(NSUInteger)count;
- (NSString *)endUtterance;

- (void)setDeferredDecodeHandler:(void (^)(NSString *hyp))handler;
- (BOOL)deferredDecodeInFlight;
- (AXRecognizerLoadOutcome)lastLoadOutcome;

@end

#ifdef __cplusplus
extern "C" {
#endif

/**
 * The active recognizer singleton (AXVosk). Resolved once; stable for the
 * process lifetime. If the model is missing, loads fail gracefully and the
 * deferred-decode path surfaces an installation-error utterance.
 */
id<AXRecognizer> AXActiveRecognizer(void);

#ifdef __cplusplus
}
#endif

#endif
