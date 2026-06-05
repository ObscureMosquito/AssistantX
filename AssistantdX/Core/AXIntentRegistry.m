#import "AXIntentRegistry.h"
#import "../Plugin/AXCrashGuard.h"

#define AX_LOG(...) NSLog(@"[AX/Intent] " __VA_ARGS__)

id AXDeferredResponseSentinel(void) {
    static id sentinel = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sentinel = [[NSObject alloc] init];
    });
    return sentinel;
}

@implementation AXIntentRegistry {
    NSMutableArray      *_intents;        // sorted high-to-low by priority
    NSMutableDictionary *_intentPlugins;  // class name -> plugin id
    NSString            *_loadingPluginID;
}

+ (instancetype)sharedRegistry {
    static AXIntentRegistry *instance = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[AXIntentRegistry alloc] init]; });
    return instance;
}

- (instancetype)init {
    if ((self = [super init])) {
        _intents        = [[NSMutableArray alloc] init];
        _intentPlugins  = [[NSMutableDictionary alloc] init];
    }
    return self;
}

- (void)setLoadingPluginID:(NSString *)pluginID {
    @synchronized (_intentPlugins) {
        [_loadingPluginID release];
        _loadingPluginID = [pluginID copy];
    }
}

- (NSString *)pluginIDForIntent:(id<AXIntent>)intent {
    NSString *key = NSStringFromClass([intent class]);
    if (!key) return nil;
    @synchronized (_intentPlugins) {
        return [[_intentPlugins[key] retain] autorelease];
    }
}

static NSInteger AXIntentPriority(id<AXIntent> intent) {
    // A throw here runs inside the sort comparator and would crash
    // registration, so contain it and treat a faulting priority as 0.
    if ([intent respondsToSelector:@selector(priority)]) {
        @try {
            return [intent priority];
        } @catch (NSException *e) {
            AX_LOG(@"%@ -priority threw: %@; defaulting to 0",
                   NSStringFromClass([intent class]), e.reason);
        }
    }
    return 0;
}

+ (BOOL)dismissAfterResponseForIntent:(id<AXIntent>)intent {
    if (![intent respondsToSelector:@selector(dismissAfterResponse)]) return NO;
    @try {
        return [intent dismissAfterResponse];
    } @catch (NSException *e) {
        AX_LOG(@"%@ -dismissAfterResponse threw: %@",
               NSStringFromClass([intent class]), e.reason);
        return NO;
    }
}

+ (BOOL)listenAfterResponseForIntent:(id<AXIntent>)intent {
    if (![intent respondsToSelector:@selector(listenAfterResponse)]) return NO;
    @try {
        return [intent listenAfterResponse];
    } @catch (NSException *e) {
        AX_LOG(@"%@ -listenAfterResponse threw: %@",
               NSStringFromClass([intent class]), e.reason);
        return NO;
    }
}

- (void)registerIntent:(id<AXIntent>)intent {
    if (!intent) return;
    @synchronized (_intentPlugins) {
        if (_loadingPluginID)
            _intentPlugins[NSStringFromClass([intent class])] = _loadingPluginID;
    }
    @synchronized (_intents) {
        [_intents addObject:intent];
        [_intents sortUsingComparator:^NSComparisonResult(id<AXIntent> a,
                                                          id<AXIntent> b) {
            NSInteger pa = AXIntentPriority(a);
            NSInteger pb = AXIntentPriority(b);
            if (pa < pb) return NSOrderedDescending;   // higher first
            if (pa > pb) return NSOrderedAscending;
            return NSOrderedSame;
        }];
    }
    AX_LOG(@"registered %@ (priority=%ld; %lu total)",
           NSStringFromClass([intent class]),
           (long)AXIntentPriority(intent),
           (unsigned long)_intents.count);
}

- (id)responseForText:(NSString *)text refId:(NSString *)refId {
    return [self responseForText:text refId:refId matchedIntent:NULL];
}

- (id)responseForText:(NSString *)text
                refId:(NSString *)refId
        matchedIntent:(id<AXIntent> *)outIntent
{
    if (outIntent) *outIntent = nil;
    if (text.length == 0) return nil;
    NSArray *snapshot;
    @synchronized (_intents) {
        snapshot = [[_intents copy] autorelease];
    }
    for (id<AXIntent> intent in snapshot) {
        id response = nil;
        [AXCrashGuard armRun:[self pluginIDForIntent:intent]];
        @try {
            response = [intent responseForText:text refId:refId];
        } @catch (NSException *e) {
            [AXCrashGuard disarm];
            continue;
        }
        [AXCrashGuard disarm];

        if (response) {
            AX_LOG(@"%@ handled \"%@\"", NSStringFromClass([intent class]), text);
            if (outIntent) *outIntent = intent;
            return response;
        }
    }
    return nil;
}

- (void)dealloc {
    [_intents release];
    [_intentPlugins release];
    [_loadingPluginID release];
    [super dealloc];
}

@end
