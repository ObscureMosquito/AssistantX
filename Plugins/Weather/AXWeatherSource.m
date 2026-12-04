#import "AXWeatherSource.h"
#import "AssistantXPluginSDK.h"
#import <CoreLocation/CoreLocation.h>
#import <objc/runtime.h>
#import <objc/message.h>

#define AX_LOG(...) AXPluginLogf("Weather", __VA_ARGS__)

extern void CFPreferencesFlushCaches(void) __attribute__((weak_import));

@interface City (AXWeatherSource)
- (NSDate*)updateTime;
- (float)latitude;
- (float)longitude;
- (void)setIsLocalWeatherCity:(BOOL)local;
- (void)update;
- (void)associateWithDelegate:(id)delegate;
- (void)disassociateWithDelegate:(id)delegate;
@end

@interface WeatherPreferences : NSObject
+ (id)sharedPreferences;
+ (void)clearSharedPreferences;
- (BOOL)isLocalWeatherEnabled;
- (City*)localWeatherCity;
- (NSArray*)loadSavedCities;
@end

@interface WeatherUpdateController : NSObject
+ (id)sharedWeatherUpdateController;
- (void)weatherInformationForLocation:(CLLocation*)location
                withCompletionHandler:(void (^)(City* city, id error))completion;
@end

@interface LocationUpdater : NSObject
+ (id)sharedLocationUpdater;
- (void)updateWeatherForLocation:(CLLocation*)location city:(City*)city;
@end

static WeatherPreferences* AXFreshWeatherPreferences(void)
{
    Class prefClass = objc_getClass("WeatherPreferences");
    if (!prefClass) {
        AX_LOG(@"WeatherPreferences unavailable");
        return nil;
    }

    if (CFPreferencesFlushCaches) {
        CFPreferencesFlushCaches();
    }

    CFPreferencesAppSynchronize(CFSTR("com.apple.weather"));
    if ([prefClass respondsToSelector:@selector(clearSharedPreferences)]) {
        [prefClass clearSharedPreferences];
    }

    return [prefClass sharedPreferences];
}

static City* AXLocalCityOf(WeatherPreferences* prefs)
{
    if (![prefs respondsToSelector:@selector(isLocalWeatherEnabled)] || ![prefs isLocalWeatherEnabled] ||
        ![prefs respondsToSelector:@selector(localWeatherCity)]) {
        return nil;
    }
    return [[[prefs localWeatherCity] retain] autorelease];
}

static id AXPreferencesLock(void)
{
    static id lock = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        lock = [[NSObject alloc] init];
    });
    return lock;
}

NSArray* AXWeatherCities(City** localCity)
{
    @synchronized(AXPreferencesLock()) {
        WeatherPreferences* prefs = AXFreshWeatherPreferences();
        if (localCity) {
            *localCity = AXLocalCityOf(prefs);
        }

        NSArray* saved = [prefs respondsToSelector:@selector(loadSavedCities)] ? [prefs loadSavedCities] : nil;
        return [saved isKindOfClass:[NSArray class]] ? [[saved retain] autorelease] : @[];
    }
}

City* AXWeatherLocalCity(void)
{
    @synchronized(AXPreferencesLock()) {
        return AXLocalCityOf(AXFreshWeatherPreferences());
    }
}

@interface AXCityWait : NSObject
@property (nonatomic, retain) City* city;
@property (nonatomic, copy) AXNetworkFinishBlock finish;
@end

@implementation AXCityWait

- (void)cityDidStartWeatherUpdate:(id)city
{
}

- (void)cityDidFinishWeatherUpdate:(id)city
{
    AXNetworkFinishBlock finish = [[self.finish retain] autorelease];
    self.finish = nil;
    if (finish) {
        finish(self.city, nil);
    }
}

- (void)dealloc
{
    [_city release];
    [_finish release];
    [super dealloc];
}

@end

static void AXWaitForCity(City* city, NSTimeInterval timeout, void (^start)(AXNetworkFinishBlock finish),
                          void (^done)(AXNetworkOperationResult status, id error))
{
    AXCityWait* wait = [[[AXCityWait alloc] init] autorelease];
    wait.city = city;
    AXPerformNetworkOperation(
        timeout,
        ^(AXNetworkFinishBlock finish) {
            wait.finish = finish;
            [city associateWithDelegate:wait];
            start(finish);
        },
        ^(id result, id error, AXNetworkOperationResult status) {
            wait.finish = nil;
            @try {
                [city disassociateWithDelegate:wait];
            } @catch (NSException* exception) {
                AX_LOG(@"disassociate threw for %@: %@", [city name], exception.reason);
            }
            if (status != AXNetworkOperationSucceeded) {
                AX_LOG(@"update for %@ ended: status %ld, %@", [city name], (long)status, error ?: @"no error");
            }

            done(status, error);
        });
}

static BOOL AXCityIsUpdating(City* city)
{
    SEL sel = @selector(_isUpdating);
    return [city respondsToSelector:sel] && ((BOOL (*)(id, SEL))objc_msgSend)(city, sel);
}

void AXWeatherUpdateCity(City* city, NSTimeInterval timeout, void (^done)(void))
{
    AXWaitForCity(
        city, timeout,
        ^(AXNetworkFinishBlock finish) {
            [city update];
            if (!AXCityIsUpdating(city)) {
                finish(city, nil);
            }
        },
        ^(AXNetworkOperationResult status, id error) {
            if (done) {
                done();
            }
        });
}

static id AXFailureReason(AXNetworkOperationResult status, id error)
{
    if (error) {
        return error;
    }

    switch (status) {
    case AXNetworkOperationSucceeded:
        return nil;
    case AXNetworkOperationUnavailable:
        return @"offline";
    case AXNetworkOperationTimedOut:
        return @"timeout";
    default:
        return @"weather update failed";
    }
}

static void AXFetchWithController(CLLocation* location, NSTimeInterval timeout, void (^done)(City*, id))
{
    CFAbsoluteTime asked = CFAbsoluteTimeGetCurrent();
    AXPerformNetworkOperation(
        timeout,
        ^(AXNetworkFinishBlock finish) {
            Class cls = objc_getClass("WeatherUpdateController");
            id controller = [cls respondsToSelector:@selector(sharedWeatherUpdateController)]
                                ? [cls sharedWeatherUpdateController]
                                : nil;
            if (![controller respondsToSelector:@selector(weatherInformationForLocation:withCompletionHandler:)]) {
                finish(nil, @"WeatherUpdateController unavailable");
                return;
            }

            AX_LOG(@"asking Weather.framework for %.4f, %.4f", location.coordinate.latitude,
                   location.coordinate.longitude);
            [controller weatherInformationForLocation:location withCompletionHandler:^(City* city, id error) {
                AX_LOG(@"Weather.framework answered after %.1fs: %@%@", CFAbsoluteTimeGetCurrent() - asked,
                       [city name] ?: @"no city",
                       error ? [@", error " stringByAppendingString:[error description]] : @"");
                finish(city, error ?: (city ? nil : @"no weather returned"));
            }];
        },
        ^(id result, id error, AXNetworkOperationResult status) {
            City* city = [result isKindOfClass:objc_getClass("City")] ? (City*)result : nil;
            done(city, AXFailureReason(status, error));
        });
}

static void AXFetchWithUpdater(CLLocation* location, NSTimeInterval timeout, void (^done)(City*, id))
{
    Class cityClass = objc_getClass("City");
    Class updaterClass = objc_getClass("LocationUpdater");
    if (!cityClass || ![updaterClass respondsToSelector:@selector(sharedLocationUpdater)]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            done(nil, @"LocationUpdater unavailable");
        });
        return;
    }

    City* city = [[[cityClass alloc] init] autorelease];
    if ([city respondsToSelector:@selector(setIsLocalWeatherCity:)]) {
        [city setIsLocalWeatherCity:YES];
    }

    AXWaitForCity(
        city, timeout,
        ^(AXNetworkFinishBlock finish) {
            [[updaterClass sharedLocationUpdater] updateWeatherForLocation:location city:city];
        },
        ^(AXNetworkOperationResult status, id error) {
            done(city, AXFailureReason(status, error));
        });
}

void AXWeatherFetchLocation(CLLocation* location, NSTimeInterval timeout, void (^done)(City* city, id error))
{
    if (AXRunningOnOrAfterIOS(6, 0, 0)) {
        AXFetchWithController(location, timeout, done);
    } else {
        AXFetchWithUpdater(location, timeout, done);
    }
}

NSTimeInterval AXCityDataAge(City* city)
{
    if ([city respondsToSelector:@selector(updateTime)]) {
        NSDate* upd = [city updateTime];
        if ([upd isKindOfClass:[NSDate class]]) {
            NSTimeInterval age = -[upd timeIntervalSinceNow];
            return age > 0 ? age : 0;
        }
    }

    return -1;
}

CLLocation* AXCityLocation(City* city)
{
    if (![city respondsToSelector:@selector(latitude)] || ![city respondsToSelector:@selector(longitude)]) {
        return nil;
    }

    CLLocationDegrees latitude = (CLLocationDegrees)[city latitude];
    CLLocationDegrees longitude = (CLLocationDegrees)[city longitude];
    CLLocationCoordinate2D coordinate = CLLocationCoordinate2DMake(latitude, longitude);
    if (!CLLocationCoordinate2DIsValid(coordinate) || (latitude == 0.0 && longitude == 0.0)) {
        return nil;
    }

    return [[[CLLocation alloc] initWithLatitude:latitude longitude:longitude] autorelease];
}

BOOL AXCityNumber(id city, NSString* key, double* out)
{
    SEL sel = NSSelectorFromString(key);
    if (![city respondsToSelector:sel]) {
        return NO;
    }

    NSMethodSignature* sig = [city methodSignatureForSelector:sel];
    if (!sig || sig.numberOfArguments != 2) {
        return NO;
    }

    switch (sig.methodReturnType[0]) {
    case 'f':
        *out = ((float (*)(id, SEL))objc_msgSend)(city, sel);
        return YES;
    case 'd':
        *out = ((double (*)(id, SEL))objc_msgSend)(city, sel);
        return YES;
    case 'i':
    case 'l':
    case 's':
        *out = ((long (*)(id, SEL))objc_msgSend)(city, sel);
        return YES;
    case 'I':
    case 'L':
    case 'S':
    case 'Q':
    case 'q':
        *out = ((unsigned long (*)(id, SEL))objc_msgSend)(city, sel);
        return YES;
    case '@': {
        id value = ((id (*)(id, SEL))objc_msgSend)(city, sel);
        if (![value respondsToSelector:@selector(doubleValue)]) {
            return NO;
        }

        if ([value isKindOfClass:[NSString class]] && ![(NSString*)value length]) {
            return NO;
        }

        *out = [value doubleValue];
        return YES;
    }
    default:
        return NO;
    }
}

NSInteger AXCityConditionCode(id city)
{
    if (!city) {
        return -1;
    }

    if (AXRunningOnOrAfterIOS(7, 0, 0)) {
        if ([city respondsToSelector:@selector(conditionCode)]) {
            return (NSInteger)((int (*)(id, SEL))objc_msgSend)(city, @selector(conditionCode));
        }

        if ([city respondsToSelector:@selector(icon)]) {
            return (NSInteger)((unsigned (*)(id, SEL))objc_msgSend)(city, @selector(icon));
        }
    } else {
        if ([city respondsToSelector:@selector(bigIcon)]) {
            return (NSInteger)((unsigned (*)(id, SEL))objc_msgSend)(city, @selector(bigIcon));
        }
    }

    if ([city respondsToSelector:@selector(bigIcon)]) {
        return (NSInteger)((unsigned (*)(id, SEL))objc_msgSend)(city, @selector(bigIcon));
    }

    if ([city respondsToSelector:@selector(conditionCode)]) {
        return (NSInteger)((int (*)(id, SEL))objc_msgSend)(city, @selector(conditionCode));
    }

    if ([city respondsToSelector:@selector(icon)]) {
        return (NSInteger)((unsigned (*)(id, SEL))objc_msgSend)(city, @selector(icon));
    }

    return -1;
}

static NSString* AXHourlyForecastString(id forecast, SEL accessor)
{
    if (![forecast respondsToSelector:accessor]) {
        return nil;
    }

    @try {
        NSString* s = ((NSString * (*)(id, SEL)) objc_msgSend)(forecast, accessor);
        if ([s isKindOfClass:[NSString class]] && s.length) {
            return s;
        }
    } @catch (NSException* e) {
        AX_LOG(@"%@ threw: %@", NSStringFromSelector(accessor), e.reason);
    }
    return nil;
}

static NSInteger AXHourFromTimeString(NSString* time)
{
    if (!time.length) {
        return -1;
    }

    NSRange colon = [time rangeOfString:@":"];
    NSInteger hour = (colon.location != NSNotFound)
                         ? [[time substringToIndex:colon.location] integerValue]
                         : (time.length > 2 ? [time integerValue] / 100 : [time integerValue]);
    return (hour >= 0 && hour <= 23) ? hour : -1;
}

NSInteger AXHourlyForecastHour(id forecast)
{
    if (!forecast) {
        return -1;
    }

    SEL accessor = AXRunningOnOrAfterIOS(7, 0, 0) ? @selector(time) : @selector(time24Hour);
    NSInteger hour = AXHourFromTimeString(AXHourlyForecastString(forecast, accessor));
    if (hour >= 0) {
        return hour;
    }

    SEL other = (accessor == @selector(time)) ? @selector(time24Hour) : @selector(time);
    return AXHourFromTimeString(AXHourlyForecastString(forecast, other));
}

NSString* AXHourlyForecastTemperature(id forecast)
{
    if (!forecast) {
        return nil;
    }

    SEL accessor = AXRunningOnOrAfterIOS(7, 0, 0) ? @selector(detail) : @selector(temperature);
    NSString* temp = AXHourlyForecastString(forecast, accessor);
    if (temp) {
        return temp;
    }

    SEL other = (accessor == @selector(detail)) ? @selector(temperature) : @selector(detail);
    return AXHourlyForecastString(forecast, other);
}
