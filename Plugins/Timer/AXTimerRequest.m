#import "AXTimerRequest.h"
#import "AXTimerEnglish.h"

@implementation AXTimerRequest
@end

NSDictionary* AXTimerParsers(void)
{
    static NSDictionary* parsers = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        AXTimerEnglish* english = [[[AXTimerEnglish alloc] init] autorelease];
        parsers = [@{@"en" : english} retain];
    });
    return parsers;
}
