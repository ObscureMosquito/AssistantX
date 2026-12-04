#import "AXStocksSynth.h"
#import "AXStocksSource.h"
#import "AssistantXPluginSDK.h"

#define AX_LOG(...) AXPluginLogf("Stocks", __VA_ARGS__)

static NSString* AXStockYearRange(id stock)
{
    NSString* low = AXStockStringValue(stock, @selector(yearLow));
    NSString* high = AXStockStringValue(stock, @selector(yearHigh));
    if (low.length == 0 || high.length == 0) {
        return @"";
    }

    return [NSString stringWithFormat:@"%@ - %@", low, high];
}

@implementation AXStocksSynth

+ (id)stockObjectForStock:(id)stock
{
    id object = AXCreateSAObject(@"SAStockObject");
    if (!object) {
        return nil;
    }

    // The Siri cell calls -stringValue here and a string crashes SiriViewService
    struct
    {
        SEL getter;
        NSString* key;
    } strings[] = {
        {@selector(symbol), @"symbol"},
        {@selector(exchange), @"exchange"},
        {@selector(marketcap), @"marketCap"},
        {@selector(infoURL), @"link"},
    };
    for (NSUInteger i = 0; i < sizeof(strings) / sizeof(strings[0]); i++) {
        NSString* value = AXStockStringValue(stock, strings[i].getter);
        if (value.length) {
            [object setValue:value forKey:strings[i].key];
        }
    }

    struct
    {
        SEL getter;
        NSString* key;
    } numbers[] = {
        {@selector(price), @"price"},
        {@selector(change), @"change"},
        {@selector(open), @"open"},
        {@selector(high), @"high"},
        {@selector(low), @"low"},
        {@selector(volume), @"volume"},
        {@selector(averageVolume), @"averageDailyVolume"},
        {@selector(peRatio), @"peRatio"},
        {@selector(dividendYield), @"dividendYield"},
    };
    for (NSUInteger i = 0; i < sizeof(numbers) / sizeof(numbers[0]); i++) {
        NSNumber* value = AXStockNumberValue(stock, numbers[i].getter);
        if (value) {
            [object setValue:value forKey:numbers[i].key];
        }
    }

    NSString* name = AXStockStringValue(stock, @selector(shortCompanyName));
    if (name.length == 0) {
        name = AXStockStringValue(stock, @selector(companyName));
    }

    if (name.length) {
        [object setValue:name forKey:@"name"];
    }

    NSNumber* percent = AXStockChangePercent(stock);
    if (percent) {
        [object setValue:percent forKey:@"changePercent"];
    }

    NSString* range = AXStockYearRange(stock);
    if (range.length) {
        [object setValue:range forKey:@"yearRange"];
    }

    return object;
}

+ (id)requestObjectWithType:(NSString*)requestType
{
    if (requestType.length == 0) {
        return nil;
    }

    id request = AXCreateSAObject(@"SAStockRequest");
    if (!request) {
        return nil;
    }

    [request setValue:requestType forKey:@"requestType"];
    return request;
}

+ (id)snippetForStocks:(NSArray*)stocks requestType:(NSString*)requestType
{
    @try {
        NSMutableArray* objects = [NSMutableArray arrayWithCapacity:stocks.count];
        for (id stock in stocks) {
            if (!AXStockHasQuote(stock)) {
                continue;
            }

            id object = [self stockObjectForStock:stock];
            if (object) {
                [objects addObject:object];
            }
        }
        if (objects.count == 0) {
            return nil;
        }

        if (objects.count > 1) {
            for (id object in objects) {
                [object setValue:@"COMPARE" forKey:@"displayStyle"];
            }
        }

        id request = [self requestObjectWithType:requestType];
        if (request) {
            for (id object in objects) {
                [object setValue:@[ request ] forKey:@"requests"];
            }
        }

        id snippet = AXCreateSAObject(@"SAStockSnippet");
        if (!snippet) {
            return nil;
        }

        [snippet setValue:objects forKey:@"stocks"];
        return snippet;
    } @catch (NSException* exception) {
        AX_LOG(@"snippet build threw (%@), fallback used", exception.reason);
        return nil;
    }
}

+ (id)addViewsForStocks:(NSArray*)stocks refId:(NSString*)refId note:(NSString*)note requestType:(NSString*)requestType
{
    if (stocks.count == 0) {
        return nil;
    }

    id snippet = [self snippetForStocks:stocks requestType:requestType];
    if (!snippet) {
        return nil;
    }

    NSString* spoken = note.length ? note : AXLocalizedString(@"snippet.default");
    id utterance = AXBuildUtterance(spoken, spoken, @"StocksSnippet");
    if (!utterance) {
        return nil;
    }

    return AXBuildAddViews(@[ utterance, snippet ], refId, YES);
}

+ (id)failureAddViewsWithText:(NSString*)text refId:(NSString*)refId
{
    id utterance = AXBuildUtterance(text, text, @"StocksError");
    if (!utterance) {
        return nil;
    }

    return AXBuildAddViews(@[ utterance ], refId, YES);
}

@end
