#import "AXTimerCheckIntent.h"
#import "AXTimerSynth.h"
#import "AssistantXPluginSDK.h"

@implementation AXTimerCheckIntent

- (NSInteger)priority { return 20; }

- (id)responseForText:(NSString *)text refId:(NSString *)refId {
    NSString *lower = [text lowercaseString];

    BOOL hasHow  = [lower rangeOfString:@"how"].location  != NSNotFound;
    BOOL hasLeft = [lower rangeOfString:@"left"].location != NSNotFound;
    BOOL hasLong = [lower rangeOfString:@"long"].location != NSNotFound;
    BOOL hasMuch = [lower rangeOfString:@"much"].location != NSNotFound;
    BOOL isHowLeft = hasHow && hasLeft && (hasLong || hasMuch);

    BOOL isShowTimer =
        [lower rangeOfString:@"show"].location  != NSNotFound &&
        [lower rangeOfString:@"timer"].location != NSNotFound;

    if (!(isHowLeft || isShowTimer)) return nil;

    id cmd = AXSynthTimerGet(refId);
    if (cmd) AXInjectAceObject(cmd);
    return AXDeferredResponseSentinel();
}

@end
