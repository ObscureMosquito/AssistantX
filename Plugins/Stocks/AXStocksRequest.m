#import "AXStocksRequest.h"

@implementation AXStocksRequest

@synthesize insight = _insight;
@synthesize readsAsStocks = _readsAsStocks;
@synthesize asksAboutMarket = _asksAboutMarket;
@synthesize words = _words;
@synthesize symbol = _symbol;

- (void)dealloc
{
    [_words release];
    [_symbol release];
    [super dealloc];
}

@end

NSArray* AXStocksWords(NSString* value)
{
    NSMutableCharacterSet* allowed = [[[NSCharacterSet alphanumericCharacterSet] mutableCopy] autorelease];
    NSArray* parts = [[value lowercaseString] componentsSeparatedByCharactersInSet:[allowed invertedSet]];
    NSMutableArray* words = [NSMutableArray array];
    for (NSString* part in parts) {
        if (part.length) {
            [words addObject:part];
        }
    }
    return words;
}

static NSString* const AXStocksPickPrefix = @"assistantx stocks pick ";

NSString* AXStocksPickQuery(NSString* symbol, AXStockInsight insight)
{
    return [NSString stringWithFormat:@"%@%ld %@", AXStocksPickPrefix, (long)insight, symbol ?: @""];
}

AXStocksRequest* AXStocksPickRequest(NSString* text)
{
    if (![text hasPrefix:AXStocksPickPrefix]) {
        return nil;
    }

    NSString* rest = [text substringFromIndex:AXStocksPickPrefix.length];
    NSRange space = [rest rangeOfString:@" "];
    if (space.location == NSNotFound) {
        return nil;
    }

    NSString* kind = [rest substringToIndex:space.location];
    NSString* symbol = [[rest substringFromIndex:NSMaxRange(space)]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSInteger insight = [kind integerValue];
    if (symbol.length == 0 || ![kind isEqualToString:[NSString stringWithFormat:@"%ld", (long)insight]] ||
        insight < AXStockInsightQuote || insight > AXStockInsightOpen) {
        return nil;
    }

    AXStocksRequest* request = [[[AXStocksRequest alloc] init] autorelease];
    request.insight = (AXStockInsight)insight;
    request.readsAsStocks = YES;
    request.symbol = symbol;
    return request;
}
