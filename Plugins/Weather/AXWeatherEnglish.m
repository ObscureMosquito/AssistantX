#import "AXWeatherEnglish.h"
#import "AssistantXPluginSDK.h"

static BOOL AXAsksSunrise(NSString* text)
{
    return AXTextHasAnyPhrase(text, @[
        @"sunrise", @"sunrises", @"sun rise", @"sun rises", @"sun rising", @"sun rose", @"sun risen", @"sun come up",
        @"sun comes up", @"sun coming up", @"sun came up", @"dawn", @"daybreak", @"first light", @"get light",
        @"gets light", @"getting light"
    ]);
}

static BOOL AXAsksSunset(NSString* text)
{
    return AXTextHasAnyPhrase(text, @[
        @"sunset", @"sunsets", @"sundown", @"sun set", @"sun sets", @"sun setting", @"sun go down", @"sun goes down",
        @"sun going down", @"sun went down", @"sun gone down", @"dusk", @"nightfall", @"get dark", @"gets dark",
        @"getting dark"
    ]);
}

static BOOL AXAsksSunUp(NSString* text)
{
    return AXTextHasAnyPhrase(text, @[
        @"is the sun up", @"is the sun out", @"is the sun down", @"is it dark out", @"is it dark outside",
        @"is it light out", @"is it light outside", @"is it still light", @"is it still dark", @"is it daytime",
        @"is it nighttime"
    ]);
}

static BOOL AXAsksDaylight(NSString* text)
{
    return AXTextHasAnyPhrase(text, @[
        @"daylight", @"hours of light", @"hours of sunlight", @"how long is the day", @"how long is today",
        @"how long will the day be", @"length of the day", @"day length"
    ]);
}

static BOOL AXAsksMoon(NSString* text, AXWeatherMoonAsk* ask)
{
    if (!AXTextHasAnyPhrase(text, @[ @"moon", @"moons", @"moon's", @"lunar" ])) {
        return NO;
    }

    BOOL when = AXTextHasAnyPhrase(text, @[ @"when", @"when's", @"next", @"what day", @"what date", @"how long" ]);
    if (AXTextHasPhrase(text, @"new moon")) {
        *ask = AXWeatherMoonAskNextNew;
    } else if (AXTextHasPhrase(text, @"full moon") && when) {
        *ask = AXWeatherMoonAskNextFull;
    } else if (AXTextHasPhrase(text, @"full moon")) {
        *ask = AXWeatherMoonAskFullTonight;
    } else {
        *ask = AXWeatherMoonAskPhase;
    }

    return YES;
}

static AXWeatherInsight AXInsightForText(NSString* text)
{
    if (AXAsksSunUp(text)) {
        return AXWeatherInsightSunset;
    }

    if (AXAsksSunrise(text)) {
        return AXWeatherInsightSunrise;
    }

    if (AXAsksSunset(text)) {
        return AXWeatherInsightSunset;
    }

    if (AXAsksDaylight(text)) {
        return AXWeatherInsightDaylight;
    }

    if (AXTextHasAnyPhrase(text, @[
            @"jacket", @"jackets", @"coat", @"coats", @"sweater", @"jumper", @"hoodie", @"scarf", @"bundle up",
            @"dress warm", @"dress warmly", @"wrap up warm", @"what should i wear", @"what to wear", @"what do i wear",
            @"wear today", @"wear tomorrow", @"shorts"
        ])) {
        return AXWeatherInsightJacket;
    }
    if (AXTextHasAnyPhrase(text, @[
            @"snow", @"snows", @"snowing", @"snowy", @"snowfall", @"snowstorm", @"sleet", @"blizzard", @"flurries",
            @"hail", @"hailing"
        ])) {
        return AXWeatherInsightSnow;
    }
    if (AXTextHasAnyPhrase(text, @[
            @"rain",         @"rains",         @"rained",    @"raining",    @"rainy",   @"rainfall", @"rainstorm",
            @"rainstorms",   @"raincoat",      @"drizzle",   @"drizzling",  @"pouring", @"shower",   @"showers",
            @"showery",      @"umbrella",      @"umbrellas", @"storm",      @"storms",  @"stormy",   @"thunder",
            @"thunderstorm", @"thunderstorms", @"lightning", @"wet outside"
        ])) {
        return AXWeatherInsightRain;
    }
    if (AXTextHasAnyPhrase(text, @[ @"fog", @"foggy", @"mist", @"misty", @"haze", @"hazy", @"smog" ])) {
        return AXWeatherInsightFog;
    }

    if (AXTextHasAnyPhrase(
            text, @[ @"wind", @"winds", @"windy", @"breezy", @"breeze", @"gusts", @"gusty", @"blowing outside" ])) {
        return AXWeatherInsightWind;
    }
    if (AXTextHasAnyPhrase(text, @[ @"humidity", @"humid", @"muggy", @"sticky outside" ])) {
        return AXWeatherInsightHumidity;
    }

    if (AXTextHasAnyPhrase(text, @[
            @"temperature",  @"temperatures", @"how hot",          @"how cold",
            @"how warm",     @"how chilly",   @"is it hot",        @"is it cold",
            @"is it warm",   @"is it chilly", @"is it freezing",   @"is it hotter",
            @"is it colder", @"is it warmer", @"be hot",           @"be cold",
            @"be warm",      @"be chilly",    @"be freezing",      @"get hot",
            @"get cold",     @"get warm",     @"freezing outside", @"cold outside",
            @"hot outside",  @"warm outside", @"the high",         @"the low",
            @"high today",   @"low today",    @"high tomorrow",    @"low tomorrow",
            @"highs",        @"lows",         @"degrees",          @"heat outside"
        ])) {
        return AXWeatherInsightTemperature;
    }
    if (AXTextHasAnyPhrase(text, @[
            @"sunny", @"sunshine", @"clear sky", @"clear skies", @"sunglasses", @"sunscreen", @"sun cream", @"suncream",
            @"sunblock", @"sun block"
        ])) {
        return AXWeatherInsightSun;
    }
    if (AXTextHasAnyPhrase(
            text, @[ @"cloud", @"clouds", @"cloudy", @"cloudier", @"overcast", @"grey outside", @"gray outside" ])) {
        return AXWeatherInsightClouds;
    }
    return AXWeatherInsightGeneral;
}

static AXWeatherExtreme AXExtremeForText(NSString* text)
{
    if (AXTextHasAnyPhrase(text, @[
            @"high", @"highs", @"highest", @"max", @"maximum", @"how hot will it get", @"how warm will it get",
            @"how hot will it be", @"how warm will it be"
        ])) {
        return AXWeatherExtremeHigh;
    }
    if (AXTextHasAnyPhrase(text, @[
            @"low", @"lows", @"lowest", @"min", @"minimum", @"overnight", @"how cold will it get",
            @"how cold will it be", @"how chilly will it get"
        ])) {
        return AXWeatherExtremeLow;
    }
    return AXWeatherExtremeNone;
}

static AXWeatherSunAsk AXSunAskForText(NSString* text)
{
    if (AXAsksSunUp(text)) {
        return AXWeatherSunAskAlready;
    }

    if (AXTextHasAnyPhrase(text, @[
            @"how long until", @"how long till", @"how long before", @"how long to", @"how much time until",
            @"how much time till", @"how much time before", @"how many hours until", @"how many minutes until",
            @"how many hours till", @"how many minutes till", @"time left until", @"time until"
        ])) {
        return AXWeatherSunAskUntil;
    }
    if (AXTextHasAnyPhrase(text, @[
            @"has the sun", @"did the sun", @"is the sun", @"already", @"yet", @"is it dark", @"has it gotten dark",
            @"has it got dark"
        ])) {
        return AXWeatherSunAskAlready;
    }
    return AXWeatherSunAskWhen;
}

static NSInteger AXDayForText(NSString* text, BOOL* tonight)
{
    *tonight = AXTextHasAnyPhrase(
        text, @[ @"tonight", @"tonight's", @"this evening", @"overnight", @"tomorrow night", @"tomorrow evening" ]);
    if (AXTextHasPhrase(text, @"day after tomorrow")) {
        return 2;
    }

    if (AXTextHasAnyPhrase(text, @[ @"tomorrow", @"tomorrow's" ])) {
        return 1;
    }

    if (AXTextHasAnyPhrase(
            text,
            @[ @"today", @"today's", @"tonight", @"tonight's", @"this morning", @"this afternoon", @"this evening" ])) {
        return 0;
    }
    NSInteger today = [[NSCalendar currentCalendar] components:NSWeekdayCalendarUnit fromDate:[NSDate date]].weekday;
    NSArray* names = @[ @"sunday", @"monday", @"tuesday", @"wednesday", @"thursday", @"friday", @"saturday" ];
    for (NSUInteger i = 0; i < names.count; i++) {
        if (!AXTextHasAnyPhrase(text, @[ names[i], [names[i] stringByAppendingString:@"'s"] ])) {
            continue;
        }

        return ((NSInteger)i + 1 - today + 7) % 7;
    }
    if (AXTextHasAnyPhrase(text, @[ @"this weekend", @"the weekend", @"weekend" ])) {
        return today == 1 ? 0 : (7 - today) % 7;
    }

    return -1;
}

static AXWeatherView AXViewForText(NSString* text, NSInteger day)
{
    if (day >= 1) {
        return AXWeatherViewForecast;
    }

    return AXTextHasAnyPhrase(text,
                              @[
                                  @"forecast", @"forecasts", @"this week", @"next week", @"week", @"week's", @"weekend",
                                  @"weekend's", @"weekends", @"coming days", @"rest of the week", @"will it",
                                  @"going to", @"later", @"tonight", @"tonight's", @"umbrella", @"umbrellas"
                              ])
               ? AXWeatherViewForecast
               : AXWeatherViewCurrent;
}

static NSString* AXPlaceForText(NSString* text)
{
    NSString* tail = AXTextAfterPhrase(text, @"in");
    if (!tail) {
        tail = AXTextAfterPhrase(text, @"for");
    }

    if (!tail) {
        return nil;
    }

    NSArray* whens = @[
        @"the day after tomorrow",
        @"right now",
        @"at the moment",
        @"this weekend",
        @"next week",
        @"this week",
        @"this morning",
        @"this afternoon",
        @"this evening",
        @"tomorrow night",
        @"tomorrow",
        @"today",
        @"tonight",
        @"now",
        @"currently",
        @"later",
        @"yet",
        @"already",
        @"on sunday",
        @"on monday",
        @"on tuesday",
        @"on wednesday",
        @"on thursday",
        @"on friday",
        @"on saturday",
        @"sunday",
        @"monday",
        @"tuesday",
        @"wednesday",
        @"thursday",
        @"friday",
        @"saturday",
        @"the weekend"
    ];
    for (BOOL trimmed = YES; trimmed;) {
        trimmed = NO;
        for (NSString* w in whens) {
            NSString* suffix = [@" " stringByAppendingString:w];
            if ([tail hasSuffix:suffix]) {
                tail = [tail substringToIndex:tail.length - suffix.length];
                trimmed = YES;
            } else if ([tail isEqualToString:w]) {
                return nil;
            }
        }
    }
    tail = [tail stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([tail hasPrefix:@"the "] || [tail hasPrefix:@"a "] || [tail hasPrefix:@"an "]) {
        return nil;
    }

    return tail.length ? tail : nil;
}

static BOOL AXMeansCurrentLocation(NSString* place)
{
    return place && [@[
               @"here", @"this location", @"the current location", @"current location", @"my location",
               @"my current location", @"my area", @"this area"
           ] containsObject:place];
}

static BOOL AXIsWeatherText(NSString* text, AXWeatherInsight insight)
{
    return AXTextHasAnyPhrase(text, @[ @"weather", @"forecast", @"forecasts" ]) ||
           AXTextHasAnyPhrase(text,
                              @[
                                  @"what's it like outside", @"what is it like outside", @"what's it like out",
                                  @"how is it outside", @"how's it outside", @"conditions outside", @"is it nice out",
                                  @"is it nice outside", @"nice day out"
                              ]) ||
           insight != AXWeatherInsightGeneral;
}

@implementation AXWeatherEnglish

- (id)requestForText:(NSString*)text
{
    NSString* lower =
        [[text lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (AXTextHasAnyPhrase(lower, @[
            @"remind", @"reminder", @"reminders", @"alarm", @"alarms", @"timer", @"timers", @"wake me", @"note",
            @"notes"
        ])) {
        return nil;
    }

    AXWeatherRequest* request = [[[AXWeatherRequest alloc] init] autorelease];
    AXWeatherMoonAsk moonAsk = AXWeatherMoonAskPhase;
    if (AXAsksMoon(lower, &moonAsk)) {
        request.insight = AXWeatherInsightMoon;
        request.moonAsk = moonAsk;
        return request;
    }

    AXWeatherInsight insight = AXInsightForText(lower);
    if (!AXIsWeatherText(lower, insight)) {
        return nil;
    }

    BOOL tonight = NO;
    request.insight = insight;
    request.dayOffset = AXDayForText(lower, &tonight);
    request.tonight = tonight;
    request.view = AXViewForText(lower, request.dayOffset);
    if (insight == AXWeatherInsightTemperature) {
        request.extreme = AXExtremeForText(lower);
    }

    if (insight == AXWeatherInsightSunrise || insight == AXWeatherInsightSunset) {
        request.sunAsk = AXSunAskForText(lower);
    }

    NSString* place = AXPlaceForText(lower);
    request.place = AXMeansCurrentLocation(place) ? nil : place;
    return request;
}

@end
