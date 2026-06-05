#import "AXPluginLoader.h"
#import "AXHostAPI.h"
#import "AXModelComposer.h"
#import "AXCrashGuard.h"
#import "AssistantXPlugin.h"
#import "../Core/AXIntentRegistry.h"
#import <dlfcn.h>

#define AX_LOG(...) NSLog(@"[AX/Loader] " __VA_ARGS__)
#define AX_PLUGINS_DIR  @"/Library/Application Support/AssistantX/Plugins"
#define AX_PREFS_PATH   @"/var/mobile/Library/Preferences/com.skyglow.assistantx.plist"
#define AX_HOST_VERSION @"1.0"

static int AXVersionCompare(NSString *a, NSString *b) {
    NSArray *pa = [a componentsSeparatedByString:@"."];
    NSArray *pb = [b componentsSeparatedByString:@"."];
    NSUInteger n = MAX(pa.count, pb.count);
    for (NSUInteger i = 0; i < n; i++) {
        NSInteger va = (i < pa.count) ? [pa[i] integerValue] : 0;
        NSInteger vb = (i < pb.count) ? [pb[i] integerValue] : 0;
        if (va < vb) return -1;
        if (va > vb) return  1;
    }
    return 0;
}

static BOOL AXPluginEnabled(NSString *identifier, NSDictionary *prefs) {
    id enabledDict = prefs[@"PluginsEnabled"];
    if ([enabledDict isKindOfClass:[NSDictionary class]]) {
        id listed = enabledDict[identifier];
        if ([listed isKindOfClass:[NSNumber class]]) return [listed boolValue];
    }
    return YES;
}

static BOOL AXLoadPluginAtPath(NSString *bundlePath, NSDictionary *prefs,
                              NSMutableArray *vocabOut) {
    NSString *infoPath = [bundlePath stringByAppendingPathComponent:@"Info.plist"];
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:infoPath];
    if (![info isKindOfClass:[NSDictionary class]]) {
        AX_LOG(@"no/invalid Info.plist in %@; skipping", bundlePath.lastPathComponent);
        return NO;
    }

    NSString *identifier = info[@"AXBundleIdentifier"];
    NSString *display    = info[@"AXDisplayName"];
    NSString *pversion   = info[@"AXPluginVersion"];
    NSString *executable = info[@"AXExecutable"];
    id        abiValue   = info[@"AXABIVersion"];

    if (![identifier isKindOfClass:[NSString class]] || identifier.length == 0 ||
        ![executable isKindOfClass:[NSString class]] || executable.length == 0 ||
        ![abiValue   isKindOfClass:[NSNumber class]]) {
        AX_LOG(@"%@: missing required manifest keys "
               @"(AXBundleIdentifier/AXExecutable/AXABIVersion); skipping",
               bundlePath.lastPathComponent);
        return NO;
    }
    if (![display isKindOfClass:[NSString class]])  display  = identifier;
    if (![pversion isKindOfClass:[NSString class]]) pversion = @"?";

    // Core plugins
    BOOL core = [info[@"AXCore"] boolValue] &&
                [identifier hasPrefix:@"com.skyglow.assistantx."];
    if (!core && !AXPluginEnabled(identifier, prefs)) {
        AX_LOG(@"%@ (%@) disabled; skipping", display, identifier);
        return NO;
    }

    if ([AXCrashGuard isCrashed:identifier]) {
        AX_LOG(@"%@: skipping (crashed last)", identifier);
        return NO;
    }

    uint32_t pluginABI = [abiValue unsignedIntValue];
    if ((pluginABI >> 16) != AX_PLUGIN_ABI_MAJOR) {
        AX_LOG(@"%@: ABI major mismatch (plugin=0x%08x host=0x%08x); skipping",
               identifier, pluginABI, AX_PLUGIN_ABI_VERSION);
        return NO;
    }

    NSString *minHost = info[@"AXMinHostVersion"];
    if ([minHost isKindOfClass:[NSString class]] && minHost.length &&
        AXVersionCompare(AX_HOST_VERSION, minHost) < 0) {
        AX_LOG(@"%@: needs host >= %@ (have %@); skipping",
               identifier, minHost, AX_HOST_VERSION);
        return NO;
    }

    NSString *dylibPath = [bundlePath stringByAppendingPathComponent:executable];
    if (![[NSFileManager defaultManager] fileExistsAtPath:dylibPath]) {
        AX_LOG(@"%@: executable %@ not found; skipping", identifier, executable);
        return NO;
    }

    [AXCrashGuard armLoad:identifier];

    dlerror();
    void *handle = dlopen([dylibPath fileSystemRepresentation],
                          RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        [AXCrashGuard disarm];
        AX_LOG(@"%@: dlopen failed: %s", identifier, dlerror());
        return NO;
    }

    dlerror();
    AXPluginMainFn entry = (AXPluginMainFn)dlsym(handle, "AXPluginMain");
    if (!entry) {
        [AXCrashGuard disarm];
        AX_LOG(@"%@: no AXPluginMain symbol (%s); skipping", identifier, dlerror());
        return NO;
    }

    AXIntentRegistry *registry = [AXIntentRegistry sharedRegistry];
    [registry setLoadingPluginID:identifier];
    const AXPluginInterface *iface = NULL;
    @try {
        iface = entry(AXHostAPIShared(), AX_PLUGIN_ABI_VERSION);
    } @catch (NSException *e) {
        [registry setLoadingPluginID:nil];
        [AXCrashGuard disarm];
        AX_LOG(@"%@: AXPluginMain threw: %@; skipping", identifier, e.reason);
        return NO;
    }
    [registry setLoadingPluginID:nil];
    [AXCrashGuard disarm];

    if (!iface) {
        AX_LOG(@"%@: AXPluginMain declined (returned NULL); skipping", identifier);
        return NO;
    }

    if ((iface->abiVersion >> 16) != AX_PLUGIN_ABI_MAJOR) {
        AX_LOG(@"%@: runtime ABI major mismatch (0x%08x); ignoring registration",
               identifier, iface->abiVersion);
        return NO;
    }

    AX_LOG(@"loaded %s v%s (%s, abi=0x%08x)",
           iface->displayName ? iface->displayName : [display UTF8String],
           iface->version ? iface->version : [pversion UTF8String],
           iface->identifier ? iface->identifier : [identifier UTF8String],
           iface->abiVersion);

    NSString *corpus = [bundlePath stringByAppendingPathComponent:@"vocab.corpus"];
    NSString *vdict  = [bundlePath stringByAppendingPathComponent:@"vocab.dict"];
    if ([[NSFileManager defaultManager] fileExistsAtPath:corpus]) {
        [vocabOut addObject:@{ @"corpus": corpus, @"dict": vdict }];
    }
    return YES;
}

void AXPluginLoaderLoadAll(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;

    @autoreleasepool {
        [AXCrashGuard detectPriorCrash];

        NSDictionary *prefs =
            [NSDictionary dictionaryWithContentsOfFile:AX_PREFS_PATH] ?: @{};

        NSFileManager *fm = [NSFileManager defaultManager];
        NSError *err = nil;
        NSArray *entries = [fm contentsOfDirectoryAtPath:AX_PLUGINS_DIR error:&err];
        if (!entries) {
            AX_LOG(@"no plugins directory at %@ (%@)",
                   AX_PLUGINS_DIR, err.localizedDescription ?: @"empty");
            return;
        }

        NSMutableArray *vocab = [NSMutableArray array];
        NSUInteger loaded = 0, seen = 0;
        for (NSString *name in entries) {
            if ([name hasPrefix:@"."]) continue;
            if (![name.pathExtension isEqualToString:@"asxplugin"]) continue;
            seen++;
            NSString *path = [AX_PLUGINS_DIR stringByAppendingPathComponent:name];
            BOOL ok = NO;
            @try {
                ok = AXLoadPluginAtPath(path, prefs, vocab);
            } @catch (NSException *e) {
                AX_LOG(@"unhandled exception loading %@: %@", name, e.reason);
            }
            if (ok) loaded++;
        }
        AX_LOG(@"plugin load complete: %lu/%lu loaded",
               (unsigned long)loaded, (unsigned long)seen);

        [AXModelComposer composeWithPluginVocab:vocab];
    }
}
