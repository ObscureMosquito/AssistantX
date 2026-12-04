#import "AXSpeexDecoder.h"
#import "AXLog.h"

#include <speex/speex.h>

#define AX_LOG(...) AXLogWrite(@"[AX/Speex] " __VA_ARGS__)

#define AX_SPEEX_PADDING_BITS 8

@implementation AXSpeexDecoder {
    void* _state;
    SpeexBits _bits;
    int _frameSize;
    BOOL _loggedLayout;
}

- (instancetype)initWithSampleRate:(double)sampleRate
{
    if (!(self = [super init])) {
        return nil;
    }

    int modeId = sampleRate >= 32000 ? SPEEX_MODEID_UWB : sampleRate >= 16000 ? SPEEX_MODEID_WB : SPEEX_MODEID_NB;
    _state = speex_decoder_init(speex_lib_get_mode(modeId));
    if (!_state) {
        AX_LOG(@"no Speex decoder for %.0f Hz", sampleRate);
        [self release];
        return nil;
    }

    int enhance = 1;
    speex_decoder_ctl(_state, SPEEX_SET_ENH, &enhance);
    speex_decoder_ctl(_state, SPEEX_GET_FRAME_SIZE, &_frameSize);
    speex_bits_init(&_bits);
    return self;
}

- (void)dealloc
{
    if (_state) {
        speex_bits_destroy(&_bits);
        speex_decoder_destroy(_state);
    }

    [super dealloc];
}

- (BOOL)decodePacket:(NSData*)packet into:(NSMutableData*)pcm
{
    if (!_state || packet.length == 0) {
        return YES;
    }

    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();

    speex_bits_read_from(&_bits, (char*)packet.bytes, (int)packet.length);
    spx_int16_t frame[_frameSize];
    int frames = 0;
    BOOL ok = YES;
    while (speex_bits_remaining(&_bits) >= AX_SPEEX_PADDING_BITS) {
        int result = speex_decode_int(_state, &_bits, frame);
        if (result == -1) {
            break;
        }

        if (result != 0 || speex_bits_remaining(&_bits) < 0) {
            AX_LOG(@"corrupt frame %d in a %lu-byte packet", frames, (unsigned long)packet.length);
            ok = NO;
            break;
        }

        [pcm appendBytes:frame length:_frameSize * sizeof(spx_int16_t)];
        frames++;
    }
    if (!_loggedLayout) {
        _loggedLayout = YES;
        AX_LOG(@"first packet: %lu bytes, %d frames of %d samples", (unsigned long)packet.length, frames, _frameSize);
    }

    _decodeTime += CFAbsoluteTimeGetCurrent() - start;
    return ok;
}

@end
