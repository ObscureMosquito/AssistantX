#import "AXStocksEnglish.h"
#import "AssistantXPluginSDK.h"

static AXStockInsight AXInsightForText(NSString* lower)
{
    if (AXTextHasAnyPhrase(lower, @[
            @"p/e", @"pe ratio", @"pe ratios", @"p e ratio", @"p e ratios", @"price to earnings", @"price earnings",
            @"earnings ratio", @"earnings ratios"
        ])) {
        return AXStockInsightPERatio;
    }
    if (AXTextHasAnyPhrase(lower, @[
            @"market cap", @"market caps", @"marketcap", @"marketcaps", @"market capitalization",
            @"market capitalisation", @"how big is", @"worth"
        ])) {
        return AXStockInsightMarketCap;
    }
    if (AXTextHasAnyPhrase(lower, @[ @"dividend", @"dividends", @"yield", @"yields", @"yielding" ])) {
        return AXStockInsightDividendYield;
    }

    if (AXTextHasAnyPhrase(lower, @[ @"volume", @"volumes", @"how many shares", @"shares traded" ])) {
        return AXStockInsightVolume;
    }

    if (AXTextHasAnyPhrase(lower, @[
            @"52 week", @"52 weeks", @"52-week", @"fifty two week", @"fifty two weeks", @"year high", @"year highs",
            @"year low", @"year lows", @"yearly high", @"yearly highs", @"yearly low", @"yearly lows", @"52 wk",
            @"52 wks"
        ])) {
        return AXStockInsightYearRange;
    }
    if (AXTextHasAnyPhrase(lower, @[
            @"high today", @"low today", @"today's high", @"today's highs", @"todays high", @"todays highs",
            @"today's low", @"today's lows", @"todays low", @"todays lows", @"day's range", @"days range",
            @"today's range", @"todays range", @"daily range", @"trading range", @"trading ranges", @"high and low"
        ])) {
        return AXStockInsightDayRange;
    }
    if (AXTextHasAnyPhrase(
            lower, @[ @"open at", @"opening price", @"opening prices", @"did it open", @"open today", @"opened at" ])) {
        return AXStockInsightOpen;
    }
    if (AXTextHasAnyPhrase(lower, @[
            @"up or down", @"how is",     @"how's",   @"how are",   @"doing",   @"performing", @"performance",
            @"is it up",   @"is it down", @"went up", @"went down", @"gain",    @"gains",      @"gained",
            @"gaining",    @"loss",       @"losses",  @"lost",      @"rise",    @"rises",      @"risen",
            @"fell",       @"fallen",     @"drop",    @"drops",     @"dropped", @"dropping"
        ])) {
        return AXStockInsightDirection;
    }
    return AXStockInsightQuote;
}

static BOOL AXIsStockText(NSString* lower)
{
    return AXTextHasAnyPhrase(lower, @[
        @"stock",
        @"stocks",
        @"stock's",
        @"share price",
        @"share prices",
        @"shares",
        @"ticker",
        @"tickers",
        @"quote",
        @"quotes",
        @"nasdaq",
        @"nasdaq's",
        @"nyse",
        @"dow",
        @"dow's",
        @"s&p",
        @"s and p",
        @"market cap",
        @"market caps",
        @"market capitalization",
        @"market capitalisation",
        @"marketcap",
        @"marketcaps",
        @"p/e",
        @"pe ratio",
        @"pe ratios",
        @"dividend",
        @"dividends",
        @"the market",
        @"the market's",
        @"the markets",
        @"wall street",
        @"trading at",
        @"portfolio"
    ]);
}

static BOOL AXMeansMarketOverview(NSString* lower)
{
    return AXTextHasAnyPhrase(lower, @[
        @"the market", @"the market's", @"the markets", @"markets doing", @"market doing", @"wall street",
        @"how are stocks", @"how are the stocks", @"stock market", @"stock markets", @"my stocks", @"my portfolio",
        @"my shares"
    ]);
}

static BOOL AXAsksToChange(NSString* lower)
{
    BOOL verb = AXTextHasAnyPhrase(lower, @[
        @"add", @"remove", @"delete", @"track", @"follow", @"stop tracking", @"stop following", @"unfollow",
        @"take off", @"get rid of", @"put"
    ]);
    BOOL list = AXTextHasAnyPhrase(lower, @[
        @"my stocks", @"my stock list", @"my portfolio", @"my watchlist", @"my watch list", @"stocks app",
        @"the stocks", @"my list"
    ]);
    BOOL track =
        AXTextHasAnyPhrase(lower, @[ @"track", @"stop tracking", @"follow", @"stop following", @"unfollow" ]) &&
        AXIsStockText(lower);
    return (verb && list) || track;
}

@implementation AXStocksEnglish

- (id)requestForText:(NSString*)text
{
    NSString* lower =
        [[text lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (AXTextHasAnyPhrase(lower, @[
            @"remind", @"reminder", @"reminders", @"note", @"notes", @"alarm", @"alarms", @"timer", @"timers",
            @"wake me"
        ])) {
        return nil;
    }
    AXStocksRequest* request = [[[AXStocksRequest alloc] init] autorelease];
    request.insight = AXInsightForText(lower);
    request.readsAsStocks = AXIsStockText(lower);
    request.asksAboutMarket = AXMeansMarketOverview(lower);
    request.asksToChange = AXAsksToChange(lower);
    request.words = AXStocksWords(lower);
    return request;
}

@end
