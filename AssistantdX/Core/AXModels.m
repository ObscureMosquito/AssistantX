#import "AXModels.h"
#import "AXLanguage.h"
#include "../ASR/axm.h"
#include <stdio.h>
#include <sys/stat.h>

#if __has_feature(objc_arc)
#define AX_AUTORELEASE(x) (x)
#else
#define AX_AUTORELEASE(x) [(x) autorelease]
#endif

#define AX_MODELS_RECORDS [AX_MODELS_DIRECTORY stringByAppendingPathComponent:@"models.plist"]
#define AX_MODELS_PACKAGE_RECORDS [AX_MODELS_DIRECTORY stringByAppendingPathComponent:@"models-package.plist"]

NSArray* AXModelLanguages(void)
{
    NSMutableArray* languages = [NSMutableArray array];
    for (NSString* name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:AX_MODELS_DIRECTORY error:NULL]) {
        if ([[name pathExtension] isEqualToString:@"axm"] && [name length] > 4) {
            [languages addObject:[name stringByDeletingPathExtension]];
        }
    }
    return languages;
}

NSString* AXModelPathForLanguage(NSString* language)
{
    NSString* code = AXLanguageMatch(AXModelLanguages(), language);
    return code ? [AX_MODELS_DIRECTORY stringByAppendingPathComponent:[code stringByAppendingPathExtension:@"axm"]]
                : nil;
}

static NSDictionary* AXModelStamp(NSString* path)
{
    struct stat st;
    if (stat(path.fileSystemRepresentation, &st) != 0) {
        return nil;
    }

    return @{@"size" : @((long long)st.st_size), @"modified" : @((long long)st.st_mtime)};
}

AXModelState AXModelStateOfPath(NSString* path)
{
    NSDictionary* now = path ? AXModelStamp(path) : nil;
    if (!now) {
        return AXModelStateMissing;
    }

    for (NSString* file in @[ AX_MODELS_RECORDS, AX_MODELS_PACKAGE_RECORDS ]) {
        NSDictionary* records = [NSDictionary dictionaryWithContentsOfFile:file];
        id record = [records objectForKey:[path lastPathComponent]];
        NSArray* stamps = [record isKindOfClass:[NSArray class]]        ? record
                          : [record isKindOfClass:[NSDictionary class]] ? @[ record ]
                                                                        : @[];
        for (id stamp in stamps) {
            if ([stamp isKindOfClass:[NSDictionary class]] &&
                [[stamp objectForKey:@"size"] isEqual:[now objectForKey:@"size"]] &&
                [[stamp objectForKey:@"modified"] isEqual:[now objectForKey:@"modified"]]) {
                return AXModelStateReady;
            }
        }
    }
    return AXModelStateUnchecked;
}

NSString* AXModelLanguageOfPath(NSString* path)
{
    axm_file f;
    const char* err = NULL;
    if (!path || axm_open(&f, path.fileSystemRepresentation, &err) != 0) {
        return nil;
    }

    char language[32];
    NSString* result = f.version == 2 && axm_config_str(&f, "language", language, sizeof language)
                           ? [NSString stringWithUTF8String:language]
                           : nil;
    axm_close(&f);
    return result;
}

NSString* AXModelCheck(NSString* path)
{
    axm_file f;
    const char* err = NULL;
    if (axm_open(&f, path.fileSystemRepresentation, &err) != 0) {
        return [NSString stringWithUTF8String:err ? err : "can't read it"];
    }

    NSString* problem = nil;
    char language[32], why[160];
    NSString* named = [[path lastPathComponent] stringByDeletingPathExtension];
    if (f.version != 2) {
        problem = @"it was made for an older AssistantX (stamp it with axm.py)";
    } else if (!axm_config_str(&f, "language", language, sizeof language)) {
        problem = @"it doesn't say which language it is for";
    } else if (!AXLanguageMatch(@[ [NSString stringWithUTF8String:language] ], named) ||
               !AXLanguageMatch(@[ named ], [NSString stringWithUTF8String:language])) {
        problem =
            [NSString stringWithFormat:@"it is a %s model in a file named %@", language, [path lastPathComponent]];
    } else if (axm_check(&f, why, sizeof why) != 0) {
        problem = [NSString stringWithUTF8String:why];
    } else if (!axm_checksum_ok(&f)) {
        problem = @"it is damaged or incomplete (its checksum doesn't match)";
    }

    axm_close(&f);
    return problem;
}

static BOOL AXModelSetRecord(NSString* name, id stamp)
{
    NSMutableDictionary* records =
        AX_AUTORELEASE([[NSDictionary dictionaryWithContentsOfFile:AX_MODELS_RECORDS] mutableCopy]);
    if (!records) {
        records = [NSMutableDictionary dictionary];
    }

    if (stamp) {
        [records setObject:stamp forKey:name];
    } else {
        [records removeObjectForKey:name];
    }

    return [records writeToFile:AX_MODELS_RECORDS atomically:YES];
}

BOOL AXModelRecord(NSString* path)
{
    NSDictionary* stamp = AXModelStamp(path);
    return stamp && AXModelSetRecord([path lastPathComponent], stamp);
}

void AXModelCleanUp(void)
{
    [[NSFileManager defaultManager] removeItemAtPath:[AX_MODELS_DIRECTORY stringByAppendingPathComponent:@".incoming"]
                                               error:NULL];
}

BOOL AXModelRemove(NSString* path)
{
    if (!path) {
        return NO;
    }

    AXModelSetRecord([path lastPathComponent], nil);
    return [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
}

NSString* AXModelInstall(NSString* source, NSString** language)
{
    NSFileManager* fm = [NSFileManager defaultManager];
    NSString* code = AXModelLanguageOfPath(source);
    if (!code) {
        return @"This file isn't a speech model for this version of AssistantX.";
    }

    if (!AXLanguageIsKnown(code) || [code rangeOfString:@"/"].location != NSNotFound) {
        return @"This model names a language AssistantX doesn't know.";
    }

    NSString* name = [code stringByAppendingPathExtension:AX_MODELS_EXTENSION];
    NSString* target = [AX_MODELS_DIRECTORY stringByAppendingPathComponent:name];
    if ([[source stringByStandardizingPath] isEqualToString:[target stringByStandardizingPath]]) {
        return @"This model is already installed.";
    }

    NSString* incoming = [AX_MODELS_DIRECTORY stringByAppendingPathComponent:@".incoming"];
    NSString* staged = [incoming stringByAppendingPathComponent:name];
    [fm removeItemAtPath:incoming error:NULL];
    NSError* error = nil;
    if (![fm createDirectoryAtPath:incoming withIntermediateDirectories:YES attributes:nil error:&error] ||
        ![fm copyItemAtPath:source toPath:staged error:&error]) {
        [fm removeItemAtPath:incoming error:NULL];
        return [NSString
            stringWithFormat:@"The model couldn't be copied (%@).", error.localizedDescription ?: @"unknown error"];
    }
    NSString* problem = AXModelCheck(staged);
    if (problem) {
        [fm removeItemAtPath:incoming error:NULL];
        return [NSString stringWithFormat:@"This model can't be used: %@.", problem];
    }

    // Both models are recorded before the rename so one always loads
    NSDictionary *newStamp = AXModelStamp(staged), *oldStamp = AXModelStamp(target);
    if (!newStamp || !AXModelSetRecord(name, oldStamp ? @[ oldStamp, newStamp ] : newStamp)) {
        [fm removeItemAtPath:incoming error:NULL];
        return @"The model couldn't be recorded.";
    }

    if (rename(staged.fileSystemRepresentation, target.fileSystemRepresentation) != 0) {
        if (oldStamp) {
            AXModelSetRecord(name, oldStamp);
        }

        [fm removeItemAtPath:incoming error:NULL];
        return @"The model couldn't be put in place.";
    }

    AXModelSetRecord(name, newStamp);
    [fm removeItemAtPath:incoming error:NULL];
    if (language) {
        *language = code;
    }

    return nil;
}
