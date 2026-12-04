#ifndef ASSISTANTX_AX_INTENT_H
#define ASSISTANTX_AX_INTENT_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

id AXDeferredResponseSentinel(void);

#ifdef __cplusplus
}
#endif

@protocol AXIntent <NSObject>

@required

- (id)responseForText:(NSString*)text refId:(NSString*)refId;

@optional

- (NSInteger)priority;

- (BOOL)dismissAfterResponse;

- (BOOL)listenAfterResponse;

- (void)contextCleared;

@end

@protocol AXParser <NSObject>

@required

- (id)requestForText:(NSString*)text;

@end

@protocol AXLocalizedIntent <NSObject>

@required

- (NSDictionary*)parsers;

- (id)responseForRequest:(id)request refId:(NSString*)refId;

@optional

- (id)requestForToken:(NSString*)text;

- (NSInteger)priority;
- (BOOL)dismissAfterResponse;
- (BOOL)listenAfterResponse;
- (void)contextCleared;

@end

#endif
