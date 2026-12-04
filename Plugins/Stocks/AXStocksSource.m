#import "AXStocksSource.h"
#import "AXStocksNumbers.h"
#import "AssistantXPluginSDK.h"
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <math.h>

#define AX_LOG(...) AXPluginLogf("Stocks", __VA_ARGS__)

static NSString* const AXStocksDidUpdateQuotes = @"StocksDidUpdateQuotes";
static NSString* const AXStocksDidUpdateMetadata = @"StocksDidUpdateMetadata";

@interface StockManager : NSObject
+ (id)sharedManager;
- (NSArray*)stocksList;
- (void)reloadStocksFromDefaults;
@end

@interface StockUpdateManager : NSObject
+ (id)sharedManager;
- (void)updateAllStocksBasic;
- (void)updateStockComprehensive:(Stock*)stock;
- (void)updateStocksComprehensive:(NSArray*)stocks;
@end

@interface Stock (AXStocksSource)
+ (NSArray*)listStocks;
+ (void)flushStocks;
+ (NSString*)localizedMagnitudeAbbreviatedStringWithString:(NSString*)string;
@end

@interface StockUpdater : NSObject
+ (void)updateAllStocksBasic;
+ (void)updateAllStocksComprehensive;
+ (void)updateStockComprehensive:(Stock*)stock;
@end

static NSString* AXSymbolOf(id stock)
{
    NSString* symbol = [stock respondsToSelector:@selector(symbol)] ? [stock symbol] : nil;
    return [symbol isKindOfClass:[NSString class]] ? symbol : nil;
}

static BOOL AXListMatchesSavedSymbols(NSArray* list)
{
    NSArray* saved = [(NSArray*)CFPreferencesCopyAppValue(CFSTR("stocks"), CFSTR("com.apple.stocks")) autorelease];
    if (![saved isKindOfClass:[NSArray class]] || ![list isKindOfClass:[NSArray class]] || saved.count != list.count) {
        return NO;
    }

    for (NSUInteger i = 0; i < saved.count; i++) {
        NSDictionary* entry = [saved objectAtIndex:i];
        NSString* symbol = [entry isKindOfClass:[NSDictionary class]] ? [entry objectForKey:@"symbol"] : nil;
        if (![symbol isKindOfClass:[NSString class]] || ![symbol isEqualToString:AXSymbolOf([list objectAtIndex:i])]) {
            return NO;
        }
    }
    return YES;
}

static NSArray* AXListFromStockClass(void)
{
    Class stockClass = objc_getClass("Stock");
    if (![stockClass respondsToSelector:@selector(listStocks)]) {
        return nil;
    }

    NSArray* list = [stockClass listStocks];
    if (!AXListMatchesSavedSymbols(list) && [stockClass respondsToSelector:@selector(flushStocks)]) {
        [stockClass flushStocks];
        list = [stockClass listStocks];
    }

    return list;
}

static NSArray* AXListFromManager(void)
{
    Class managerClass = objc_getClass("StockManager");
    id manager = [managerClass respondsToSelector:@selector(sharedManager)] ? [managerClass sharedManager] : nil;
    if ([manager respondsToSelector:@selector(reloadStocksFromDefaults)]) {
        [manager reloadStocksFromDefaults];
    }

    return [manager respondsToSelector:@selector(stocksList)] ? [manager stocksList] : nil;
}

static id AXListLock(void)
{
    static id lock = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        lock = [[NSObject alloc] init];
    });
    return lock;
}

NSArray* AXStocksList(void)
{
    NSArray* list = nil;
    @synchronized(AXListLock()) {
        CFPreferencesAppSynchronize(CFSTR("com.apple.stocks"));
        @try {
            list = AXRunningOnOrAfterIOS(6, 0, 0) ? AXListFromManager() : AXListFromStockClass();
        } @catch (NSException* exception) {
            AX_LOG(@"reading the stock list threw: %@", exception.reason);
            list = nil;
        }
        list = [[list retain] autorelease];
    }
    if (![list isKindOfClass:[NSArray class]]) {
        AX_LOG(@"no stock list from Stocks.framework");
        return nil;
    }

    return [[list copy] autorelease];
}

@interface AXStockWait : NSObject
@property (nonatomic, copy) AXNetworkFinishBlock finish;
@end

@implementation AXStockWait

- (void)quotesDidUpdate:(NSNotification*)note
{
    AXNetworkFinishBlock finish = [[self.finish retain] autorelease];
    self.finish = nil;
    if (finish) {
        finish(@YES, nil);
    }
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_finish release];
    [super dealloc];
}

@end

static NSString* AXStartStockUpdate(NSArray* stocks)
{
    if (AXRunningOnOrAfterIOS(6, 0, 0)) {
        Class cls = objc_getClass("StockUpdateManager");
        id updater = [cls respondsToSelector:@selector(sharedManager)] ? [cls sharedManager] : nil;
        if (!updater) {
            return @"StockUpdateManager unavailable";
        }

        if (stocks.count == 1 && [updater respondsToSelector:@selector(updateStockComprehensive:)]) {
            [updater updateStockComprehensive:[stocks objectAtIndex:0]];
        } else if (stocks.count > 1 && [updater respondsToSelector:@selector(updateStocksComprehensive:)]) {
            [updater updateStocksComprehensive:stocks];
        } else if ([updater respondsToSelector:@selector(updateAllStocksBasic)]) {
            [updater updateAllStocksBasic];
        } else {
            return @"no usable StockUpdateManager request";
        }

        return nil;
    }

    Class updater = objc_getClass("StockUpdater");
    if (stocks.count == 1 && [updater respondsToSelector:@selector(updateStockComprehensive:)]) {
        [updater updateStockComprehensive:[stocks objectAtIndex:0]];
    } else if (stocks.count > 1 && [updater respondsToSelector:@selector(updateAllStocksComprehensive)]) {
        [updater updateAllStocksComprehensive];
    } else if ([updater respondsToSelector:@selector(updateAllStocksBasic)]) {
        [updater updateAllStocksBasic];
    } else {
        return @"StockUpdater unavailable";
    }

    return nil;
}

void AXStocksUpdate(NSArray* stocks, NSTimeInterval timeout, void (^done)(BOOL updated))
{
    AXStockWait* wait = [[[AXStockWait alloc] init] autorelease];
    NSArray* requested = [[stocks copy] autorelease];
    AXPerformNetworkOperation(
        timeout,
        ^(AXNetworkFinishBlock finish) {
            wait.finish = finish;
            NSNotificationCenter* center = [NSNotificationCenter defaultCenter];
            [center addObserver:wait selector:@selector(quotesDidUpdate:) name:AXStocksDidUpdateQuotes object:nil];
            [center addObserver:wait selector:@selector(quotesDidUpdate:) name:AXStocksDidUpdateMetadata object:nil];
            NSString* failure = AXStartStockUpdate(requested);
            if (failure) {
                finish(nil, failure);
            }
        },
        ^(id result, id error, AXNetworkOperationResult status) {
            wait.finish = nil;
            [[NSNotificationCenter defaultCenter] removeObserver:wait];
            if (status != AXNetworkOperationSucceeded) {
                AX_LOG(@"quote update ended: status %ld, %@", (long)status, error ?: @"no error");
            }

            if (done) {
                done(status == AXNetworkOperationSucceeded && result);
            }
        });
}

static NSString* AXStringify(id value)
{
    if (!value || value == [NSNull null]) {
        return @"";
    }

    if ([value isKindOfClass:[NSString class]]) {
        return [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }

    if ([value isKindOfClass:[NSNumber class]]) {
        return [value stringValue];
    }

    if ([value respondsToSelector:@selector(stringValue)]) {
        return [value stringValue];
    }

    return [NSString stringWithFormat:@"%@", value];
}

NSString* AXStockStringValue(id stock, SEL selector)
{
    if (!stock || !selector || ![stock respondsToSelector:selector]) {
        return @"";
    }

    id value = nil;
    @try {
        value = ((id (*)(id, SEL))objc_msgSend)(stock, selector);
    } @catch (NSException* exception) {
        AX_LOG(@"%@ threw: %@", NSStringFromSelector(selector), exception.reason);
        return @"";
    }
    return AXStringify(value);
}

static NSNumber* AXNumberFromValue(id value)
{
    if (!value || value == [NSNull null]) {
        return nil;
    }

    if ([value isKindOfClass:[NSNumber class]]) {
        return value;
    }

    if (![value isKindOfClass:[NSString class]]) {
        return nil;
    }

    NSString* text = [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (text.length == 0) {
        return nil;
    }

    text = [text stringByReplacingOccurrencesOfString:@"−" withString:@"-"];

    static NSNumberFormatter* formatter = nil;
    if (!formatter) {
        formatter = [[NSNumberFormatter alloc] init];
        [formatter setNumberStyle:NSNumberFormatterDecimalStyle];
        [formatter setLocale:[NSLocale currentLocale]];
    }

    NSNumber* parsed = [formatter numberFromString:text];
    if (parsed) {
        return parsed;
    }

    NSMutableString* clean = [NSMutableString stringWithCapacity:text.length];
    BOOL sawDigit = NO;
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (c >= '0' && c <= '9') {
            sawDigit = YES;
            [clean appendFormat:@"%C", c];
        } else if (c == '.' || (c == '-' && clean.length == 0)) {
            [clean appendFormat:@"%C", c];
        }
    }
    if (!sawDigit) {
        return nil;
    }

    return [NSNumber numberWithDouble:[clean doubleValue]];
}

NSNumber* AXStockNumberValue(id stock, SEL selector)
{
    if (!stock || !selector || ![stock respondsToSelector:selector]) {
        return nil;
    }

    id value = nil;
    @try {
        value = ((id (*)(id, SEL))objc_msgSend)(stock, selector);
    } @catch (NSException* exception) {
        AX_LOG(@"%@ threw: %@", NSStringFromSelector(selector), exception.reason);
        return nil;
    }
    return AXNumberFromValue(value);
}

double AXStockChangeValue(id stock)
{
    NSString* change = AXStockStringValue(stock, @selector(change));
    AXStockFigure figure;
    if (!AXStockReadFigure(change, AXStockDeviceDecimal(), &figure)) {
        return NAN;
    }

    return figure.value;
}

// -timeQuoteLastUpdated returns a CFAbsoluteTime double
NSTimeInterval AXStockQuoteAge(id stock)
{
    SEL sel = @selector(timeQuoteLastUpdated);
    if (!stock || ![stock respondsToSelector:sel]) {
        return -1;
    }

    NSMethodSignature* sig = nil;
    @try {
        sig = [stock methodSignatureForSelector:sel];
    } @catch (NSException* exception) {
        return -1;
    }
    const char* type = sig ? [sig methodReturnType] : NULL;
    if (!type) {
        return -1;
    }

    @try {
        if (type[0] == 'd' || type[0] == 'f') {
            double stamp = (type[0] == 'd') ? ((double (*)(id, SEL))objc_msgSend)(stock, sel)
                                            : (double)((float (*)(id, SEL))objc_msgSend)(stock, sel);
            if (stamp <= 0) {
                return -1;
            }

            NSTimeInterval age = CFAbsoluteTimeGetCurrent() - stamp;
            return age > 0 ? age : 0;
        }

        if (type[0] == '@') {
            id value = ((id (*)(id, SEL))objc_msgSend)(stock, sel);
            if (![value isKindOfClass:[NSDate class]]) {
                return -1;
            }

            NSTimeInterval age = -[(NSDate*)value timeIntervalSinceNow];
            return age > 0 ? age : 0;
        }
    } @catch (NSException* exception) {
        AX_LOG(@"timeQuoteLastUpdated threw: %@", exception.reason);
    }
    return -1;
}

BOOL AXStockHasQuote(id stock)
{
    if (!stock) {
        return NO;
    }

    if (AXStockStringValue(stock, @selector(symbol)).length == 0) {
        return NO;
    }

    NSString* price = AXStockStringValue(stock, @selector(price));
    if (price.length == 0) {
        price = AXStockStringValue(stock, @selector(formattedPrice));
    }

    return price.length > 0;
}

NSNumber* AXStockChangePercent(id stock)
{
    NSNumber* change = AXStockNumberValue(stock, @selector(change));
    NSNumber* price = AXStockNumberValue(stock, @selector(price));
    if (!change || !price) {
        return nil;
    }

    double previous = [price doubleValue] - [change doubleValue];
    if (!(previous > 0)) {
        return nil;
    }

    double percent = [change doubleValue] / previous * 100.0;
    return isfinite(percent) ? [NSNumber numberWithDouble:percent] : nil;
}

NSString* AXStockAbbreviatedMagnitude(NSString* value)
{
    if (value.length == 0) {
        return @"";
    }

    Class stockClass = objc_getClass("Stock");
    if ([stockClass respondsToSelector:@selector(localizedMagnitudeAbbreviatedStringWithString:)]) {
        @try {
            NSString* abbreviated = [stockClass localizedMagnitudeAbbreviatedStringWithString:value];
            if (abbreviated.length) {
                return abbreviated;
            }
        } @catch (NSException* exception) {
            AX_LOG(@"magnitude abbreviation threw: %@", exception.reason);
        }
    }

    return value;
}
