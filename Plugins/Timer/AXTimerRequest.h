#ifndef ASSISTANTX_AX_TIMER_REQUEST_H
#define ASSISTANTX_AX_TIMER_REQUEST_H

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, AXTimerAction) {
    AXTimerActionNone = 0,
    AXTimerActionSet,
    AXTimerActionCheck,
    AXTimerActionCancel,
    AXTimerActionPause,
    AXTimerActionResume,
};

typedef NS_ENUM(NSInteger, AXTimerCancelKind) {
    AXTimerCancelKindCancel = 0,
    AXTimerCancelKindStop,
    AXTimerCancelKindReset,
};

@interface AXTimerRequest : NSObject
@property (nonatomic, assign) AXTimerAction action;
@property (nonatomic, assign) AXTimerCancelKind cancelKind;
@property (nonatomic, assign) NSInteger seconds;
@property (nonatomic, assign) BOOL onlyDuration;
@end

#ifdef __cplusplus
extern "C" {
#endif

NSDictionary* AXTimerParsers(void);

#ifdef __cplusplus
}
#endif

#endif
