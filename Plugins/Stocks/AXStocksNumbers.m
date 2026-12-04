#import "AXStocksNumbers.h"
#import "AXStocksSource.h"
#import "AssistantXPluginSDK.h"
#import <math.h>

NSString* AXStockDeviceDecimal(void)
{
    NSString* decimal = [[NSLocale currentLocale] objectForKey:NSLocaleDecimalSeparator];
    return decimal.length ? decimal : @".";
}

static BOOL AXIsGroupingMark(unichar c)
{
    return c == ' ' || c == 0x00A0 || c == 0x202F || c == '\'' || c == 0x2019;
}

BOOL AXStockReadFigure(NSString* text, NSString* decimal, AXStockFigure* out)
{
    AXStockFigure f = {0, 0, NO, NO, NO, NO};
    NSString* t = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (t.length == 0) {
        return NO;
    }

    BOOL negative = NO;
    unichar first = [t characterAtIndex:0];
    if (first == '-' || first == 0x2212 || first == '+') {
        negative = (first != '+');
        f.plus = (first == '+');
        t = [t substringFromIndex:1];
    }

    if (t.length && [t characterAtIndex:t.length - 1] == '%') {
        f.percent = YES;
        t = [t substringToIndex:t.length - 1];
        while (t.length && AXIsGroupingMark([t characterAtIndex:t.length - 1])) {
            t = [t substringToIndex:t.length - 1];
        }
    }

    if (t.length == 0) {
        return NO;
    }

    NSMutableString* digits = [NSMutableString stringWithCapacity:t.length];
    NSUInteger dots = 0, commas = 0, lastDot = NSNotFound, lastComma = NSNotFound;
    for (NSUInteger i = 0; i < t.length; i++) {
        unichar c = [t characterAtIndex:i];
        if (c >= '0' && c <= '9') {
            continue;
        }

        if (c == '.') {
            dots++;
            lastDot = i;
            continue;
        }

        if (c == ',') {
            commas++;
            lastComma = i;
            continue;
        }

        if (AXIsGroupingMark(c) && i > 0 && i + 1 < t.length) {
            f.grouped = YES;
            continue;
        }

        return NO;
    }

    unichar mark = 0;
    NSUInteger markAt = NSNotFound;
    if (dots && commas) {
        markAt = MAX(lastDot, lastComma);
        mark = [t characterAtIndex:markAt];
        if ((mark == '.' ? dots : commas) > 1) {
            return NO;
        }

        f.grouped = YES;
    } else if (dots == 1 || commas == 1) {
        markAt = dots ? lastDot : lastComma;
        mark = [t characterAtIndex:markAt];
        NSUInteger after = t.length - markAt - 1;
        NSString* before = [t substringToIndex:markAt];
        BOOL isDecimal = after != 3 || before.length == 0 || [before isEqualToString:@"0"] ||
                         [decimal isEqualToString:[NSString stringWithCharacters:&mark length:1]];
        if (!isDecimal) {
            f.grouped = YES;
            markAt = NSNotFound;
        }
    } else if (dots || commas) {
        f.grouped = YES;
    }

    for (NSUInteger i = 0; i < t.length; i++) {
        unichar c = [t characterAtIndex:i];
        if (c >= '0' && c <= '9') {
            [digits appendFormat:@"%C", c];
        } else if (i == markAt) {
            [digits appendString:@"."];
        }
    }
    NSRange point = [digits rangeOfString:@"."];
    if (point.location == NSNotFound) {
        f.integerPart = YES;
    } else {
        f.integerPart = point.location > 0;
        f.fractionDigits = digits.length - NSMaxRange(point);
        if (f.fractionDigits == 0) {
            return NO;
        }
    }

    if (digits.length == 0 || [digits isEqualToString:@"."]) {
        return NO;
    }

    f.value = [digits doubleValue] * (negative ? -1.0 : 1.0);
    if (out) {
        *out = f;
    }

    return YES;
}

NSString* AXStockWriteFigureInLocale(AXStockFigure figure, NSLocale* locale)
{
    NSNumberFormatter* formatter = [[[NSNumberFormatter alloc] init] autorelease];
    [formatter setLocale:locale];
    [formatter setNumberStyle:figure.percent ? NSNumberFormatterPercentStyle : NSNumberFormatterDecimalStyle];
    if (figure.percent) {
        [formatter setMultiplier:[NSNumber numberWithInt:1]];
    }

    [formatter setUsesGroupingSeparator:figure.grouped];
    [formatter setMinimumFractionDigits:figure.fractionDigits];
    [formatter setMaximumFractionDigits:figure.fractionDigits];
    [formatter setMinimumIntegerDigits:figure.integerPart ? 1 : 0];
    NSString* written = [formatter stringFromNumber:[NSNumber numberWithDouble:figure.value]];
    if (written.length == 0) {
        return nil;
    }

    if (figure.plus && figure.value >= 0) {
        written = [([formatter plusSign] ?: @"+") stringByAppendingString:written];
    }

    return written;
}

NSString* AXStockWriteFigure(AXStockFigure figure)
{
    return AXStockWriteFigureInLocale(figure, AXPluginLocale());
}

NSString* AXStockRewriteNumber(NSString* text, NSString* decimal)
{
    AXStockFigure figure;
    if (!AXStockReadFigure(text, decimal, &figure)) {
        return text;
    }

    return AXStockWriteFigure(figure) ?: text;
}

NSString* AXStockFeedNumber(NSString* text)
{
    return AXStockRewriteNumber(text, AX_STOCK_FEED_DECIMAL);
}

NSString* AXStockPriceForReply(NSString* price, NSString* decimal)
{
    AXStockFigure figure;
    if (!AXStockReadFigure(price, decimal, &figure)) {
        return price;
    }

    if (!figure.grouped && !figure.plus && !figure.percent && figure.integerPart && figure.fractionDigits > 0 &&
        figure.value >= 1.0) {
        figure.value = [[NSString stringWithFormat:@"%.2f", figure.value] doubleValue];
        figure.fractionDigits = 2;
    }
    return AXStockWriteFigure(figure) ?: price;
}

NSString* AXStockMagnitudeForReply(NSString* value)
{
    NSString* shortForm = AXStockAbbreviatedMagnitude(value);
    if (shortForm.length == 0 || [shortForm isEqualToString:value]) {
        return AXStockFeedNumber(value);
    }

    AXStockFigure whole, shown;
    if (!AXStockReadFigure(value, AX_STOCK_FEED_DECIMAL, &whole)) {
        return shortForm;
    }

    NSUInteger end = 0;
    NSCharacterSet* numeric = [NSCharacterSet characterSetWithCharactersInString:@"0123456789.,+-−   '’%"];
    while (end < shortForm.length && [numeric characterIsMember:[shortForm characterAtIndex:end]]) {
        end++;
    }
    NSString* number = [shortForm substringToIndex:end];
    NSString* postfix =
        [[shortForm substringFromIndex:end] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (!AXStockReadFigure(number, AXStockDeviceDecimal(), &shown) || shown.percent || shown.value == 0) {
        return shortForm;
    }

    NSString* written = AXStockWriteFigure(shown);
    if (!written) {
        return shortForm;
    }

    if (postfix.length == 0) {
        return written;
    }

    static const struct
    {
        int exponent;
        const char* key;
    } magnitudes[] = {
        {3, "magnitude.thousand"},
        {6, "magnitude.million"},
        {9, "magnitude.billion"},
        {12, "magnitude.trillion"},
    };
    double ratio = whole.value / shown.value;
    for (size_t i = 0; i < sizeof(magnitudes) / sizeof(magnitudes[0]); i++) {
        if (fabs(ratio / pow(10.0, magnitudes[i].exponent) - 1.0) < 0.01) {
            return [NSString
                stringWithFormat:AXLocalizedString([NSString stringWithUTF8String:magnitudes[i].key]), written];
        }
    }
    return shortForm;
}
