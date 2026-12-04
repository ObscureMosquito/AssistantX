#ifndef ASSISTANTX_AX_ASR_RECOGNIZER_H
#define ASSISTANTX_AX_ASR_RECOGNIZER_H

#import <Foundation/Foundation.h>
#import "AXRecognizer.h"

@interface AXASRRecognizer : NSObject <AXRecognizer>

+ (instancetype)sharedInstance;

@end

#endif
