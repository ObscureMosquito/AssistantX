#import "AXNoteRequest.h"

@implementation AXNoteRequest

- (void)dealloc
{
    [_contents release];
    [_query release];
    [super dealloc];
}

- (void)getRangeFrom:(NSDate**)from to:(NSDate**)to now:(NSDate*)now
{
    *from = nil;
    *to = nil;
    if (_range == AXNoteRangeAll) {
        return;
    }

    NSCalendar* cal = [[[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar] autorelease];
    cal.timeZone = [NSTimeZone localTimeZone];
    NSDateComponents* day =
        [cal components:NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit | NSWeekdayCalendarUnit
               fromDate:now];
    NSInteger sinceMonday = (day.weekday + 5) % 7;
    NSInteger start = 0, end = 1;
    switch (_range) {
    case AXNoteRangeToday:
        start = 0;
        end = 1;
        break;
    case AXNoteRangeYesterday:
        start = -1;
        end = 0;
        break;
    case AXNoteRangeThisWeek:
        start = -sinceMonday;
        end = 1;
        break;
    case AXNoteRangeLastWeek:
        start = -sinceMonday - 7;
        end = -sinceMonday;
        break;
    default:
        break;
    }
    NSDateComponents* c = [[[NSDateComponents alloc] init] autorelease];
    c.year = day.year;
    c.month = day.month;
    c.day = day.day + start;
    *from = [cal dateFromComponents:c];
    c.day = day.day + end;
    *to = [cal dateFromComponents:c];
}

@end
