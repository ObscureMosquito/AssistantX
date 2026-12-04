#import "AXLocation.h"
#import "AXLog.h"
#import "AXServer.h"
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>

#define AX_LOG(...) AXLogWrite(@"[AX/Location] " __VA_ARGS__)

#define AX_LOCATION_MAX_FIX_AGE (5.0 * 60.0)

static id AXLocationObjectProperty(id object, SEL selector)
{
    if (!object || ![object respondsToSelector:selector]) {
        return nil;
    }

    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

static BOOL AXLocationReadDoubleProperty(id object, SEL selector, double* valueOut)
{
    if (!object || ![object respondsToSelector:selector]) {
        return NO;
    }

    // These getters return double and crash on arm64 when called as returning id
    double value = ((double (*)(id, SEL))objc_msgSend)(object, selector);
    if (valueOut) {
        *valueOut = value;
    }

    return YES;
}

static BOOL AXLocationOriginStatusEquals(id status, const char* symbolName, NSString* fallbackWord)
{
    if (!status) {
        return NO;
    }

    void* symbol = dlsym(RTLD_DEFAULT, symbolName);
    id nativeValue = symbol ? *((id*)symbol) : nil;
    if (nativeValue && [status isEqual:nativeValue]) {
        return YES;
    }

    return fallbackWord.length > 0 &&
           [[status description] rangeOfString:fallbackWord options:NSCaseInsensitiveSearch].location != NSNotFound;
}

static CLLocation* AXLocationFromRequestOrigin(id origin, NSTimeInterval extraAge)
{
    double latitude = 0;
    double longitude = 0;
    if (!AXLocationReadDoubleProperty(origin, @selector(latitude), &latitude) ||
        !AXLocationReadDoubleProperty(origin, @selector(longitude), &longitude)) {
        return nil;
    }

    CLLocationCoordinate2D coordinate = CLLocationCoordinate2DMake(latitude, longitude);
    if (!CLLocationCoordinate2DIsValid(coordinate)) {
        return nil;
    }

    double altitude = 0;
    double horizontalAccuracy = 100;
    double verticalAccuracy = -1;
    double direction = -1;
    double speed = -1;
    AXLocationReadDoubleProperty(origin, @selector(altitude), &altitude);
    AXLocationReadDoubleProperty(origin, @selector(horizontalAccuracy), &horizontalAccuracy);
    AXLocationReadDoubleProperty(origin, @selector(verticalAccuracy), &verticalAccuracy);
    AXLocationReadDoubleProperty(origin, @selector(direction), &direction);
    AXLocationReadDoubleProperty(origin, @selector(speed), &speed);
    id age = AXLocationObjectProperty(origin, @selector(age));

    if (horizontalAccuracy < 0) {
        return nil;
    }

    NSTimeInterval fixAge = [age respondsToSelector:@selector(doubleValue)] ? MAX(0.0, [age doubleValue]) : 0.0;
    fixAge += MAX(0.0, extraAge);

    return [[[CLLocation alloc] initWithCoordinate:coordinate altitude:altitude horizontalAccuracy:horizontalAccuracy
                                  verticalAccuracy:verticalAccuracy
                                            course:direction
                                             speed:speed
                                         timestamp:[NSDate dateWithTimeIntervalSinceNow:-fixAge]] autorelease];
}

static AXLocationStatus AXLocationStatusFromRequestOrigin(id origin)
{
    id status = AXLocationObjectProperty(origin, @selector(status));
    if (AXLocationOriginStatusEquals(status, "SASetRequestOriginStatusDeniedValue", @"denied")) {
        return AXLocationStatusDenied;
    }

    if (AXLocationOriginStatusEquals(status, "SASetRequestOriginStatusDisabledValue", @"disabled")) {
        return AXLocationStatusDisabled;
    }

    if (AXLocationOriginStatusEquals(status, "SASetRequestOriginStatusTimeoutValue", @"timeout")) {
        return AXLocationStatusTimeout;
    }

    return AXLocationStatusUnavailable;
}

static BOOL AXLocationFixIsUsable(CLLocation* location, NSTimeInterval* ageOut)
{
    if (![location isKindOfClass:[CLLocation class]] || [location horizontalAccuracy] < 0) {
        return NO;
    }

    NSTimeInterval age = -[[location timestamp] timeIntervalSinceNow];
    if (age < 0) {
        age = 0;
    }

    if (ageOut) {
        *ageOut = age;
    }

    return age <= AX_LOCATION_MAX_FIX_AGE;
}

static id AXLocationNewGetRequestOrigin(NSTimeInterval timeout)
{
    Class requestClass = objc_getClass("SAGetRequestOrigin");
    if (!requestClass) {
        return nil;
    }

    id command = [[[requestClass alloc] init] autorelease];
    void* accuracySymbol = dlsym(RTLD_DEFAULT, "SAGetRequestOriginAccuracyHundredMetersValue");
    NSString* accuracy = accuracySymbol ? *((NSString**)accuracySymbol) : nil;
    @try {
        if (accuracy) {
            ((void (*)(id, SEL, id))objc_msgSend)(command, @selector(setDesiredAccuracy:), accuracy);
        }

        ((void (*)(id, SEL, id))objc_msgSend)(command, @selector(setMaxAge:),
                                              [NSNumber numberWithDouble:AX_LOCATION_MAX_FIX_AGE]);
        ((void (*)(id, SEL, id))objc_msgSend)(command, @selector(setSearchTimeout:),
                                              [NSNumber numberWithDouble:MAX(0.5, timeout - 0.25)]);
    } @catch (NSException* e) {
        AX_LOG(@"SAGetRequestOrigin setup threw: %@", e.reason);
        return nil;
    }
    return command;
}

AXLocationStatus AXLocationAuthorization(void)
{
    id origin = AXServerLastRequestOrigin(NULL);
    if (origin && !AXLocationFromRequestOrigin(origin, 0)) {
        AXLocationStatus status = AXLocationStatusFromRequestOrigin(origin);
        if (status == AXLocationStatusDenied || status == AXLocationStatusDisabled) {
            return status;
        }
    }

    return AXLocationStatusAvailable;
}

void AXLocationRequest(NSTimeInterval timeout, void (^completion)(CLLocation*, AXLocationStatus))
{
    if (!completion) {
        return;
    }

    if (timeout <= 0) {
        timeout = 8.0;
    }

    void (^done)(CLLocation*, AXLocationStatus) = [[completion copy] autorelease];
    void (^finish)(CLLocation*, AXLocationStatus) = ^(CLLocation* location, AXLocationStatus status) {
        dispatch_async(dispatch_get_main_queue(), ^{
            done(location, status);
        });
    };

    NSTimeInterval sinceReported = 0;
    id origin = AXServerLastRequestOrigin(&sinceReported);
    CLLocation* location = AXLocationFromRequestOrigin(origin, sinceReported);
    NSTimeInterval age = -1;
    if (AXLocationFixIsUsable(location, &age)) {
        AX_LOG(@"using the client's request origin (fix age %.0fs)", age);
        finish(location, AXLocationStatusAvailable);
        return;
    }

    if (origin && !location) {
        AXLocationStatus status = AXLocationStatusFromRequestOrigin(origin);
        if (status == AXLocationStatusDenied || status == AXLocationStatusDisabled) {
            finish(nil, status);
            return;
        }
    }

    id command = AXLocationNewGetRequestOrigin(timeout);
    if (!command) {
        finish(nil, AXLocationStatusUnavailable);
        return;
    }

    AX_LOG(@"asking the client for its location");
    AXServerSendCommand(command, timeout, ^(id reply) {
        if (!reply) {
            finish(nil, AXLocationStatusTimeout);
            return;
        }

        CLLocation* fix = AXLocationFromRequestOrigin(reply, 0);
        if (AXLocationFixIsUsable(fix, NULL)) {
            finish(fix, AXLocationStatusAvailable);
        } else {
            finish(nil, AXLocationStatusFromRequestOrigin(reply));
        }
    });
}
