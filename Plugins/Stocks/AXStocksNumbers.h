#ifndef ASSISTANTX_AX_STOCKS_NUMBERS_H
#define ASSISTANTX_AX_STOCKS_NUMBERS_H

#import <Foundation/Foundation.h>

typedef struct
{
    double value;
    NSUInteger fractionDigits;
    BOOL grouped;
    BOOL percent;
    BOOL plus;
    BOOL integerPart;
} AXStockFigure;

#define AX_STOCK_FEED_DECIMAL @"."

NSString* AXStockDeviceDecimal(void);

BOOL AXStockReadFigure(NSString* text, NSString* decimal, AXStockFigure* out);

NSString* AXStockWriteFigureInLocale(AXStockFigure figure, NSLocale* locale);

NSString* AXStockWriteFigure(AXStockFigure figure);

NSString* AXStockRewriteNumber(NSString* text, NSString* decimal);

NSString* AXStockFeedNumber(NSString* text);

NSString* AXStockPriceForReply(NSString* price, NSString* decimal);

NSString* AXStockMagnitudeForReply(NSString* value);

#endif
