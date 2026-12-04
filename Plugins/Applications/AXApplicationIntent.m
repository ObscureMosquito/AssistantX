#import "AXApplicationIntent.h"
#import "AXApplicationCatalog.h"
#import "AXApplicationEnglish.h"
#import "AXApplicationSynth.h"
#import "AssistantXPluginSDK.h"

#define AX_LOG(...) AXPluginLogf("Applications", __VA_ARGS__)
#define AX_APPLICATION_TIMEOUT 10.0

@implementation AXApplicationIntent

- (NSInteger)priority
{
    return 30;
}

static id AXLaunchApplication(NSDictionary* application, NSString* refId)
{
    NSString* bundleIdentifier = application[AXApplicationBundleIdentifierKey];
    NSString* displayName = application[AXApplicationDisplayNameKey];

    BOOL punchOutLaunch = AXRunningOnOrAfterIOS(7, 0, 0);

    id command = punchOutLaunch ? AXSynthApplicationPunchOut(bundleIdentifier, displayName, refId)
                                : AXSynthApplicationLaunch(bundleIdentifier, refId);
    if (!command) {
        return AXSynthAddViewsWithUtterance(AXLocalizedString(@"open.unavailable"), refId);
    }

    NSString* opening = [NSString stringWithFormat:AXLocalizedString(@"open.opening"), displayName];
    id openingView = AXSynthAddViewsWithUtterance(opening, refId);

    if (openingView) {
        id launchStep = AXSynthResultCallback(0, @[ command ]);
        id speakStep = nil;
        if (launchStep) {
            @try {
                [openingView setValue:@[ launchStep ] forKey:@"callbacks"];
                speakStep = AXSynthResultCallback(0, @[ openingView ]);
            } @catch (NSException* exception) {
                AX_LOG(@"SAUIAddViews setCallbacks: failed: %@", exception.reason);
            }
        }

        id chain = speakStep ? AXSynthRequestCompletedWithCallbacks(refId, @[ speakStep ]) : nil;
        if (chain && AXInjectAceObject(chain)) {
            return AXDeferredResponseSentinel();
        }

        AX_LOG(@"speech-gated launch chain unavailable, launching immediately");
    }

    if (openingView) {
        AXInjectAceObject(openingView);
    }

    if (punchOutLaunch) {
        if (!AXInjectAceObject(command)) {
            return AXSynthAddViewsWithUtterance(AXLocalizedString(@"open.unavailable"), refId);
        }

        id completed = AXSynthRequestCompleted(refId);
        if (completed) {
            AXInjectAceObject(completed);
        }

        return AXDeferredResponseSentinel();
    }

    AXSendCommand(command, AX_APPLICATION_TIMEOUT, ^(id reply) {
        if (AXReplyFailed(reply)) {
            AX_LOG(@"launching %@ failed", bundleIdentifier);
            NSString* failed = displayName.length
                                   ? [NSString stringWithFormat:AXLocalizedString(@"open.failed"), displayName]
                                   : AXLocalizedString(@"open.failed.unknown");
            id view = AXSynthAddViewsWithUtterance(failed, refId);
            if (view) {
                AXInjectAceObject(view);
            }
        }

        id completed = AXSynthRequestCompleted(refId);
        if (completed) {
            AXInjectAceObject(completed);
        }
    });
    return AXDeferredResponseSentinel();
}

- (NSDictionary*)parsers
{
    return @{@"en" : [[[AXApplicationEnglish alloc] init] autorelease]};
}

- (id)requestForToken:(NSString*)text
{
    NSString* trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString* picked = AXApplicationBundleIdentifierFromResolution(trimmed);
    if (picked.length == 0) {
        return nil;
    }

    AXApplicationRequest* request = [[[AXApplicationRequest alloc] init] autorelease];
    request.pickedBundleIdentifier = picked;
    return request;
}

- (id)responseForRequest:(id)anyRequest refId:(NSString*)refId
{
    AXApplicationRequest* request = (AXApplicationRequest*)anyRequest;
    NSArray* catalog = AXApplicationCatalog();

    NSString* resolvedBundle = request.pickedBundleIdentifier;
    if (resolvedBundle.length > 0) {
        NSDictionary* resolved = AXApplicationWithBundleIdentifier(catalog, resolvedBundle);
        if (!resolved) {
            return AXSynthAddViewsWithUtterance(AXLocalizedString(@"open.uninstalled"), refId);
        }

        return AXLaunchApplication(resolved, refId);
    }

    NSArray* matches = AXApplicationsMatchingName(catalog, request.name, request.nameForm);
    if (!request.definiteVerb) {
        NSString* wanted = [request.name stringByReplacingOccurrencesOfString:@" " withString:@""];
        NSMutableArray* exact = [NSMutableArray array];
        for (NSDictionary* app in matches) {
            NSString* name = request.nameForm(app[AXApplicationDisplayNameKey]);
            if ([[name stringByReplacingOccurrencesOfString:@" " withString:@""] isEqualToString:wanted]) {
                [exact addObject:app];
            }
        }
        matches = exact;
    }

    if (matches.count == 1) {
        return AXLaunchApplication(matches[0], refId);
    }

    if (matches.count > 1) {
        id list = AXBuildApplicationDisambiguation(matches, refId);
        if (list) {
            return list;
        }
    }

    if (!request.definiteVerb) {
        return nil;
    }

    NSString* spokenName = request.spokenName;
    NSString* message = spokenName.length == 0 ? AXLocalizedString(@"find.none.unnamed")
                                               : [NSString stringWithFormat:AXLocalizedString(@"find.none"),
                                                                            AXRequestShownSpan(spokenName)];
    return AXSynthAddViewsWithUtterance(message, refId);
}

@end
