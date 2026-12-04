#import "AXPluginLoader.h"
#import "AXLog.h"
#import "AXHostAPI.h"
#import "AssistantXPlugin.h"
#import "../Core/AXIntentRegistry.h"
#import "../Core/AXPlatform.h"
#import "../Core/AXLanguage.h"
#import "../Core/AXSettings.h"
#import <dlfcn.h>

#define AX_LOG(...) AXLogWrite(@"[AX/Loader] " __VA_ARGS__)
#define AX_PLUGINS_DIR @"/Library/Application Support/AssistantX/Plugins"
#define AX_HOST_VERSION @"1.0"

static int AXVersionCompare(NSString* a, NSString* b)
{
    NSArray* pa = [a componentsSeparatedByString:@"."];
    NSArray* pb = [b componentsSeparatedByString:@"."];
    NSUInteger n = MAX(pa.count, pb.count);
    for (NSUInteger i = 0; i < n; i++) {
        NSInteger va = (i < pa.count) ? [pa[i] integerValue] : 0;
        NSInteger vb = (i < pb.count) ? [pb[i] integerValue] : 0;
        if (va < vb) {
            return -1;
        }

        if (va > vb) {
            return 1;
        }
    }
    return 0;
}

static BOOL AXPluginEnabled(NSString* identifier, NSDictionary* prefs)
{
    id enabledDict = prefs[AX_SETTING_PLUGINS_ENABLED];
    if ([enabledDict isKindOfClass:[NSDictionary class]]) {
        id listed = enabledDict[identifier];
        if ([listed isKindOfClass:[NSNumber class]]) {
            return [listed boolValue];
        }
    }

    return YES;
}

static NSMutableDictionary* sAnswerLocallyDefaults;

static id AXAnswerLocallyLock(void)
{
    static id lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        lock = [[NSObject alloc] init];
    });
    return lock;
}

NSSet* AXPluginLoaderAnswerLocallyIDs(void)
{
    NSMutableSet* ids = [NSMutableSet set];
    id chosen = [AXSettings() objectForKey:AX_SETTING_ANSWER_LOCALLY];
    if (![chosen isKindOfClass:[NSDictionary class]]) {
        chosen = nil;
    }

    @synchronized(AXAnswerLocallyLock()) {
        for (NSString* pid in sAnswerLocallyDefaults) {
            id mine = [chosen objectForKey:pid];
            BOOL local =
                [mine isKindOfClass:[NSNumber class]] ? [mine boolValue] : [sAnswerLocallyDefaults[pid] boolValue];
            if (local) {
                [ids addObject:pid];
            }
        }
    }
    return ids;
}

static BOOL AXLoadPluginAtPath(NSString* bundlePath, NSDictionary* prefs)
{
    NSString* infoPath = [bundlePath stringByAppendingPathComponent:@"Info.plist"];
    NSDictionary* info = [NSDictionary dictionaryWithContentsOfFile:infoPath];
    if (![info isKindOfClass:[NSDictionary class]]) {
        AX_LOG(@"%@ skipped (Info.plist missing or invalid)", bundlePath.lastPathComponent);
        return NO;
    }

    NSString* identifier = info[@"AXBundleIdentifier"];
    NSString* display = info[@"AXDisplayName"];
    NSString* pversion = info[@"AXPluginVersion"];
    NSString* executable = info[@"AXExecutable"];
    id abiValue = info[@"AXABIVersion"];

    if (![identifier isKindOfClass:[NSString class]] || identifier.length == 0 ||
        ![executable isKindOfClass:[NSString class]] || executable.length == 0 ||
        ![abiValue isKindOfClass:[NSNumber class]]) {
        AX_LOG(@"%@ skipped (missing manifest keys AXBundleIdentifier/AXExecutable/AXABIVersion)",
               bundlePath.lastPathComponent);
        return NO;
    }
    if (![display isKindOfClass:[NSString class]]) {
        display = identifier;
    }

    if (![pversion isKindOfClass:[NSString class]]) {
        pversion = @"?";
    }

    BOOL core = [info[@"AXCore"] boolValue] && [identifier hasPrefix:@"com.skyglow.assistantx."];
    if (!core && !AXPluginEnabled(identifier, prefs)) {
        AX_LOG(@"%@ (%@) disabled, skipped", display, identifier);
        return NO;
    }

    @synchronized(AXAnswerLocallyLock()) {
        if (!sAnswerLocallyDefaults) {
            sAnswerLocallyDefaults = [[NSMutableDictionary alloc] init];
        }

        sAnswerLocallyDefaults[identifier] = @([info[@"AXAnswerLocallyByDefault"] boolValue]);
    }

    uint32_t pluginABI = [abiValue unsignedIntValue];
    if ((pluginABI >> 16) != AX_PLUGIN_ABI_MAJOR) {
        AX_LOG(@"%@ skipped (ABI major mismatch, plugin=0x%08x host=0x%08x)", identifier, pluginABI,
               AX_PLUGIN_ABI_VERSION);
        return NO;
    }

    NSString* minHost = info[@"AXMinHostVersion"];
    if ([minHost isKindOfClass:[NSString class]] && minHost.length && AXVersionCompare(AX_HOST_VERSION, minHost) < 0) {
        AX_LOG(@"%@ skipped (needs host >= %@, have %@)", identifier, minHost, AX_HOST_VERSION);
        return NO;
    }

    NSString* minOS = info[@"AXMinimumOSVersion"];
    NSString* osVersion = [NSString stringWithFormat:@"%u.%u.%u", (unsigned)AX_OS_VERSION_MAJOR(AXPlatformVersion()),
                                                     (unsigned)AX_OS_VERSION_MINOR(AXPlatformVersion()),
                                                     (unsigned)AX_OS_VERSION_PATCH(AXPlatformVersion())];
    if ([minOS isKindOfClass:[NSString class]] && minOS.length && AXVersionCompare(osVersion, minOS) < 0) {
        AX_LOG(@"%@ skipped (needs iOS %@, running %@)", identifier, minOS, osVersion);
        return NO;
    }

    NSString* dylibPath = [bundlePath stringByAppendingPathComponent:executable];
    if (![[NSFileManager defaultManager] fileExistsAtPath:dylibPath]) {
        AX_LOG(@"%@ skipped (executable %@ not found)", identifier, executable);
        return NO;
    }

    dlerror();
    void* handle = dlopen([dylibPath fileSystemRepresentation], RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        AX_LOG(@"%@ dlopen failed (%s)", identifier, dlerror());
        return NO;
    }

    dlerror();
    AXPluginMainFn entry = (AXPluginMainFn)dlsym(handle, "AXPluginMain");
    if (!entry) {
        AX_LOG(@"%@ skipped (no AXPluginMain symbol, %s)", identifier, dlerror());
        return NO;
    }

    NSArray* languages = AXBundleLanguages(bundlePath);
    if (languages.count == 0) {
        AX_LOG(@"%@ has no <language>.lproj folder (answers in no language)", identifier);
    }

    AXIntentRegistry* registry = [AXIntentRegistry sharedRegistry];
    [registry setLanguages:languages forPlugin:identifier];
    [registry setLoadingPluginID:identifier];
    const AXPluginInterface* iface = NULL;
    @try {
        iface = entry(AXHostAPIShared(), AX_PLUGIN_ABI_VERSION);
    } @catch (NSException* e) {
        [registry setLoadingPluginID:nil];
        AX_LOG(@"%@ skipped (AXPluginMain threw %@)", identifier, e.reason);
        return NO;
    }
    [registry setLoadingPluginID:nil];

    NSArray* parsed = [registry parserLanguagesForPlugin:identifier];
    if (parsed.count) {
        for (NSString* code in parsed) {
            if (!AXLanguageMatch(languages, code)) {
                AX_LOG(@"%@ parses \"%@\" without %@.lproj (cannot answer in it)", identifier, code, code);
            }
        }
        for (NSString* code in languages) {
            if (!AXLanguageMatch(parsed, code)) {
                AX_LOG(@"%@ has %@.lproj without a parser for \"%@\"", identifier, code, code);
            }
        }
    }

    if (!iface) {
        AX_LOG(@"%@ skipped (AXPluginMain returned NULL)", identifier);
        return NO;
    }

    if ((iface->abiVersion >> 16) != AX_PLUGIN_ABI_MAJOR) {
        AX_LOG(@"%@ registration ignored (runtime ABI major mismatch 0x%08x)", identifier, iface->abiVersion);
        return NO;
    }

    AX_LOG(@"loaded %s v%s (%s, abi=0x%08x, %@)", iface->displayName ? iface->displayName : [display UTF8String],
           iface->version ? iface->version : [pversion UTF8String],
           iface->identifier ? iface->identifier : [identifier UTF8String], iface->abiVersion,
           [languages componentsJoinedByString:@" "]);
    return YES;
}

static dispatch_group_t AXPluginLoaderGroup(void)
{
    static dispatch_group_t group;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        group = dispatch_group_create();
    });
    return group;
}

void AXPluginLoaderLoadAllAsync(dispatch_queue_t queue)
{
    dispatch_group_async(AXPluginLoaderGroup(), queue, ^{
        AXPluginLoaderLoadAll();
    });
}

BOOL AXPluginLoaderWaitUntilLoaded(NSTimeInterval seconds)
{
    dispatch_group_t group = AXPluginLoaderGroup();
    if (dispatch_group_wait(group, DISPATCH_TIME_NOW) == 0) {
        return YES;
    }

    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    BOOL loaded = dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC))) == 0;
    AX_LOG(@"a request waited %.0f ms for the plugins%@", (CFAbsoluteTimeGetCurrent() - start) * 1000.0,
           loaded ? @"" : @" and goes on without the rest");
    return loaded;
}

void AXPluginLoaderLoadAll(void)
{
    static BOOL done = NO;
    if (done) {
        return;
    }

    done = YES;

    @autoreleasepool {
        NSDictionary* prefs = AXSettings() ?: @{};

        NSFileManager* fm = [NSFileManager defaultManager];
        NSError* err = nil;
        NSArray* entries = [fm contentsOfDirectoryAtPath:AX_PLUGINS_DIR error:&err];
        if (!entries) {
            AX_LOG(@"no plugins directory at %@ (%@)", AX_PLUGINS_DIR, err.localizedDescription ?: @"empty");
            return;
        }

        NSUInteger loaded = 0, seen = 0;
        for (NSString* name in entries) {
            if ([name hasPrefix:@"."]) {
                continue;
            }

            if (![name.pathExtension isEqualToString:@"asxplugin"]) {
                continue;
            }

            seen++;
            NSString* path = [AX_PLUGINS_DIR stringByAppendingPathComponent:name];
            BOOL ok = NO;
            @try {
                ok = AXLoadPluginAtPath(path, prefs);
            } @catch (NSException* e) {
                AX_LOG(@"unhandled exception loading %@: %@", name, e.reason);
            }
            if (ok) {
                loaded++;
            }
        }
        AX_LOG(@"plugin load complete: %lu/%lu loaded", (unsigned long)loaded, (unsigned long)seen);
    }
}
