#ifndef ASSISTANTX_AX_ALARM_PARSE_ENGLISH_H
#define ASSISTANTX_AX_ALARM_PARSE_ENGLISH_H

#import "AXAlarmRequest.h"
#import "AssistantXPluginSDK.h"

@interface AXAlarmEnglish : NSObject <AXParser>
+ (AXAlarmEnglish*)shared;
@end

#endif
