#ifndef ASSISTANTX_AX_NETWORK_H
#define ASSISTANTX_AX_NETWORK_H

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, AXCoreNetworkReachability) {
    AXCoreNetworkReachabilityUnknown = 0,
    AXCoreNetworkReachabilityUnavailable = 1,
    AXCoreNetworkReachabilityAvailable = 2,
};

typedef NS_ENUM(NSInteger, AXCoreNetworkResult) {
    AXCoreNetworkResultSucceeded = 0,
    AXCoreNetworkResultUnavailable = 1,
    AXCoreNetworkResultTimedOut = 2,
    AXCoreNetworkResultFailed = 3,
};

#ifdef __cplusplus
extern "C" {
#endif

typedef void (^AXCoreNetworkFinish)(id result, id error);
typedef void (^AXCoreNetworkStarter)(AXCoreNetworkFinish finish);
typedef void (^AXCoreNetworkCompletion)(id result, id error, AXCoreNetworkResult status);

AXCoreNetworkReachability AXCoreNetworkReachabilityStatus(void);

void AXCorePerformNetworkOperation(NSTimeInterval timeoutSeconds, AXCoreNetworkStarter starter,
                                   AXCoreNetworkCompletion completion);

#ifdef __cplusplus
}
#endif

#endif
