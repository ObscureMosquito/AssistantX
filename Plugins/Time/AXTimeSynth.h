#ifndef ASSISTANTX_AX_TIME_SYNTH_H
#define ASSISTANTX_AX_TIME_SYNTH_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

id AXSynthClockResponseForTimeZone(NSTimeZone* tz, NSString* spokenText, NSString* refId);

#ifdef __cplusplus
}
#endif

#endif
