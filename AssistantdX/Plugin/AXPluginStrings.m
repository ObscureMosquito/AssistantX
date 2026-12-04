#import "AXPluginStrings.h"
#import "AXLog.h"
#import "../Core/AXLanguage.h"
#import "../Server/AXServer.h"
#import <pthread.h>

#define AX_LOG(...) AXLogWrite(@"[AX/Strings] " __VA_ARGS__)

static NSMutableDictionary* sTables;
static pthread_mutex_t sLock = PTHREAD_MUTEX_INITIALIZER;

static NSDictionary* AXPluginStringsTable(NSString* bundlePath, NSString* language)
{
    NSArray* cached = sTables[bundlePath];
    if ([cached[0] isEqualToString:language]) {
        return cached[1] == [NSNull null] ? nil : cached[1];
    }

    NSString* code = AXLanguageMatch(AXBundleLanguages(bundlePath), language);
    NSDictionary* table = nil;
    if (code) {
        NSString* path = [[bundlePath stringByAppendingPathComponent:[code stringByAppendingPathExtension:@"lproj"]]
            stringByAppendingPathComponent:@"Localizable.strings"];
        table = [NSDictionary dictionaryWithContentsOfFile:path];
        if (![table isKindOfClass:[NSDictionary class]]) {
            AX_LOG(@"%@: %@ can't be read", bundlePath.lastPathComponent,
                   [path substringFromIndex:bundlePath.length + 1]);
            table = nil;
        }
    }

    if (!sTables) {
        sTables = [[NSMutableDictionary alloc] init];
    }

    sTables[bundlePath] = @[ language, table ?: (id)[NSNull null] ];
    return table;
}

NSString* AXPluginStringsPluralLookup(NSString* bundlePath, NSString* key, long long count)
{
    if (key.length == 0) {
        return nil;
    }

    NSString* string = nil;
    if (AXLanguagePluralForm(AXServerLanguage(), count) == AXPluralFormOne) {
        string = AXPluginStringsLookup(bundlePath, [key stringByAppendingString:@".one"]);
    }

    return string ?: AXPluginStringsLookup(bundlePath, [key stringByAppendingString:@".other"]);
}

NSString* AXPluginStringsList(NSArray* items)
{
    return AXLanguageList(AXServerLanguage(), items);
}

NSString* AXPluginStringsLanguageChoice(NSArray* codes)
{
    return AXLanguageMatch(codes, AXServerLanguage());
}

NSString* AXPluginStringsLookup(NSString* bundlePath, NSString* key)
{
    if (bundlePath.length == 0 || key.length == 0) {
        return nil;
    }

    NSString* language = AXServerLanguage();
    pthread_mutex_lock(&sLock);
    id value = [AXPluginStringsTable(bundlePath, language) objectForKey:key];
    NSString* string = [value isKindOfClass:[NSString class]] ? [[value retain] autorelease] : nil;
    pthread_mutex_unlock(&sLock);
    return string;
}
