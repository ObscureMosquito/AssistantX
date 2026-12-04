#ifndef ASSISTANTX_AX_STOCKS_REQUEST_H
#define ASSISTANTX_AX_STOCKS_REQUEST_H

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, AXStockInsight) {
    AXStockInsightQuote = 0,
    AXStockInsightDirection,
    AXStockInsightPERatio,
    AXStockInsightMarketCap,
    AXStockInsightDividendYield,
    AXStockInsightVolume,
    AXStockInsightDayRange,
    AXStockInsightYearRange,
    AXStockInsightOpen,
};

@interface AXStocksRequest : NSObject {
    AXStockInsight _insight;
    BOOL _readsAsStocks;
    BOOL _asksAboutMarket;
    NSArray* _words;
    NSString* _symbol;
}

@property (nonatomic, assign) AXStockInsight insight;

@property (nonatomic, assign) BOOL readsAsStocks;

@property (nonatomic, assign) BOOL asksAboutMarket;

@property (nonatomic, assign) BOOL asksToChange;

@property (nonatomic, copy) NSArray* words;

@property (nonatomic, copy) NSString* symbol;

@end

NSArray* AXStocksWords(NSString* value);

NSString* AXStocksPickQuery(NSString* symbol, AXStockInsight insight);

AXStocksRequest* AXStocksPickRequest(NSString* text);

#endif
