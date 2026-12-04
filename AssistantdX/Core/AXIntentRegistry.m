#import "AXIntentRegistry.h"
#import "AXLog.h"
#import "AXLanguage.h"

#define AX_LOG(...) AXLogWrite(@"[AX/Intent] " __VA_ARGS__)

id AXDeferredResponseSentinel(void)
{
    static id sentinel = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sentinel = [[NSObject alloc] init];
    });
    return sentinel;
}

static BOOL AXIntentIsLocalized(id intent)
{
    return [intent respondsToSelector:@selector(parsers)] &&
           [intent respondsToSelector:@selector(responseForRequest:refId:)];
}

@interface AXIntentEntry : NSObject
@property (nonatomic, retain) id intent;
@property (nonatomic, copy) NSString* pluginID;
@property (nonatomic, assign) NSInteger priority;
@property (nonatomic, retain) NSDictionary* parsers;
@end

@implementation AXIntentEntry
- (void)dealloc
{
    [_intent release];
    [_pluginID release];
    [_parsers release];
    [super dealloc];
}

- (NSString*)name
{
    return NSStringFromClass([self.intent class]);
}

- (id)requestForText:(NSString*)text language:(NSString*)language
{
    id intent = self.intent;
    if ([intent respondsToSelector:@selector(requestForToken:)]) {
        id request = [intent requestForToken:text];
        if (request) {
            return request;
        }
    }

    NSString* code = AXLanguageMatch([self.parsers allKeys], language);
    id parser = code ? [self.parsers objectForKey:code] : nil;
    return parser ? [parser requestForText:text] : nil;
}

- (id)responseForText:(NSString*)text refId:(NSString*)refId language:(NSString*)language
{
    if (!self.parsers) {
        return [self.intent responseForText:text refId:refId];
    }

    id request = [self requestForText:text language:language];
    return request ? [self.intent responseForRequest:request refId:refId] : nil;
}
@end

@implementation AXIntentRegistry {
    NSMutableArray* _entries;
    NSMutableDictionary* _pluginLanguages;
    NSString* _loadingPluginID;
    AXIntentEntry* _asking;
}

+ (instancetype)sharedRegistry
{
    static AXIntentRegistry* instance = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        instance = [[AXIntentRegistry alloc] init];
    });
    return instance;
}

- (instancetype)init
{
    if ((self = [super init])) {
        _entries = [[NSMutableArray alloc] init];
        _pluginLanguages = [[NSMutableDictionary alloc] init];
    }

    return self;
}

- (void)setLoadingPluginID:(NSString*)pluginID
{
    @synchronized(self) {
        [_loadingPluginID release];
        _loadingPluginID = [pluginID copy];
    }
}

- (void)setLanguages:(NSArray*)languages forPlugin:(NSString*)pluginID
{
    if (!pluginID) {
        return;
    }

    @synchronized(self) {
        _pluginLanguages[pluginID] = [[languages copy] autorelease] ?: @[];
    }
}

- (BOOL)plugin:(NSString*)pluginID speaks:(NSString*)language
{
    @synchronized(self) {
        return AXLanguageMatch(_pluginLanguages[pluginID], language) != nil;
    }
}

- (NSArray*)parserLanguagesForPlugin:(NSString*)pluginID
{
    NSMutableSet* codes = [NSMutableSet set];
    @synchronized(self) {
        for (AXIntentEntry* entry in _entries) {
            if ([entry.pluginID isEqualToString:pluginID] && entry.parsers) {
                [codes addObjectsFromArray:[entry.parsers allKeys]];
            }
        }
    }
    return [codes allObjects];
}

static NSInteger AXIntentPriority(id intent)
{
    if (![intent respondsToSelector:@selector(priority)]) {
        return 0;
    }

    // Typed call because other classes declare -priority with another return type
    @try {
        return ((NSInteger (*)(id, SEL))[intent methodForSelector:@selector(priority)])(intent, @selector(priority));
    } @catch (NSException* e) {
        AX_LOG(@"%@ -priority threw %@, using 0", NSStringFromClass([intent class]), e.reason);
        return 0;
    }
}

static BOOL AXIntentFlag(id intent, SEL selector)
{
    if (![intent respondsToSelector:selector]) {
        return NO;
    }

    @try {
        return ((BOOL (*)(id, SEL))[intent methodForSelector:selector])(intent, selector);
    } @catch (NSException* e) {
        AX_LOG(@"%@ -%@ threw: %@", NSStringFromClass([intent class]), NSStringFromSelector(selector), e.reason);
        return NO;
    }
}

+ (BOOL)dismissAfterResponseForIntent:(id)intent
{
    return AXIntentFlag(intent, @selector(dismissAfterResponse));
}

+ (BOOL)listenAfterResponseForIntent:(id)intent
{
    return AXIntentFlag(intent, @selector(listenAfterResponse));
}

static NSDictionary* AXIntentParsers(id intent)
{
    NSDictionary* given = nil;
    @try {
        given = [intent parsers];
    } @catch (NSException* e) {
        AX_LOG(@"%@ -parsers threw: %@", NSStringFromClass([intent class]), e.reason);
    }
    NSMutableDictionary* parsers = [NSMutableDictionary dictionary];
    if (![given isKindOfClass:[NSDictionary class]]) {
        given = nil;
    }

    for (id code in given) {
        id parser = [given objectForKey:code];
        if ([code isKindOfClass:[NSString class]] && [code length] &&
            [parser respondsToSelector:@selector(requestForText:)]) {
            parsers[code] = parser;
        } else {
            AX_LOG(@"%@: ignoring parser %@ for %@ (needs a language code "
                   @"and -requestForText:)",
                   NSStringFromClass([intent class]), parser, code);
        }
    }
    return parsers;
}

- (void)registerIntent:(id)intent
{
    BOOL localized = AXIntentIsLocalized(intent);
    if (!intent || (!localized && ![intent respondsToSelector:@selector(responseForText:refId:)])) {
        AX_LOG(@"not an intent: %@", intent);
        return;
    }

    AXIntentEntry* entry = [[[AXIntentEntry alloc] init] autorelease];
    entry.intent = intent;
    entry.priority = AXIntentPriority(intent);
    if (localized) {
        entry.parsers = AXIntentParsers(intent);
    }

    NSUInteger total;
    @synchronized(self) {
        entry.pluginID = _loadingPluginID;
        [_entries addObject:entry];
        [_entries sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(AXIntentEntry* a, AXIntentEntry* b) {
            if (a.priority < b.priority) {
                return NSOrderedDescending;
            }

            if (a.priority > b.priority) {
                return NSOrderedAscending;
            }

            return NSOrderedSame;
        }];
        total = _entries.count;
    }
    AX_LOG(@"registered %@ (priority=%ld%@, %lu total)", [entry name], (long)entry.priority,
           localized
               ? [NSString stringWithFormat:@", parses %@", [[entry.parsers allKeys] componentsJoinedByString:@" "]]
               : @"",
           (unsigned long)total);
}

- (BOOL)claimsToken:(NSString*)text
{
    if (text.length == 0) {
        return NO;
    }

    NSArray* snapshot;
    @synchronized(self) {
        snapshot = [[_entries copy] autorelease];
    }
    for (AXIntentEntry* entry in snapshot) {
        id intent = entry.intent;
        if (![intent respondsToSelector:@selector(requestForToken:)]) {
            continue;
        }

        id request = nil;
        @try {
            request = [intent requestForToken:text];
        } @catch (NSException* e) {
            request = nil;
        }
        if (request) {
            return YES;
        }
    }
    return NO;
}

- (id)responseForText:(NSString*)text
                refId:(NSString*)refId
        matchedIntent:(id*)outIntent
          onlyPlugins:(NSSet*)plugins
             language:(NSString*)language
{
    if (outIntent) {
        *outIntent = nil;
    }

    if (text.length == 0) {
        return nil;
    }

    NSMutableArray* snapshot;
    @synchronized(self) {
        snapshot = [[_entries mutableCopy] autorelease];
        if (_asking && [snapshot containsObject:_asking]) {
            [snapshot removeObject:_asking];
            [snapshot insertObject:_asking atIndex:0];
        }

        [_asking release];
        _asking = nil;
    }
    for (AXIntentEntry* entry in snapshot) {
        NSString* owner = entry.pluginID;
        if (plugins && (!owner || ![plugins containsObject:owner])) {
            continue;
        }

        if (language && owner && ![self plugin:owner speaks:language]) {
            continue;
        }

        id response = nil;
        @try {
            response = [entry responseForText:text refId:refId language:language];
        } @catch (NSException* e) {
            AX_LOG(@"%@ threw on \"%@\": %@", [entry name], text, e.reason);
            response = nil;
        }

        if (response) {
            AX_LOG(@"%@ handled \"%@\"", [entry name], text);
            if (outIntent) {
                *outIntent = entry.intent;
            }

            if ([AXIntentRegistry listenAfterResponseForIntent:entry.intent]) {
                @synchronized(self) {
                    [_asking release];
                    _asking = [entry retain];
                }
            }

            return response;
        }
    }
    return nil;
}

- (void)contextCleared
{
    NSArray* snapshot;
    @synchronized(self) {
        [_asking release];
        _asking = nil;
        snapshot = [[_entries copy] autorelease];
    }
    for (AXIntentEntry* entry in snapshot) {
        if (![entry.intent respondsToSelector:@selector(contextCleared)]) {
            continue;
        }

        @try {
            [entry.intent contextCleared];
        } @catch (NSException* e) {
            AX_LOG(@"%@ -contextCleared threw: %@", [entry name], e.reason);
        }
    }
}

- (void)dealloc
{
    [_asking release];
    [_entries release];
    [_pluginLanguages release];
    [_loadingPluginID release];
    [super dealloc];
}

@end
