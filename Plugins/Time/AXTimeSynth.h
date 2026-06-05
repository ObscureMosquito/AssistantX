#ifndef ASSISTANTX_AX_TIME_SYNTH_H
#define ASSISTANTX_AX_TIME_SYNTH_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * SAUIAddViews with a spoken utterance + a SAClockSnippet for `tz`
 * (nil = device local). Tagged with `refId`; nil if SA* unreachable.
 */
id AXSynthClockResponseForTimeZone(NSTimeZone *tz,
                                   NSString *spokenText,
                                   NSString *refId);

/** Convenience wrapper -- passes nil tz to the function above. */
id AXSynthClockResponseForCurrentLocale(NSString *spokenText, NSString *refId);

#ifdef __cplusplus
}
#endif

#endif
