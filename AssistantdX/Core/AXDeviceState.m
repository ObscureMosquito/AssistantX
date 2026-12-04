#import "AXDeviceState.h"
#import "AXLog.h"
#import "AXPlatform.h"
#import <objc/message.h>
#import <objc/runtime.h>

#define AX_LOG(...) AXLogWrite(@"[AX/DeviceState] " __VA_ARGS__)

static volatile int sAXCachedLockState = -1;

@interface AXDeviceUnlockWaiter : NSObject
@property (nonatomic, copy) void (^completion)(BOOL);
@property (nonatomic, assign) BOOL finished;
@end

@implementation AXDeviceUnlockWaiter
- (void)dealloc
{
    self.completion = nil;
    [super dealloc];
}
@end

static NSMutableSet* AXDeviceUnlockWaiters(void)
{
    static NSMutableSet* waiters = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        waiters = [[NSMutableSet alloc] init];
    });
    return waiters;
}

static void AXDeviceFinishWaiter(AXDeviceUnlockWaiter* waiter, BOOL unlocked)
{
    if (!waiter || waiter.finished) {
        return;
    }

    waiter.finished = YES;
    void (^completion)(BOOL) = [[waiter.completion copy] autorelease];
    waiter.completion = nil;
    [AXDeviceUnlockWaiters() removeObject:waiter];
    if (completion) {
        completion(unlocked);
    }
}

BOOL AXDeviceStateIsLocked(void)
{
    return sAXCachedLockState == 1;
}

void AXDeviceStateWhenUnlocked(NSTimeInterval timeoutSeconds, void (^completion)(BOOL unlocked))
{
    if (!completion) {
        return;
    }

    void (^heldCompletion)(BOOL) = [completion copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!AXDeviceStateIsLocked()) {
            heldCompletion(YES);
            [heldCompletion release];
            return;
        }

        AXDeviceUnlockWaiter* waiter = [[[AXDeviceUnlockWaiter alloc] init] autorelease];
        waiter.completion = heldCompletion;
        [heldCompletion release];
        [AXDeviceUnlockWaiters() addObject:waiter];

        NSTimeInterval boundedTimeout = MAX(1.0, timeoutSeconds);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(boundedTimeout * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
                           if (!waiter.finished) {
                               AX_LOG(@"unlock wait timed out after %.1fs", boundedTimeout);
                               AXDeviceFinishWaiter(waiter, NO);
                           }
                       });
    });
}

void AXDeviceStateDidChange(BOOL locked)
{
    int previous = sAXCachedLockState;
    sAXCachedLockState = locked ? 1 : 0;
    AX_LOG(@"lock state %@ -> %@", previous == 1 ? @"locked" : (previous == 0 ? @"unlocked" : @"unknown"),
           locked ? @"locked" : @"unlocked");
    if (locked) {
        return;
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        NSArray* snapshot = [[AXDeviceUnlockWaiters() allObjects] retain];
        for (AXDeviceUnlockWaiter* waiter in snapshot) {
            AXDeviceFinishWaiter(waiter, YES);
        }
        [snapshot release];
    });
}
