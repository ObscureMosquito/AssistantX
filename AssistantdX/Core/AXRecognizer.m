#import "AXRecognizer.h"
#import "AXVosk.h"

#define AX_LOG(...) NSLog(@"[AX/Recognizer] " __VA_ARGS__)

id<AXRecognizer> AXActiveRecognizer(void)
{
    static id<AXRecognizer> sRecognizer = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sRecognizer = [[AXVosk sharedInstance] retain];
        AX_LOG(@"engine: vosk");
    });
    return sRecognizer;
}
