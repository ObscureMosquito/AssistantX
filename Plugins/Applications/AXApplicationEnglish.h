#ifndef ASSISTANTX_AX_APPLICATION_PARSE_ENGLISH_H
#define ASSISTANTX_AX_APPLICATION_PARSE_ENGLISH_H

#import "AXApplicationRequest.h"
#import "AssistantXPluginSDK.h"

@interface AXApplicationEnglish : NSObject <AXParser>
@end

NSString* AXApplicationEnglishNameForm(NSString* displayName);

#endif
