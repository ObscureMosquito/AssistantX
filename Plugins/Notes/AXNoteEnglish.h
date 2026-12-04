#ifndef ASSISTANTX_AX_NOTE_ENGLISH_H
#define ASSISTANTX_AX_NOTE_ENGLISH_H

#import "AXNoteRequest.h"
#import "AssistantXPluginSDK.h"

@interface AXNoteEnglish : NSObject <AXParser>
+ (AXNoteEnglish*)shared;
@end

#endif
