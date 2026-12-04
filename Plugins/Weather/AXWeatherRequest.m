#import "AXWeatherRequest.h"

@implementation AXWeatherRequest

@synthesize insight = _insight, view = _view, place = _place, pickedLocationID = _pickedLocationID,
            pickedTitle = _pickedTitle;

- (instancetype)init
{
    if ((self = [super init])) {
        _dayOffset = -1;
    }

    return self;
}

- (void)dealloc
{
    [_place release];
    [_pickedLocationID release];
    [_pickedTitle release];
    [super dealloc];
}

@end

static NSString* const AXWeatherPickPrefix = @"assistantx weather pick ";

static NSArray* AXWeatherViewNames(void)
{
    return @[ @"current", @"forecast" ];
}

static NSArray* AXWeatherInsightNames(void)
{
    return @[
        @"general", @"rain", @"temperature", @"sun", @"clouds", @"snow", @"fog", @"wind", @"humidity", @"sunrise",
        @"sunset", @"daylight", @"moon", @"jacket"
    ];
}

static NSString* AXHexFromString(NSString* s)
{
    NSData* data = [s dataUsingEncoding:NSUTF8StringEncoding];
    const unsigned char* bytes = (const unsigned char*)[data bytes];
    NSMutableString* hex = [NSMutableString stringWithCapacity:data.length * 2];
    for (NSUInteger i = 0; i < data.length; i++) {
        [hex appendFormat:@"%02x", bytes[i]];
    }
    return hex;
}

static int AXHexDigit(unichar c)
{
    if (c >= '0' && c <= '9') {
        return c - '0';
    }

    if (c >= 'a' && c <= 'f') {
        return c - 'a' + 10;
    }

    if (c >= 'A' && c <= 'F') {
        return c - 'A' + 10;
    }

    return -1;
}

static NSString* AXStringFromHex(NSString* hex)
{
    if (hex.length == 0 || hex.length % 2) {
        return nil;
    }

    NSMutableData* data = [NSMutableData dataWithLength:hex.length / 2];
    unsigned char* bytes = (unsigned char*)[data mutableBytes];
    for (NSUInteger i = 0; i < hex.length; i += 2) {
        int hi = AXHexDigit([hex characterAtIndex:i]);
        int lo = AXHexDigit([hex characterAtIndex:i + 1]);
        if (hi < 0 || lo < 0) {
            return nil;
        }

        bytes[i / 2] = (unsigned char)(hi * 16 + lo);
    }
    NSString* s = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
    return s.length ? s : nil;
}

NSString* AXWeatherPickToken(AXWeatherRequest* request, NSString* locationID, NSString* title)
{
    NSArray* views = AXWeatherViewNames();
    NSArray* insights = AXWeatherInsightNames();
    AXWeatherView view = request.view;
    AXWeatherInsight insight = request.insight;
    NSString* viewName = (view >= 0 && (NSUInteger)view < views.count) ? views[view] : views[0];
    NSString* insightName = (insight >= 0 && (NSUInteger)insight < insights.count) ? insights[insight] : insights[0];
    NSString* details = [NSString stringWithFormat:@"%ld%d%ld%ld%ld", (long)MIN(MAX(request.dayOffset + 1, 0), 9),
                                                   request.tonight ? 1 : 0, (long)request.extreme, (long)request.sunAsk,
                                                   (long)request.moonAsk];
    BOOL byID = locationID.length > 0;
    NSString* city = byID ? locationID : (title ?: @"");
    return [NSString stringWithFormat:@"%@%@ %@ %@ %@ %@", AXWeatherPickPrefix, viewName, insightName, details,
                                      byID ? @"id" : @"title", AXHexFromString(city)];
}

AXWeatherRequest* AXWeatherRequestFromPickToken(NSString* text)
{
    NSString* t =
        [[text lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (![t hasPrefix:AXWeatherPickPrefix]) {
        return nil;
    }

    NSArray* parts = [[t substringFromIndex:AXWeatherPickPrefix.length] componentsSeparatedByString:@" "];
    if (parts.count != 5) {
        return nil;
    }

    NSUInteger view = [AXWeatherViewNames() indexOfObject:parts[0]];
    NSUInteger insight = [AXWeatherInsightNames() indexOfObject:parts[1]];
    NSString* details = parts[2];
    BOOL byID = [parts[3] isEqualToString:@"id"];
    if (view == NSNotFound || insight == NSNotFound || details.length != 5 ||
        (!byID && ![parts[3] isEqualToString:@"title"])) {
        return nil;
    }
    NSString* city = AXStringFromHex(parts[4]);
    if (!city) {
        return nil;
    }

    AXWeatherRequest* request = [[[AXWeatherRequest alloc] init] autorelease];
    request.view = (AXWeatherView)view;
    request.insight = (AXWeatherInsight)insight;
    request.dayOffset = [details characterAtIndex:0] - '0' - 1;
    request.tonight = [details characterAtIndex:1] == '1';
    request.extreme = (AXWeatherExtreme)([details characterAtIndex:2] - '0');
    request.sunAsk = (AXWeatherSunAsk)([details characterAtIndex:3] - '0');
    request.moonAsk = (AXWeatherMoonAsk)([details characterAtIndex:4] - '0');
    request.place = [city lowercaseString];
    if (byID) {
        request.pickedLocationID = city;
    } else {
        request.pickedTitle = city;
    }

    return request;
}
