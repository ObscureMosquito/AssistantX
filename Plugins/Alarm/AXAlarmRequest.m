#import "AXAlarmRequest.h"

@implementation AXAlarmRequest
- (void)dealloc
{
    [_label release];
    [_days release];
    [_laterDay release];
    [super dealloc];
}
@end

NSInteger AXAlarmResolveHour(NSInteger hour12, NSInteger minute, AXAlarmMeridiem meridiem)
{
    NSInteger am = hour12 % 12;
    NSInteger pm = am + 12;
    if (meridiem == AXAlarmMeridiemAM) {
        return am;
    }

    if (meridiem == AXAlarmMeridiemPM) {
        return pm;
    }

    NSDateComponents* now = [[NSCalendar currentCalendar] components:(NSHourCalendarUnit | NSMinuteCalendarUnit)
                                                            fromDate:[NSDate date]];
    NSInteger nowMinutes = [now hour] * 60 + [now minute];
    NSInteger amDelta = (am * 60 + minute) - nowMinutes;
    NSInteger pmDelta = (pm * 60 + minute) - nowMinutes;
    if (amDelta <= 0) {
        amDelta += 24 * 60;
    }

    if (pmDelta <= 0) {
        pmDelta += 24 * 60;
    }

    return (amDelta <= pmDelta) ? am : pm;
}
