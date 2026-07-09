#import "AXWeatherIntent.h"
#import "AXWeatherSynth.h"
#import "AssistantXPluginSDK.h"
#import <objc/runtime.h>

#define AX_LOG(...) NSLog(@"[AX/Weather] " __VA_ARGS__)

// Weather.framework fetches hang or silently fail sometimes; bound the wait.
#define AX_WEATHER_UPDATE_TIMEOUT 15.0
// A cached observation older than this is refreshed before we answer.
#define AX_WEATHER_STALE_SECONDS  (30 * 60)

#pragma mark - Weather.framework interfaces (iOS 6)

@interface City : NSObject
- (NSString *)name;
- (NSString *)state;
- (id)temperature;
- (NSArray *)dayForecasts;
- (int)weatherDataAge;
- (void)update;
- (void)associateWithDelegate:(id)delegate;
- (void)disassociateWithDelegate:(id)delegate;
@end

@interface WeatherPreferences : NSObject
+ (id)sharedPreferences;
- (BOOL)isLocalWeatherEnabled;
- (id)localWeatherCity;
- (NSArray *)loadSavedCities;
@end

#pragma mark - async City update wrapper (ported from WXCityUpdateWrapper)

@protocol AXCityUpdaterDelegate <NSObject>
- (void)cityDidFinishWeatherUpdate:(id)city;
- (void)cityDidStartWeatherUpdate:(id)city;
@end

@interface AXCityUpdate : NSObject <AXCityUpdaterDelegate>
@property (nonatomic, retain) City *city;
@property (nonatomic, copy) void (^completion)(BOOL);
@property (nonatomic, assign) BOOL finished;
@end

@implementation AXCityUpdate

- (void)startWithCompletion:(void (^)(BOOL))completion {
    self.completion = completion;
    [self retain];   // keep alive across the network request
    [self.city associateWithDelegate:self];
    [self.city update];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                   (int64_t)(AX_WEATHER_UPDATE_TIMEOUT * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (!self.finished) {
            AX_LOG(@"update timed out for %@", [self.city name]);
            [self finishWithSuccess:NO];
        }
    });
}

- (void)cityDidStartWeatherUpdate:(id)city { }

- (void)cityDidFinishWeatherUpdate:(id)city {
    if (self.finished) return;
    [self finishWithSuccess:YES];
}

- (void)finishWithSuccess:(BOOL)success {
    self.finished = YES;
    [self.city disassociateWithDelegate:self];
    if (self.completion) { self.completion(success); self.completion = nil; }
    [self release];
}

- (void)dealloc {
    [_city release];
    [_completion release];
    [super dealloc];
}

@end

#pragma mark - pending disambiguation state

static NSArray *sPendingCities = nil;   // City objects from the last list
static AXWeatherView sPendingView = AXWeatherViewCurrent;
static NSString *sPendingRefId = nil;

static void AXSetPending(NSArray *cities, AXWeatherView view, NSString *refId) {
    @synchronized (@"AXWeatherPending") {
        [sPendingCities release]; sPendingCities = [cities retain];
        [sPendingRefId release];  sPendingRefId = [refId copy];
        sPendingView = view;
    }
}

static void AXClearPending(void) { AXSetPending(nil, AXWeatherViewCurrent, nil); }

#pragma mark - intent

@implementation AXWeatherIntent

- (NSInteger)priority { return 20; }

#pragma mark parsing

static AXWeatherView AXViewForText(NSString *lower) {
    static NSArray *forecastCues = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        forecastCues = [[NSArray alloc] initWithObjects:
            @"forecast", @"this week", @"next week", @"this weekend",
            @"week", @"tomorrow", @"coming days", @"rest of the week", nil];
    });
    for (NSString *cue in forecastCues) {
        if ([lower rangeOfString:cue].location != NSNotFound)
            return AXWeatherViewForecast;
    }
    return AXWeatherViewCurrent;
}

// Pull the location after " in " / " for ", trimming trailing time words.
static NSString *AXLocationForText(NSString *lower) {
    NSRange r = [lower rangeOfString:@" in "];
    if (r.location == NSNotFound) r = [lower rangeOfString:@" for "];
    if (r.location == NSNotFound) return nil;
    NSString *tail = [[lower substringFromIndex:NSMaxRange(r)]
        stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    // Strip a trailing time qualifier ("... in london tomorrow").
    for (NSString *w in @[@" tomorrow", @" today", @" this week",
                          @" this weekend", @" next week"]) {
        if ([tail hasSuffix:w])
            tail = [tail substringToIndex:tail.length - w.length];
    }
    tail = [tail stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return tail.length ? tail : nil;
}

static BOOL AXIsWeatherText(NSString *lower) {
    return [lower rangeOfString:@"weather"].location != NSNotFound
        || [lower rangeOfString:@"forecast"].location != NSNotFound
        || [lower rangeOfString:@"temperature"].location != NSNotFound
        || ([lower rangeOfString:@"rain"].location != NSNotFound
            && [lower rangeOfString:@"will"].location != NSNotFound);
}

#pragma mark city resolution

static NSArray *AXAllCities(void) {
    Class prefClass = objc_getClass("WeatherPreferences");
    if (!prefClass) { AX_LOG(@"WeatherPreferences unavailable"); return nil; }
    CFPreferencesAppSynchronize(CFSTR("com.apple.weather"));
    id prefs = [prefClass sharedPreferences];
    if (!prefs) return nil;

    NSMutableArray *all = [NSMutableArray array];
    City *local = nil;
    if ([prefs respondsToSelector:@selector(isLocalWeatherEnabled)] &&
        [prefs isLocalWeatherEnabled] &&
        [prefs respondsToSelector:@selector(localWeatherCity)]) {
        local = [prefs localWeatherCity];
        if (local) [all addObject:local];
    }
    if ([prefs respondsToSelector:@selector(loadSavedCities)]) {
        for (City *c in [prefs loadSavedCities]) {
            if (!c) continue;
            BOOL dupe = (local && [[c name] isEqualToString:[local name]]);
            if (!dupe) [all addObject:c];
        }
    }
    return all;
}

// Returns matching cities: exact-name first, else partial; empty if none.
static NSArray *AXMatchCities(NSArray *all, NSString *query) {
    if (!query) return all.count ? @[all[0]] : @[];   // no location => first city
    NSMutableArray *exact = [NSMutableArray array];
    NSMutableArray *partial = [NSMutableArray array];
    for (City *c in all) {
        NSString *name = [[c name] lowercaseString];
        NSString *state = [c respondsToSelector:@selector(state)]
            ? [[c state] lowercaseString] : nil;
        if ([name isEqualToString:query]) { [exact addObject:c]; continue; }
        if ([name rangeOfString:query].location != NSNotFound ||
            [query rangeOfString:name].location != NSNotFound ||
            (state && [state rangeOfString:query].location != NSNotFound))
            [partial addObject:c];
    }
    return exact.count ? exact : partial;
}

#pragma mark answering

// Deliver a resolved city: refresh if stale, then inject the snippet (or a
// failure utterance). Always closes the request with RequestCompleted.
+ (void)deliverCity:(City *)city view:(AXWeatherView)view refId:(NSString *)refId {
    BOOL stale = YES;
    if ([city respondsToSelector:@selector(weatherDataAge)]) {
        int age = [city weatherDataAge];
        stale = (age < 0 || age > AX_WEATHER_STALE_SECONDS);
    } else if ([city temperature]) {
        stale = NO;
    }

    void (^emit)(BOOL) = ^(BOOL ok) {
        id addViews = ok ? [AXWeatherSynth addViewsForCity:city view:view refId:refId]
                         : nil;
        if (!addViews) {
            NSString *msg = ok
                ? @"Sorry, I can't get the weather right now."
                : [NSString stringWithFormat:
                    @"Sorry, I couldn't update the weather for %@.", [city name]];
            addViews = [AXWeatherSynth failureAddViewsWithText:msg refId:refId];
        }
        if (addViews) AXInjectAceObject(addViews);
        id done = AXSynthRequestCompleted(refId);
        if (done) AXInjectAceObject(done);
    };

    // Both paths inject after responseForText: has returned the deferred
    // sentinel (so the core has armed its wait): the fresh case on the next
    // main-queue tick, the stale case from the update callback.
    if (!stale) {
        dispatch_async(dispatch_get_main_queue(), ^{ emit(YES); });
        return;
    }

    AX_LOG(@"refreshing %@ before answering", [city name]);
    AXCityUpdate *upd = [[[AXCityUpdate alloc] init] autorelease];
    upd.city = city;
    [upd startWithCompletion:^(BOOL ok) { emit(ok); }];
}

- (id)responseForText:(NSString *)text refId:(NSString *)refId {
    NSString *lower = [[text lowercaseString] stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!AXIsWeatherText(lower)) return nil;

    AXWeatherView view = AXViewForText(lower);
    NSString *query = AXLocationForText(lower);

    NSArray *all = AXAllCities();
    if (all.count == 0) {
        AXClearPending();
        return [AXWeatherSynth failureAddViewsWithText:
            @"You don't have any locations in the Weather app yet. "
            @"Add a city there and try again." refId:refId];
    }

    NSArray *matches = AXMatchCities(all, query);

    if (matches.count == 1) {
        AXClearPending();
        [AXWeatherIntent deliverCity:matches[0] view:view refId:refId];
        return AXDeferredResponseSentinel();
    }

    if (matches.count > 1) {
        AXSetPending(matches, view, refId);
        return [AXWeatherSynth disambiguationAddViewsWithCities:matches
            prompt:@"Which one?" refId:refId];
    }

    // No match for the spoken location: offer the user's cities to pick from.
    AXSetPending(all, view, refId);
    NSString *prompt = query
        ? [NSString stringWithFormat:
            @"I couldn't find %@ in your locations. Did you mean one of these?", query]
        : @"Which location?";
    return [AXWeatherSynth disambiguationAddViewsWithCities:all
        prompt:prompt refId:refId];
}

// A shown disambiguation prompt reopens the mic so the pick can be spoken.
- (BOOL)listenAfterResponse {
    @synchronized (@"AXWeatherPending") { return sPendingCities != nil; }
}

+ (BOOL)resolveDisambiguationSelectionAtIndex:(NSInteger)index {
    City *city = nil;
    AXWeatherView view;
    NSString *refId;
    @synchronized (@"AXWeatherPending") {
        if (!sPendingCities || index < 0 || index >= (NSInteger)sPendingCities.count)
            return NO;
        city = [[sPendingCities[index] retain] autorelease];
        view = sPendingView;
        refId = [[sPendingRefId retain] autorelease];
    }
    if (!refId) refId = AXInjectCurrentSpeechRefId();
    AXClearPending();
    [AXWeatherIntent deliverCity:city view:view refId:refId];
    return YES;
}

@end
