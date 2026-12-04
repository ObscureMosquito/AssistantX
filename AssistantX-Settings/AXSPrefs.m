#import "AXSPrefs.h"

#import <UIKit/UIKit.h>
#import <spawn.h>
#import <sys/wait.h>

NSDictionary* AXSPrefs(void)
{
    return AXSettings() ?: @{};
}

BOOL AXSPrefBool(NSString* key, BOOL fallback)
{
    id value = [AXSPrefs() objectForKey:key];
    return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : fallback;
}

NSString* AXSLocalMode(void)
{
    switch (AXSettingsLocalMode()) {
    case AXLocalModeWhenServerFails:
        return AX_LOCAL_MODE_FAILS;
    case AXLocalModeWhenOffline:
        return AX_LOCAL_MODE_OFFLINE;
    case AXLocalModeNever:
        return AX_LOCAL_MODE_NEVER;
    default:
        return AX_LOCAL_MODE_ALWAYS;
    }
}

void AXSRestartSiri(void)
{
    pid_t pid;
    const char* argv[] = {"killall", "-9", "assistantd", NULL};
    if (posix_spawn(&pid, "/usr/bin/killall", NULL, NULL, (char* const*)argv, NULL) == 0) {
        waitpid(pid, NULL, 0);
    }
}

void AXSPrefsWrite(NSDictionary* prefs)
{
    [prefs writeToFile:AX_SETTINGS_PATH atomically:YES];
    AXSRestartSiri();
}

void AXSPrefSet(NSString* key, id value)
{
    NSMutableDictionary* prefs = [AXSPrefs() mutableCopy];
    if (value) {
        [prefs setObject:value forKey:key];
    } else {
        [prefs removeObjectForKey:key];
    }

    AXSPrefsWrite(prefs);
}

NSArray* AXSInstalledPlugins(void)
{
    NSMutableArray* plugins = [NSMutableArray array];
    NSArray* entries = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:AXS_PLUGINS_DIR error:NULL];
    for (NSString* name in [entries sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)]) {
        if ([name hasPrefix:@"."] || ![[name pathExtension] isEqualToString:@"asxplugin"]) {
            continue;
        }

        NSString* path = [AXS_PLUGINS_DIR stringByAppendingPathComponent:name];
        NSDictionary* info =
            [NSDictionary dictionaryWithContentsOfFile:[path stringByAppendingPathComponent:@"Info.plist"]];
        NSString* pid = [info objectForKey:@"AXBundleIdentifier"];
        if (!pid || ([[info objectForKey:@"AXCore"] boolValue] && [pid hasPrefix:@"com.skyglow.assistantx."])) {
            continue;
        }

        NSMutableDictionary* plugin = [info mutableCopy];
        [plugin setObject:path forKey:@"AXPath"];
        if (![plugin objectForKey:@"AXDisplayName"]) {
            [plugin setObject:[name stringByDeletingPathExtension] forKey:@"AXDisplayName"];
        }

        [plugins addObject:plugin];
    }
    return plugins;
}

NSString* AXSPluginRequirement(NSDictionary* pluginInfo)
{
    NSString* language = AXSiriLanguageSetting();
    if (!AXLanguageMatch(AXBundleLanguages([pluginInfo objectForKey:@"AXPath"]), language)) {
        return [NSString stringWithFormat:@"Not available in %@", AXLanguageName(language)];
    }

    NSString* minimum = [pluginInfo objectForKey:@"AXMinimumOSVersion"];
    if (![minimum isKindOfClass:[NSString class]] || minimum.length == 0) {
        return nil;
    }

    NSString* current = [[UIDevice currentDevice] systemVersion];
    if ([current compare:minimum options:NSNumericSearch] != NSOrderedAscending) {
        return nil;
    }

    return [NSString stringWithFormat:@"Requires iOS %@", minimum];
}

NSString* AXSLanguageFullName(NSString* language)
{
    if ([[[language lowercaseString] substringToIndex:MIN((NSUInteger)2, language.length)] isEqualToString:@"zh"]) {
        return AXLanguageName(language);
    }

    NSLocale* english = [[NSLocale alloc] initWithLocaleIdentifier:@"en"];
    NSString* name = [english displayNameForKey:NSLocaleIdentifier
                                          value:[NSLocale canonicalLocaleIdentifierFromString:language]];
    return name ?: AXLanguageName(language);
}

NSString* AXSLanguageState(BOOL* ready)
{
    if (ready) {
        *ready = NO;
    }

    NSString* language = AXSiriLanguageSetting();
    NSMutableArray* phrases = [NSMutableArray array];
    for (NSString* name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:AX_PERSONALITY_DIRECTORY
                                                                               error:NULL]) {
        if ([[name pathExtension] isEqualToString:@"axp"]) {
            [phrases addObject:[name stringByDeletingPathExtension]];
        }
    }
    if (!AXLanguageMatch(phrases, language)) {
        return @"Not Supported Yet";
    }

    switch (AXModelStateOfPath(AXModelPathForLanguage(language))) {
    case AXModelStateReady:
        if (ready) {
            *ready = YES;
        }

        return @"Ready";
    case AXModelStateMissing:
        return @"No Speech Model";
    default:
        return @"Add the Model Again";
    }
}

NSString* AXSNormalizedServerAddress(NSString* input)
{
    NSString* text = [input stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (text.length == 0) {
        return @"";
    }

    if ([text rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].location != NSNotFound) {
        return nil;
    }

    NSString* candidate =
        [text rangeOfString:@"://"].location == NSNotFound ? [@"https://" stringByAppendingString:text] : text;
    NSURL* url = [NSURL URLWithString:candidate];
    NSString* scheme = [url.scheme lowercaseString];
    if (![scheme isEqualToString:@"https"] && ![scheme isEqualToString:@"http"]) {
        return nil;
    }

    NSString* host = url.host;
    if (host.length == 0) {
        return nil;
    }

    NSCharacterSet* hostChars = [NSCharacterSet
        characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-"];
    if ([host rangeOfCharacterFromSet:[hostChars invertedSet]].location != NSNotFound) {
        return nil;
    }

    if ([host rangeOfString:@"."].location == NSNotFound && ![host isEqualToString:@"localhost"]) {
        return nil;
    }

    if ([host hasPrefix:@"."] || [host hasSuffix:@"."] || [host rangeOfString:@".."].location != NSNotFound) {
        return nil;
    }

    return text;
}
