#import "AXTimeRequest.h"

@implementation AXTimeRequest

- (void)dealloc
{
    [_timeZone release];
    [_place release];
    [_holiday release];
    [super dealloc];
}

@end

NSInteger AXTimeDayOffsetForWeekday(NSInteger weekday, BOOL next)
{
    NSCalendar* cal = [NSCalendar currentCalendar];
    NSDateComponents* today = [cal components:NSWeekdayCalendarUnit fromDate:[NSDate date]];
    NSInteger diff = weekday - today.weekday;
    if (diff < 0) {
        diff += 7;
    }

    if (next) {
        diff += 7;
    }

    return diff;
}
