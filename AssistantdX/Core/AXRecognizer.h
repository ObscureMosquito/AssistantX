#ifndef ASSISTANTX_AX_RECOGNIZER_H
#define ASSISTANTX_AX_RECOGNIZER_H

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, AXRecognizerLoadOutcome) {
    AXRecognizerLoadOutcomeNeverAttempted = 0,
    AXRecognizerLoadOutcomeLoaded,
    AXRecognizerLoadOutcomeNoModel,
    AXRecognizerLoadOutcomeUnchecked,
    AXRecognizerLoadOutcomeFailedInitError,
};

@protocol AXRecognizer <NSObject>

- (void)loadLanguage:(NSString*)language;
- (BOOL)startUtteranceInLanguage:(NSString*)language;
- (void)processSamples:(const int16_t*)samples count:(NSUInteger)count;
- (NSString*)endUtteranceWithContext:(id)context;

- (void)setDeferredDecodeHandler:(void (^)(NSString* hyp, id context))handler;
- (BOOL)deferredDecodeInFlight;
- (AXRecognizerLoadOutcome)lastLoadOutcome;

@end

#ifdef __cplusplus
extern "C" {
#endif

id<AXRecognizer> AXActiveRecognizer(void);

#ifdef __cplusplus
}
#endif

#endif
