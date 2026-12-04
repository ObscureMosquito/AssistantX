#import "AXNetwork.h"
#import <SystemConfiguration/SystemConfiguration.h>
#import <netinet/in.h>

#define AX_NETWORK_DEFAULT_TIMEOUT 15.0
#define AX_NETWORK_UNAVAILABLE_RECHECK_DELAY 0.75
#define AX_NETWORK_UNAVAILABLE_RECHECKS 2

@interface AXCoreNetworkOperation : NSObject
@property (nonatomic, copy) AXCoreNetworkStarter starter;
@property (nonatomic, copy) AXCoreNetworkCompletion completion;
@property (nonatomic, assign) NSTimeInterval timeout;
@property (nonatomic, assign) BOOL finished;
@property (nonatomic, assign) NSUInteger unavailableRechecksRemaining;
- (void)begin;
- (void)completeWithResult:(id)result error:(id)error status:(AXCoreNetworkResult)status;
@end

AXCoreNetworkReachability AXCoreNetworkReachabilityStatus(void)
{
    struct sockaddr_in address;
    memset(&address, 0, sizeof(address));
    address.sin_len = sizeof(address);
    address.sin_family = AF_INET;

    SCNetworkReachabilityRef reachability =
        SCNetworkReachabilityCreateWithAddress(NULL, (const struct sockaddr*)&address);
    if (!reachability) {
        return AXCoreNetworkReachabilityUnknown;
    }

    SCNetworkReachabilityFlags flags = 0;
    BOOL readFlags = SCNetworkReachabilityGetFlags(reachability, &flags);
    CFRelease(reachability);
    if (!readFlags) {
        return AXCoreNetworkReachabilityUnknown;
    }

    if (!(flags & kSCNetworkReachabilityFlagsReachable)) {
        return AXCoreNetworkReachabilityUnavailable;
    }

    BOOL needsConnection = (flags & kSCNetworkReachabilityFlagsConnectionRequired) != 0;
    BOOL canConnectAutomatically =
        (flags & (kSCNetworkReachabilityFlagsConnectionOnDemand | kSCNetworkReachabilityFlagsConnectionOnTraffic)) !=
            0 &&
        (flags & kSCNetworkReachabilityFlagsInterventionRequired) == 0;
    return (!needsConnection || canConnectAutomatically) ? AXCoreNetworkReachabilityAvailable
                                                         : AXCoreNetworkReachabilityUnavailable;
}

@implementation AXCoreNetworkOperation

- (void)begin
{
    if (AXCoreNetworkReachabilityStatus() == AXCoreNetworkReachabilityUnavailable) {
        if (self.unavailableRechecksRemaining > 0) {
            self.unavailableRechecksRemaining--;
            dispatch_after(
                dispatch_time(DISPATCH_TIME_NOW, (int64_t)(AX_NETWORK_UNAVAILABLE_RECHECK_DELAY * NSEC_PER_SEC)),
                dispatch_get_main_queue(), ^{
                    [self begin];
                });
            return;
        }

        [self completeWithResult:nil error:nil status:AXCoreNetworkResultUnavailable];
        return;
    }

    NSTimeInterval timeout = self.timeout > 0 ? self.timeout : AX_NETWORK_DEFAULT_TIMEOUT;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self completeWithResult:nil error:nil status:AXCoreNetworkResultTimedOut];
    });

    AXCoreNetworkStarter starter = [[self.starter copy] autorelease];
    self.starter = nil;
    if (!starter) {
        [self completeWithResult:nil error:nil status:AXCoreNetworkResultFailed];
        return;
    }

    AXCoreNetworkFinish finish = [[^(id result, id error) {
        id keptResult = [result retain];
        id keptError = [error retain];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self completeWithResult:keptResult error:keptError
                              status:keptError ? AXCoreNetworkResultFailed : AXCoreNetworkResultSucceeded];
            [keptResult release];
            [keptError release];
        });
    } copy] autorelease];

    @try {
        starter(finish);
    } @catch (NSException* exception) {
        [self completeWithResult:nil error:exception status:AXCoreNetworkResultFailed];
    }
}

- (void)completeWithResult:(id)result error:(id)error status:(AXCoreNetworkResult)status
{
    if (self.finished) {
        return;
    }

    self.finished = YES;

    AXCoreNetworkCompletion completion = [[self.completion copy] autorelease];
    self.completion = nil;
    self.starter = nil;
    if (completion) {
        completion(result, error, status);
    }
}

- (void)dealloc
{
    [_starter release];
    [_completion release];
    [super dealloc];
}

@end

void AXCorePerformNetworkOperation(NSTimeInterval timeoutSeconds, AXCoreNetworkStarter starter,
                                   AXCoreNetworkCompletion completion)
{
    AXCoreNetworkOperation* operation = [[AXCoreNetworkOperation alloc] init];
    operation.timeout = timeoutSeconds;
    operation.unavailableRechecksRemaining = AX_NETWORK_UNAVAILABLE_RECHECKS;
    operation.starter = starter;
    operation.completion = completion;

    // Deferred so the intent returns its deferred sentinel before completion
    dispatch_async(dispatch_get_main_queue(), ^{
        [operation begin];
    });
    [operation release];
}
