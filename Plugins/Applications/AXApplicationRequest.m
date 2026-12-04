#import "AXApplicationRequest.h"

@implementation AXApplicationRequest

- (void)dealloc
{
    [_pickedBundleIdentifier release];
    [_spokenName release];
    [_name release];
    [super dealloc];
}

@end
