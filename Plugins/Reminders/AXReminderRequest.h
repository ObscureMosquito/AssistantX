#ifndef ASSISTANTX_AX_REMINDER_REQUEST_H
#define ASSISTANTX_AX_REMINDER_REQUEST_H

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, AXReminderAction) {
    AXReminderActionNone = 0,
    AXReminderActionCreate,
    AXReminderActionShow,
    AXReminderActionRemove,
};

typedef NS_ENUM(NSInteger, AXReminderPartOfDay) {
    AXReminderPartOfDayNone = 0,
    AXReminderPartOfDayMorning,
    AXReminderPartOfDayAfternoon,
    AXReminderPartOfDayEvening,
    AXReminderPartOfDayNight,
};

typedef NS_ENUM(NSInteger, AXReminderMeridiem) {
    AXReminderMeridiemUnknown = 0,
    AXReminderMeridiemAM,
    AXReminderMeridiemPM,
};

@interface AXReminderRequest : NSObject
@property (nonatomic, assign) AXReminderAction action;
@property (nonatomic, copy) NSString* subject;
@property (nonatomic, retain) NSURL* identifier;

@property (nonatomic, assign) NSInteger dayOffset;
@property (nonatomic, assign) NSInteger weekday;
@property (nonatomic, assign) NSInteger hour;
@property (nonatomic, assign) NSInteger minute;
@property (nonatomic, assign) AXReminderMeridiem meridiem;
@property (nonatomic, assign) AXReminderPartOfDay partOfDay;
@property (nonatomic, assign) NSTimeInterval delay;
@property (nonatomic, assign) NSInteger month;
@property (nonatomic, assign) NSInteger day;
@property (nonatomic, assign) NSInteger year;
@property (nonatomic, assign) BOOL nextWeek;
@property (nonatomic, copy) NSString* repeatUnit;

- (BOOL)hasWhen;
- (void)takeWhenFrom:(AXReminderRequest*)other;
- (NSDate*)dueDateFrom:(NSDate*)now calendar:(NSCalendar*)calendar;

+ (NSString*)removeTokenFor:(NSURL*)identifier;
+ (instancetype)requestForToken:(NSString*)text;
@end

#endif
