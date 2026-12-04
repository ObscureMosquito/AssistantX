#ifndef ASSISTANTX_AX_LOCATION_H
#define ASSISTANTX_AX_LOCATION_H

#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>

typedef NS_ENUM(NSInteger, AXLocationStatus) {
    AXLocationStatusAvailable = 0,
    AXLocationStatusDenied,
    AXLocationStatusDisabled,
    AXLocationStatusRestricted,
    AXLocationStatusTimeout,
    AXLocationStatusUnavailable,
};

AXLocationStatus AXLocationAuthorization(void);

void AXLocationRequest(NSTimeInterval timeout, void (^completion)(CLLocation* location, AXLocationStatus status));

#endif
