#import "AXStocksIntent.h"
#import "AXStocksNumbers.h"
#import "AXStocksEnglish.h"
#import "AXStocksRequest.h"
#import "AXStocksSource.h"
#import "AXStocksSynth.h"
#import "AssistantXPluginSDK.h"
#import <objc/message.h>
#import <math.h>

#define AX_LOG(...) AXPluginLogf("Stocks", __VA_ARGS__)

#define AX_STOCK_FRESH_SECONDS (60.0)
#define AX_STOCK_MAX_CACHE_SECONDS (24.0 * 60.0 * 60.0)
#define AX_STOCK_UPDATE_TIMEOUT (12.0)

static BOOL AXStockIsIndex(id stock)
{
    if (![stock respondsToSelector:@selector(isIndex)]) {
        return NO;
    }

    @try {
        return [(Stock*)stock isIndex];
    } @catch (NSException* exception) {
        return NO;
    }
}

static NSString* AXStockUncutName(NSString* name)
{
    if (![name hasSuffix:@"..."] && ![name hasSuffix:@"\u2026"]) {
        return name;
    }

    NSMutableArray* words = [[[name componentsSeparatedByString:@" "] mutableCopy] autorelease];
    [words removeLastObject];
    NSString* kept = [[words componentsJoinedByString:@" "]
        stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" ,"]];
    return kept.length ? kept : nil;
}

static NSString* AXStockDisplayName(id stock)
{
    NSString* name = AXStockUncutName(AXStockStringValue(stock, @selector(shortCompanyName)));
    if (name.length == 0) {
        name = AXStockUncutName(AXStockStringValue(stock, @selector(companyName)));
    }

    if (name.length == 0) {
        name = AXStockStringValue(stock, @selector(symbol));
    }

    return name.length ? name : AXLocalizedString(@"name.fallback");
}

static BOOL AXWordsContainSequence(NSArray* haystack, NSArray* needle)
{
    if (needle.count == 0 || needle.count > haystack.count) {
        return NO;
    }

    for (NSUInteger i = 0; i + needle.count <= haystack.count; i++) {
        BOOL match = YES;
        for (NSUInteger j = 0; j < needle.count; j++) {
            if (![haystack[i + j] isEqualToString:needle[j]]) {
                match = NO;
                break;
            }
        }
        if (match) {
            return YES;
        }
    }
    return NO;
}

static NSArray* AXMatchStocks(NSArray* all, NSArray* words, BOOL allowPartial)
{
    NSMutableArray* strong = [NSMutableArray array];
    NSMutableArray* partial = [NSMutableArray array];

    for (id stock in all) {
        NSString* symbol = AXStockStringValue(stock, @selector(symbol));
        NSArray* symbolWords = AXStocksWords(symbol);
        if (symbolWords.count && AXWordsContainSequence(words, symbolWords)) {
            [strong addObject:stock];
            continue;
        }

        BOOL named = NO;
        NSString* shortName = AXStockUncutName(AXStockStringValue(stock, @selector(shortCompanyName)));
        NSString* fullName = AXStockUncutName(AXStockStringValue(stock, @selector(companyName)));
        for (NSString* candidate in @[ shortName ?: @"", fullName ?: @"" ]) {
            if (candidate.length == 0) {
                continue;
            }

            NSArray* nameWords = AXStocksWords(candidate);
            if (nameWords.count && AXWordsContainSequence(words, nameWords)) {
                named = YES;
                break;
            }
        }
        if (named) {
            [strong addObject:stock];
            continue;
        }

        NSArray* shortWords = AXStocksWords(shortName.length ? shortName : fullName);
        if (shortWords.count && [words containsObject:shortWords[0]] && [shortWords[0] length] > 2) {
            [partial addObject:stock];
        }
    }
    if (strong.count) {
        return strong;
    }

    return allowPartial ? partial : @[];
}

static NSArray* AXStocksWithSymbol(NSArray* all, NSString* symbol)
{
    for (id stock in all) {
        NSString* candidate = AXStockStringValue(stock, @selector(symbol));
        if (candidate.length && [candidate caseInsensitiveCompare:symbol] == NSOrderedSame) {
            return @[ stock ];
        }
    }
    return @[];
}

typedef NS_ENUM(NSInteger, AXStockMove) {
    AXStockMoveUnknown = 0,
    AXStockMoveUnchanged,
    AXStockMoveUp,
    AXStockMoveDown,
};

static AXStockMove AXStockChange(id stock, NSString** outAmount)
{
    *outAmount = nil;
    BOOL haveFlags =
        [stock respondsToSelector:@selector(changeIsZero)] && [stock respondsToSelector:@selector(changeIsNegative)];
    BOOL isZero = NO, isNegative = NO;
    if (haveFlags) {
        @try {
            isZero = [(Stock*)stock changeIsZero];
            isNegative = [(Stock*)stock changeIsNegative];
        } @catch (NSException* exception) {
            haveFlags = NO;
        }
    }

    double change = AXStockChangeValue(stock);
    if (!haveFlags) {
        if (isnan(change)) {
            return AXStockMoveUnknown;
        }

        isZero = (change == 0.0);
        isNegative = (change < 0.0);
    }

    if (isZero) {
        return AXStockMoveUnchanged;
    }

    NSString* percent = @"";
    if ([stock respondsToSelector:@selector(formattedChangePercent:)]) {
        @try {
            percent =
                ((NSString * (*)(id, SEL, BOOL)) objc_msgSend)(stock, @selector(formattedChangePercent:), NO) ?: @"";
        } @catch (NSException* exception) {
            percent = @"";
        }
    }

    AXStockMove move = isNegative ? AXStockMoveDown : AXStockMoveUp;
    NSString* amount = percent.length ? percent : AXStockStringValue(stock, @selector(change));
    if (amount.length) {
        AXStockFigure figure;
        if (AXStockReadFigure(amount, AXStockDeviceDecimal(), &figure)) {
            figure.value = fabs(figure.value);
            figure.plus = NO;
            *outAmount = AXStockWriteFigure(figure) ?: amount;
        } else {
            *outAmount =
                percent.length
                    ? amount
                    : [amount stringByTrimmingCharactersInSet:[NSCharacterSet
                                                                  characterSetWithCharactersInString:@"+-\u2212"]];
        }
    }

    return move;
}

static NSString* AXMoveKey(NSString* base, AXStockMove move, NSString* amount, NSString* tail)
{
    NSString* form = move == AXStockMoveUnchanged ? @"unchanged" : move == AXStockMoveDown ? @"down" : @"up";
    return [NSString stringWithFormat:@"%@.%@%@%@", base, form,
                                      (move != AXStockMoveUnchanged && amount == nil) ? @".noamount" : @"", tail];
}

static NSString* AXFieldOrNil(id stock, SEL selector)
{
    NSString* value = AXStockStringValue(stock, selector);
    return value.length ? AXStockFeedNumber(value) : nil;
}

static NSString* AXStockPriceText(id stock)
{
    NSString* price = AXStockStringValue(stock, @selector(price));
    if (price.length) {
        return AXStockPriceForReply(price, AX_STOCK_FEED_DECIMAL);
    }

    price = AXStockStringValue(stock, @selector(formattedPrice));
    return price.length ? AXStockPriceForReply(price, AXStockDeviceDecimal()) : price;
}

static NSString* AXStockInsightText(id stock, AXStockInsight insight)
{
    NSString* name = AXStockDisplayName(stock);
    NSString* price = AXStockPriceText(stock);

    switch (insight) {
    case AXStockInsightPERatio: {
        NSString* pe = AXFieldOrNil(stock, @selector(peRatio));
        return pe ? [NSString stringWithFormat:AXLocalizedString(@"pe.value"), name, pe]
                  : [NSString stringWithFormat:AXLocalizedString(@"pe.none"), name];
    }
    case AXStockInsightMarketCap: {
        NSString* cap = AXStockStringValue(stock, @selector(marketcap));
        cap = cap.length ? cap : nil;
        return cap ? [NSString
                         stringWithFormat:AXLocalizedString(@"marketcap.value"), name, AXStockMagnitudeForReply(cap)]
                   : [NSString stringWithFormat:AXLocalizedString(@"marketcap.none"), name];
    }
    case AXStockInsightDividendYield: {
        NSString* yield = AXFieldOrNil(stock, @selector(dividendYield));
        return yield ? [NSString stringWithFormat:AXLocalizedString(@"dividend.value"), name, yield]
                     : [NSString stringWithFormat:AXLocalizedString(@"dividend.none"), name];
    }
    case AXStockInsightVolume: {
        NSString* volume = AXStockStringValue(stock, @selector(volume));
        volume = volume.length ? volume : nil;
        return volume ? [NSString
                            stringWithFormat:AXLocalizedString(@"volume.value"), name, AXStockMagnitudeForReply(volume)]
                      : [NSString stringWithFormat:AXLocalizedString(@"volume.none"), name];
    }
    case AXStockInsightDayRange: {
        NSString* high = AXFieldOrNil(stock, @selector(high));
        NSString* low = AXFieldOrNil(stock, @selector(low));
        if (high && low) {
            return [NSString stringWithFormat:AXLocalizedString(@"dayrange.value"), name, low, high];
        }

        return [NSString stringWithFormat:AXLocalizedString(@"dayrange.none"), name];
    }
    case AXStockInsightYearRange: {
        NSString* high = AXFieldOrNil(stock, @selector(yearHigh));
        NSString* low = AXFieldOrNil(stock, @selector(yearLow));
        if (high && low) {
            return [NSString stringWithFormat:AXLocalizedString(@"yearrange.value"), name, low, high];
        }

        return [NSString stringWithFormat:AXLocalizedString(@"yearrange.none"), name];
    }
    case AXStockInsightOpen: {
        NSString* open = AXFieldOrNil(stock, @selector(open));
        return open ? [NSString stringWithFormat:AXLocalizedString(@"open.value"), name, open]
                    : [NSString stringWithFormat:AXLocalizedString(@"open.none"), name];
    }
    case AXStockInsightDirection: {
        NSString* amount = nil;
        AXStockMove move = AXStockChange(stock, &amount);
        if (move == AXStockMoveUnknown) {
            return [NSString stringWithFormat:AXLocalizedString(@"direction.none"), name];
        }

        NSString* format = AXLocalizedString(AXMoveKey(@"direction", move, amount, price.length ? @".price" : @""));
        if (amount) {
            return price.length ? [NSString stringWithFormat:format, name, amount, price]
                                : [NSString stringWithFormat:format, name, amount];
        }

        return price.length ? [NSString stringWithFormat:format, name, price]
                            : [NSString stringWithFormat:format, name];
    }
    case AXStockInsightQuote:
    default: {
        if (price.length == 0) {
            return [NSString stringWithFormat:AXLocalizedString(@"quote.none"), name];
        }

        NSString* amount = nil;
        AXStockMove move = AXStockChange(stock, &amount);
        if (move == AXStockMoveUnknown) {
            return [NSString stringWithFormat:AXLocalizedString(@"quote.nochange"), name, price];
        }

        NSString* format = AXLocalizedString(AXMoveKey(@"quote", move, amount, @""));
        return amount ? [NSString stringWithFormat:format, name, price, amount]
                      : [NSString stringWithFormat:format, name, price];
    }
    }
}

static NSString* AXRequestTypeForInsight(AXStockInsight insight)
{
    switch (insight) {
    case AXStockInsightPERatio:
        return @"PE_RATIO";
    case AXStockInsightMarketCap:
        return @"MARKET_CAP";
    case AXStockInsightDividendYield:
        return @"DIVIDEND_YIELD";
    case AXStockInsightVolume:
        return @"VOLUME";
    case AXStockInsightYearRange:
        return @"RANGE_52WEEK";
    case AXStockInsightOpen:
        return @"OPEN";
    case AXStockInsightDayRange:
        return @"HIGH";
    default:
        return nil;
    }
}

static NSString* AXMarketOverviewText(NSArray* indices)
{
    NSMutableArray* parts = [NSMutableArray array];
    for (id stock in indices) {
        NSString* amount = nil;
        AXStockMove move = AXStockChange(stock, &amount);
        if (move == AXStockMoveUnknown) {
            continue;
        }

        NSString* format = AXLocalizedString(AXMoveKey(@"market.item", move, amount, @""));
        NSString* name = AXStockDisplayName(stock);
        [parts addObject:amount ? [NSString stringWithFormat:format, name, amount]
                                : [NSString stringWithFormat:format, name]];
        if (parts.count >= 3) {
            break;
        }
    }
    if (parts.count == 0) {
        return AXLocalizedString(@"market.none");
    }

    return [NSString stringWithFormat:AXLocalizedString(@"market.sentence"), AXLocalizedList(parts)];
}

static NSString* AXStaleNote(NSString* spoken, NSTimeInterval seconds)
{
    if (seconds < 0) {
        return [NSString stringWithFormat:AXLocalizedString(@"stale.unknown"), spoken];
    }

    if (seconds < 60.0 * 60.0) {
        int minutes = MAX(1, (int)((seconds + 30.0) / 60.0));
        return [NSString stringWithFormat:AXLocalizedPluralString(@"stale.minutes", minutes), spoken, minutes];
    }

    if (seconds < 24.0 * 60.0 * 60.0) {
        int hours = MAX(1, (int)((seconds + 1800.0) / 3600.0));
        return [NSString stringWithFormat:AXLocalizedPluralString(@"stale.hours", hours), spoken, hours];
    }

    return [NSString stringWithFormat:AXLocalizedString(@"stale.day"), spoken];
}

static void AXCompleteStocksFailure(NSString* text, NSString* refId)
{
    id fail = [AXStocksSynth failureAddViewsWithText:text refId:refId];
    if (fail) {
        AXInjectAceObject(fail);
    }

    id done = AXSynthRequestCompleted(refId);
    if (done) {
        AXInjectAceObject(done);
    }
}

static void AXCompleteStocksFetchFailure(NSString* text, NSString* refId)
{
    if (AXNetworkReachability() == AXNetworkReachabilityUnavailable || AXCompanionInstalled(AX_COMPANION_WEATHERX)) {
        AXCompleteStocksFailure(text, refId);
        return;
    }

    id punchOut = AXSynthAppPunchOutWithURL(@"com.saurik.Cydia", AX_COMPANION_WEATHERX_SOURCE, @"Cydia", refId);
    NSMutableArray* confirmCommands = [NSMutableArray array];
    if (punchOut) {
        [confirmCommands addObject:punchOut];
    }

    NSMutableArray* denyCommands = [NSMutableArray array];
    id denyRC = AXSynthRequestCompleted(refId);
    if (denyRC) {
        [denyCommands addObject:denyRC];
    }

    id prompt =
        punchOut
            ? AXSynthConfirmationResponse(AXLocalizedString(@"install.question"), AXLocalizedString(@"install.confirm"),
                                          AXLocalizedString(@"install.deny"), confirmCommands, denyCommands, refId)
            : nil;

    if (prompt) {
        AXInjectAceObject(prompt);
        return;
    }

    AX_LOG(@"install prompt unavailable, plain failure used");
    AXCompleteStocksFailure(text, refId);
}

static void AXCompleteStocks(NSArray* stocks, NSString* refId, AXStockInsight insight, BOOL marketOverview,
                             BOOL dataIsCurrent, NSString* failureText)
{
    NSMutableArray* usable = [NSMutableArray array];
    NSTimeInterval oldest = -1;
    for (id stock in stocks) {
        if (!AXStockHasQuote(stock)) {
            continue;
        }

        NSTimeInterval age = AXStockQuoteAge(stock);
        if (age < 0 || age > AX_STOCK_MAX_CACHE_SECONDS) {
            continue;
        }

        if (age > oldest) {
            oldest = age;
        }

        [usable addObject:stock];
    }
    if (usable.count == 0) {
        AXCompleteStocksFetchFailure(failureText, refId);
        return;
    }

    NSString* spoken = marketOverview ? AXMarketOverviewText(usable) : AXStockInsightText(usable[0], insight);
    if (!dataIsCurrent && oldest > AX_STOCK_FRESH_SECONDS) {
        spoken = AXStaleNote(spoken, oldest);
    }

    id addViews = [AXStocksSynth addViewsForStocks:usable refId:refId note:spoken
                                       requestType:(marketOverview ? nil : AXRequestTypeForInsight(insight))];
    if (!addViews) {
        addViews = [AXStocksSynth failureAddViewsWithText:AXLocalizedString(@"error.unavailable") refId:refId];
    }

    if (addViews) {
        AXInjectAceObject(addViews);
    }

    id done = AXSynthRequestCompleted(refId);
    if (done) {
        AXInjectAceObject(done);
    }
}

@implementation AXStocksIntent

- (NSInteger)priority
{
    return 25;
}

- (NSDictionary*)parsers
{
    static AXStocksEnglish* english = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        english = [[AXStocksEnglish alloc] init];
    });
    return @{@"en" : english};
}

- (id)requestForToken:(NSString*)text
{
    return AXStocksPickRequest(text);
}

+ (void)deliverStocks:(NSArray*)stocks
                refId:(NSString*)refId
              insight:(AXStockInsight)insight
       marketOverview:(BOOL)marketOverview
{
    id leadStock = stocks.count ? stocks[0] : nil;
    NSString* failureText = marketOverview ? AXLocalizedString(@"error.stale.market")
                                           : [NSString stringWithFormat:AXLocalizedString(@"error.stale.stock"),
                                                                        AXStockDisplayName(leadStock)];

    NSTimeInterval oldest = -1;
    BOOL needsRefresh = NO;
    for (id stock in stocks) {
        NSTimeInterval age = AXStockQuoteAge(stock);
        if (!AXStockHasQuote(stock) || age < 0 || age > AX_STOCK_FRESH_SECONDS) {
            needsRefresh = YES;
        }

        if (age > oldest) {
            oldest = age;
        }
    }
    // Inject only after the deferred sentinel has been returned
    if (!needsRefresh) {
        dispatch_async(dispatch_get_main_queue(), ^{
            AXCompleteStocks(stocks, refId, insight, marketOverview, YES, failureText);
        });
        return;
    }

    AXStocksUpdate(stocks, AX_STOCK_UPDATE_TIMEOUT, ^(BOOL ok) {
        AXCompleteStocks(stocks, refId, insight, marketOverview, ok, failureText);
    });
}

- (id)responseForRequest:(id)object refId:(NSString*)refId
{
    if (![object isKindOfClass:[AXStocksRequest class]]) {
        return nil;
    }

    AXStocksRequest* request = (AXStocksRequest*)object;
    if (request.asksToChange) {
        return AXSynthAddViewsWithUtterance(AXLocalizedString(@"change.unsupported"), refId);
    }

    NSArray* all = AXStocksList();
    AXStockInsight insight = request.insight;

    BOOL stockish = request.readsAsStocks;
    NSArray* matches = @[];
    if (all.count) {
        matches =
            request.symbol ? AXStocksWithSymbol(all, request.symbol) : AXMatchStocks(all, request.words, stockish);
    }

    if (!stockish && matches.count == 0) {
        return nil;
    }

    if (all.count == 0) {
        if (!stockish) {
            return nil;
        }

        return [AXStocksSynth failureAddViewsWithText:AXLocalizedString(@"error.nostocks") refId:refId];
    }

    if (matches.count == 0 && request.asksAboutMarket) {
        NSMutableArray* indices = [NSMutableArray array];
        for (id stock in all) {
            if (AXStockIsIndex(stock)) {
                [indices addObject:stock];
            }
        }
        if (indices.count == 0) {
            indices = [[all mutableCopy] autorelease];
        }

        [AXStocksIntent deliverStocks:indices refId:refId insight:AXStockInsightDirection marketOverview:YES];
        return AXDeferredResponseSentinel();
    }

    if (matches.count == 1) {
        [AXStocksIntent deliverStocks:@[ matches[0] ] refId:refId insight:insight marketOverview:NO];
        return AXDeferredResponseSentinel();
    }

    if (matches.count > 1) {
        NSMutableArray* titles = [NSMutableArray array];
        NSMutableArray* resolutions = [NSMutableArray array];
        for (id stock in matches) {
            NSString* symbol = AXStockStringValue(stock, @selector(symbol));
            [titles addObject:[NSString stringWithFormat:AXLocalizedString(@"disambiguation.item"),
                                                         AXStockDisplayName(stock), symbol]];
            [resolutions addObject:AXStocksPickQuery(symbol, insight)];
        }
        id list = AXPresentDisambiguation(AXLocalizedString(@"disambiguation.prompt"), titles, resolutions, refId);
        if (list) {
            return list;
        }

        [AXStocksIntent deliverStocks:@[ matches[0] ] refId:refId insight:insight marketOverview:NO];
        return AXDeferredResponseSentinel();
    }

    if (!stockish) {
        return nil;
    }

    return [AXStocksSynth failureAddViewsWithText:AXLocalizedString(@"error.untracked") refId:refId];
}

@end
