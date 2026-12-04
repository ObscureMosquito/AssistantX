#ifndef ASSISTANTX_AX_STOCKS_PARSE_ENGLISH_H
#define ASSISTANTX_AX_STOCKS_PARSE_ENGLISH_H

#import <Foundation/Foundation.h>
#import "AXStocksRequest.h"

#import "AXIntent.h"

@interface AXStocksEnglish : NSObject <AXParser>

- (id)requestForText:(NSString*)text;

@end

#endif
