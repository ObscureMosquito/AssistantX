#import "AXRecognizer.h"
#import "AXLog.h"
#import "AXASRRecognizer.h"

#define AX_LOG(...) AXLogWrite(@"[AX/Recognizer] " __VA_ARGS__)

id<AXRecognizer> AXActiveRecognizer(void)
{
    static id<AXRecognizer> sRecognizer = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sRecognizer = [[AXASRRecognizer sharedInstance] retain];
        AX_LOG(@"engine: axasr");
    });
    return sRecognizer;
}
