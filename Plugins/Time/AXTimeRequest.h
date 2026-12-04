#ifndef ASSISTANTX_AX_TIME_REQUEST_H
#define ASSISTANTX_AX_TIME_REQUEST_H

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, AXTimeQueryKind) {
    AXTimeQueryNone = 0,
    AXTimeQueryTime,
    AXTimeQueryDate,
    AXTimeQueryUntil,
};

@interface AXTimeRequest : NSObject
@property (nonatomic, assign) AXTimeQueryKind kind;
@property (nonatomic, assign) NSInteger dayOffset;
@property (nonatomic, assign) BOOL dayIsRelative;
@property (nonatomic, retain) NSTimeZone* timeZone;
@property (nonatomic, copy) NSString* place;
@property (nonatomic, copy) NSString* holiday;
@property (nonatomic, assign) NSInteger month;
@property (nonatomic, assign) NSInteger day;
@property (nonatomic, assign) NSInteger year;
@property (nonatomic, assign) BOOL past;
@end

#ifdef __cplusplus
extern "C" {
#endif

NSInteger AXTimeDayOffsetForWeekday(NSInteger weekday, BOOL next);

#ifdef __cplusplus
}
#endif

#endif
