#ifndef ASSISTANTX_AX_TIME_HOLIDAYS_H
#define ASSISTANTX_AX_TIME_HOLIDAYS_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

NSCalendar* AXTimeGregorian(void);

BOOL AXHolidayInYear(NSString* identifier, NSInteger year, NSInteger* outMonth, NSInteger* outDay);

NSString* AXHolidayOnDay(NSInteger year, NSInteger month, NSInteger day);

#ifdef __cplusplus
}
#endif

#endif
