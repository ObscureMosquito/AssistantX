#import "AXTimeSynth.h"
#import "AssistantXPluginSDK.h"

#define AX_LOG(...) NSLog(@"[AX/TimeSynth] " __VA_ARGS__)

static id AXBuildClockObjectForTimeZone(NSTimeZone *tz) {
    if (!tz) tz = [NSTimeZone localTimeZone];

    id obj = AXAceMakeObject("SAClockObject", @selector(object));
    if (!obj) return nil;

    NSString *tzName    = [tz name];
    NSString *cityName  = nil;
    NSArray  *tzParts   = [tzName componentsSeparatedByString:@"/"];
    if (tzParts.count >= 2) {
        cityName = [[tzParts lastObject]
            stringByReplacingOccurrencesOfString:@"_" withString:@" "];
    } else {
        cityName = tzName;
    }

    NSLocale *loc = [NSLocale currentLocale];
    NSString *countryName = [loc displayNameForKey:NSLocaleCountryCode
                                             value:[loc objectForKey:NSLocaleCountryCode]];
    NSString *countryCode = [loc objectForKey:NSLocaleCountryCode] ?: @"";

    @try {
        [obj setValue:cityName            forKey:@"cityName"];
        [obj setValue:cityName            forKey:@"unlocalizedCityName"];
        [obj setValue:countryName ?: @""  forKey:@"countryName"];
        [obj setValue:countryName ?: @""  forKey:@"unlocalizedCountryName"];
        [obj setValue:countryCode         forKey:@"countryCode"];
        [obj setValue:tzName              forKey:@"timezoneId"];
    } @catch (NSException *e) {
        AX_LOG(@"SAClockObject KVC failed: %@", e.reason);
        return nil;
    }

    AX_LOG(@"built SAClockObject city=%@ tz=%@", cityName, tzName);
    return obj;
}

static id AXSynthClockSnippetForTimeZone(NSTimeZone *tz) {
    id snippet = AXAceMakeObject("SAClockSnippet", @selector(snippet));
    if (!snippet) return nil;

    id clockObj = AXBuildClockObjectForTimeZone(tz);
    if (!clockObj) return nil;

    @try {
        [snippet setValue:@[ clockObj ] forKey:@"clocks"];
    } @catch (NSException *e) {
        AX_LOG(@"SAClockSnippet KVC failed: %@", e.reason);
        return nil;
    }
    return snippet;
}

id AXSynthClockResponseForTimeZone(NSTimeZone *tz,
                                   NSString *spokenText,
                                   NSString *refId) {
    if (spokenText.length == 0) return nil;

    id utterance = AXBuildUtterance(spokenText, spokenText, nil);
    if (!utterance) {
        AX_LOG(@"buildUtteranceWithText returned nil");
        return nil;
    }

    id snippet = AXSynthClockSnippetForTimeZone(tz);
    NSArray *views = snippet ? @[ utterance, snippet ] : @[ utterance ];

    id addViews = AXBuildAddViews(views, refId, NO);
    if (!addViews) {
        AX_LOG(@"buildAddViewsCommandWithViews returned nil");
        return nil;
    }
    AX_LOG(@"built clock response: spoken=\"%@\" snippet=%@",
           spokenText, snippet ? @"yes" : @"no");
    return addViews;
}

id AXSynthClockResponseForCurrentLocale(NSString *spokenText, NSString *refId) {
    return AXSynthClockResponseForTimeZone(nil, spokenText, refId);
}
