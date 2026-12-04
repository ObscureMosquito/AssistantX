#ifndef ASSISTANTX_AX_STOCKS_SYNTH_H
#define ASSISTANTX_AX_STOCKS_SYNTH_H

#import <Foundation/Foundation.h>

@class Stock;

@interface AXStocksSynth : NSObject

+ (id)addViewsForStocks:(NSArray*)stocks refId:(NSString*)refId note:(NSString*)note requestType:(NSString*)requestType;

+ (id)failureAddViewsWithText:(NSString*)text refId:(NSString*)refId;

@end

#endif
