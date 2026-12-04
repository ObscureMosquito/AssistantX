#ifndef ASSISTANTX_AX_STOCKS_SOURCE_H
#define ASSISTANTX_AX_STOCKS_SOURCE_H

#import <Foundation/Foundation.h>

@interface Stock : NSObject
- (NSString*)symbol;
- (NSString*)companyName;
- (NSString*)shortCompanyName;
- (NSString*)exchange;
- (id)price;
- (id)change;
- (NSString*)formattedPrice;
- (BOOL)changeIsNegative;
- (BOOL)changeIsZero;
- (BOOL)isIndex;
- (BOOL)marketIsOpen;
- (NSString*)formattedChangePercent:(BOOL)withSign;
- (id)open;
- (id)high;
- (id)low;
- (id)yearHigh;
- (id)yearLow;
- (id)volume;
- (id)averageVolume;
- (id)marketcap;
- (id)peRatio;
- (id)dividendYield;
- (id)infoURL;
@end

NSArray* AXStocksList(void);

void AXStocksUpdate(NSArray* stocks, NSTimeInterval timeout, void (^done)(BOOL updated));

NSString* AXStockStringValue(id stock, SEL selector);

NSNumber* AXStockNumberValue(id stock, SEL selector);

double AXStockChangeValue(id stock);

NSNumber* AXStockChangePercent(id stock);

NSTimeInterval AXStockQuoteAge(id stock);

BOOL AXStockHasQuote(id stock);

NSString* AXStockAbbreviatedMagnitude(NSString* value);

#endif
