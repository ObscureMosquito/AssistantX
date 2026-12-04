#import "AXAlarmViewIntent.h"
#import "AXAlarmSynth.h"
#import "AXAlarmEnglish.h"
#import "AssistantXPluginSDK.h"

@implementation AXAlarmViewIntent

- (NSInteger)priority
{
    return 21;
}

- (NSDictionary*)parsers
{
    return @{@"en" : [AXAlarmEnglish shared]};
}

- (id)responseForRequest:(id)request refId:(NSString*)refId
{
    if (((AXAlarmRequest*)request).action != AXAlarmRequestActionShow) {
        return nil;
    }

    id search = AXSynthAlarmSearch(refId);
    if (!search) {
        return AXSynthAddViewsWithUtterance(AXLocalizedString(@"list.unavailable"), refId);
    }

    AXSendCommand(search, 10.0, ^(id reply) {
        NSArray* results = AXAlarmResultsFromReply(reply);
        if (AXReplyFailed(reply)) {
            AXAlarmSay(AXLocalizedString(@"list.failed"), nil, refId);
        } else if (!results.count) {
            AXAlarmSay(AXLocalizedString(@"list.none"), nil, refId);
        } else {
            AXAlarmSay(AXAlarmSpokenList(results), AXAlarmListSnippet(results), refId);
        }
    });
    return AXDeferredResponseSentinel();
}

@end
