#ifndef ASSISTANTX_AX_RESPONSE_BUILDER_H
#define ASSISTANTX_AX_RESPONSE_BUILDER_H

#import <Foundation/Foundation.h>

@interface AXResponseBuilder : NSObject

+ (id)buildRequestCompletedWithRefId:(NSString*)refId;

+ (id)buildAddViewsCommandWithViews:(NSArray*)views refId:(NSString*)refId scrollToTop:(BOOL)scroll;

+ (NSString*)generateAceId;

+ (id)createSAObject:(NSString*)className;

+ (id)deepMutableCopy:(id)object;

+ (id)buildUtteranceWithText:(NSString*)text speakable:(NSString*)speakable identifier:(NSString*)identifier;

+ (id)buildUserUtteranceWithText:(NSString*)text;

@end

#endif