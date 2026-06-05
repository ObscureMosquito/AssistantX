#ifndef ASSISTANTX_AX_SPHINX_H
#define ASSISTANTX_AX_SPHINX_H

#import <Foundation/Foundation.h>
#import <sys/time.h>

/** Outcome of the most recent decoder load attempt. */
typedef NS_ENUM(NSInteger, AXSphinxLoadOutcome) {
    AXSphinxLoadOutcomeNeverAttempted = 0,
    AXSphinxLoadOutcomeLoaded,
    AXSphinxLoadOutcomeFailedFilesMissing,
    AXSphinxLoadOutcomeFailedInitError,
};

/**
 * Singleton adapter around PocketSphinx for the offline recognizer.
 * Thread-safe: the audio thread feeds samples while ObjC threads drive the
 * utterance lifecycle (startUtterance -> processSamples* -> endUtterance).
 */
@interface AXSphinx : NSObject

+ (instancetype)sharedInstance;

/** Lazily load the decoder. Returns NO if model files are missing or init fails. */
- (BOOL)ensureLoaded;

/** Begin a new utterance. Returns immediately even if the decoder is still loading. */
- (BOOL)startUtterance;

/** Feed signed 16-bit native-endian PCM into the active utterance (count = samples, not bytes). */
- (void)processSamples:(const int16_t *)samples count:(NSUInteger)count;

/**
 * End the active utterance. If loaded, decodes synchronously and returns the
 * hypothesis (nil for empty recognition). If still loading, returns nil and
 * schedules an async decode that fires deferredDecodeHandler when done.
 */
- (NSString *)endUtterance;

/**
 * Invoked from a background queue when a cold-init async decode completes,
 * without AXSphinx's lock held. Must NOT call back into AXSphinx
 * synchronously; dispatch_async if it needs to resume the lifecycle.
 */
@property (nonatomic, copy) void (^deferredDecodeHandler)(NSString *hyp);

/** YES while endUtterance has an async decode in flight that hasn't completed. */
@property (nonatomic, readonly) BOOL deferredDecodeInFlight;

/** State of the most recent load attempt (NeverAttempted before any attempt). */
- (AXSphinxLoadOutcome)lastLoadOutcome;

@end

#endif
