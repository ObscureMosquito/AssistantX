#ifndef ASSISTANTX_AX_ALARM_REQUEST_H
#define ASSISTANTX_AX_ALARM_REQUEST_H

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, AXAlarmRequestAction) {
    AXAlarmRequestActionNone = 0,
    AXAlarmRequestActionSet,
    AXAlarmRequestActionShow,
    AXAlarmRequestActionEnable,
    AXAlarmRequestActionDisable,
    AXAlarmRequestActionDelete,
    AXAlarmRequestActionChange,
};

@interface AXAlarmRequest : NSObject
@property (nonatomic, assign) AXAlarmRequestAction action;
@property (nonatomic, assign) BOOL allAlarms;
@property (nonatomic, assign) BOOL hasTime;
@property (nonatomic, assign) NSInteger hour;
@property (nonatomic, assign) NSInteger minute;
@property (nonatomic, assign) BOOL timeExact;
@property (nonatomic, assign) BOOL onlyTime;
@property (nonatomic, assign) BOOL hasFromTime;
@property (nonatomic, assign) NSInteger fromHour;
@property (nonatomic, assign) NSInteger fromMinute;
@property (nonatomic, assign) BOOL fromExact;
@property (nonatomic, assign) BOOL otherAction;
@property (nonatomic, assign) NSTimeInterval delay;
@property (nonatomic, copy) NSString* label;
@property (nonatomic, copy) NSArray* days;
@property (nonatomic, copy) NSString* laterDay;
@end

#ifdef __cplusplus
extern "C" {
#endif

typedef NS_ENUM(NSInteger, AXAlarmMeridiem) {
    AXAlarmMeridiemUnknown = 0,
    AXAlarmMeridiemAM,
    AXAlarmMeridiemPM,
};
NSInteger AXAlarmResolveHour(NSInteger hour12, NSInteger minute, AXAlarmMeridiem meridiem);

#ifdef __cplusplus
}
#endif

#endif
