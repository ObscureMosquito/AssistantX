#ifndef ASSISTANTX_AX_SPEEX_DECODER_H
#define ASSISTANTX_AX_SPEEX_DECODER_H

#import <Foundation/Foundation.h>

@interface AXSpeexDecoder : NSObject

- (instancetype)initWithSampleRate:(double)sampleRate;

- (BOOL)decodePacket:(NSData*)packet into:(NSMutableData*)pcm;

@property (nonatomic, readonly) NSTimeInterval decodeTime;

@end

#endif
