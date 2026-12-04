#import "AXSettings.h"

NSDictionary* AXSettings(void)
{
    NSDictionary* settings = [NSDictionary dictionaryWithContentsOfFile:AX_SETTINGS_PATH];
    return [settings isKindOfClass:[NSDictionary class]] ? settings : nil;
}

AXLocalMode AXSettingsLocalMode(void)
{
    NSString* mode = [AXSettings() objectForKey:AX_SETTING_LOCAL_MODE];
    if (![mode isKindOfClass:[NSString class]]) {
        mode = nil;
    }

    if ([mode isEqualToString:AX_LOCAL_MODE_FAILS]) {
        return AXLocalModeWhenServerFails;
    }

    if ([mode isEqualToString:AX_LOCAL_MODE_OFFLINE]) {
        return AXLocalModeWhenOffline;
    }

    if ([mode isEqualToString:AX_LOCAL_MODE_NEVER]) {
        return AXLocalModeNever;
    }

    return AXLocalModeAlways;
}

NSString* AXSettingsServerURL(void)
{
    NSString* address = [AXSettings() objectForKey:AX_SETTING_SERVER_ADDRESS];
    if (![address isKindOfClass:[NSString class]]) {
        return nil;
    }

    address = [address stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (address.length == 0) {
        return nil;
    }

    NSString* url =
        [address rangeOfString:@"://"].location == NSNotFound ? [@"https://" stringByAppendingString:address] : address;
    while ([url hasSuffix:@"/"]) {
        url = [url substringToIndex:url.length - 1];
    }
    if ([url hasSuffix:@"/ace"]) {
        url = [url substringToIndex:url.length - 4];
    }

    NSURL* parsed = [NSURL URLWithString:url];
    return parsed.host.length ? url : nil;
}

BOOL AXSettingsSaveRecordings(void)
{
    id value = [AXSettings() objectForKey:AX_SETTING_SAVE_RECORDINGS];
    return [value respondsToSelector:@selector(boolValue)] && [value boolValue];
}

NSString* AXSiriLanguageSetting(void)
{
    return AXSiriLanguageSettingIfSet() ?: @"en-US";
}

NSString* AXSiriLanguageSettingIfSet(void)
{
    CFStringRef domains[] = {CFSTR("com.apple.assistant.backedup"), CFSTR("com.apple.assistant")};
    for (size_t i = 0; i < sizeof(domains) / sizeof(domains[0]); i++) {
        CFPreferencesAppSynchronize(domains[i]);
        CFPropertyListRef value = CFPreferencesCopyAppValue(CFSTR("Session Language"), domains[i]);
        if (!value) {
            continue;
        }

        NSString* language = nil;
        if (CFGetTypeID(value) == CFStringGetTypeID() && CFStringGetLength((CFStringRef)value) > 0) {
            language = [NSString stringWithString:(__bridge NSString*)value];
        }

        CFRelease(value);
        if (language) {
            return language;
        }
    }
    return nil;
}

BOOL AXSettingsServerRecognition(void)
{
    id value = [AXSettings() objectForKey:AX_SETTING_SERVER_RECOGNITION];
    return [value respondsToSelector:@selector(boolValue)] && [value boolValue];
}
