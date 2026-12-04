#ifndef ASSISTANTX_AX_REMINDER_ENGLISH_H
#define ASSISTANTX_AX_REMINDER_ENGLISH_H

#import "AXReminderRequest.h"
#import "AssistantXPluginSDK.h"

@interface AXReminderEnglish : NSObject <AXParser>
+ (AXReminderEnglish*)shared;
@end

#endif
