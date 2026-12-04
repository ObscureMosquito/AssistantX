#ifndef ASSISTANTX_AX_APPLICATION_REQUEST_H
#define ASSISTANTX_AX_APPLICATION_REQUEST_H

#import <Foundation/Foundation.h>

typedef NSString* (*AXApplicationNameForm)(NSString* displayName);

@interface AXApplicationRequest : NSObject
@property (nonatomic, copy) NSString* pickedBundleIdentifier;
@property (nonatomic, assign) BOOL definiteVerb;
@property (nonatomic, copy) NSString* spokenName;
@property (nonatomic, copy) NSString* name;
@property (nonatomic, assign) AXApplicationNameForm nameForm;
@end

#endif
