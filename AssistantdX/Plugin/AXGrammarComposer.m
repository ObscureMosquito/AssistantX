#import "AXGrammarComposer.h"

#define AX_LOG(...) NSLog(@"[AX/GrammarComposer] " __VA_ARGS__)

#define AX_CACHE_DIR @"/var/mobile/Library/Caches/AssistantX"
#define AX_GRAMMAR_PATH [AX_CACHE_DIR stringByAppendingPathComponent:@"grammar.json"]

static BOOL sComposed = NO;

static void AXAppendJSONString(NSMutableString *out, NSString *s)
{
    [out appendString:@"\""];
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if (c == '"' || c == '\\') {
            [out appendFormat:@"\\%C", c];
        } else if (c < 0x20) {
            [out appendString:@" "];
        } else {
            [out appendFormat:@"%C", c];
        }
    }
    [out appendString:@"\""];
}

@implementation AXGrammarComposer

+ (void)composeWithPluginVocab:(NSArray *)vocab {
    if (vocab.count == 0) {
        AX_LOG(@"no plugin vocab; grammar not composed");
        return;
    }

    NSMutableOrderedSet *phrases = [NSMutableOrderedSet orderedSet];
    for (NSDictionary *entry in vocab) {
        NSString *corpusPath = entry[@"corpus"];
        NSString *corpus = [NSString stringWithContentsOfFile:corpusPath
                                                     encoding:NSUTF8StringEncoding
                                                        error:NULL];
        if (corpus.length == 0) {
            AX_LOG(@"empty/unreadable corpus %@", corpusPath);
            continue;
        }
        for (NSString *rawLine in [corpus componentsSeparatedByString:@"\n"]) {
            NSString *line = [[rawLine lowercaseString]
                stringByTrimmingCharactersInSet:
                    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (line.length == 0 || [line hasPrefix:@"#"]) continue;
            [phrases addObject:line];
        }
    }
    if (phrases.count == 0) {
        AX_LOG(@"no phrases in any corpus; grammar not composed");
        return;
    }

    NSMutableString *json = [NSMutableString stringWithString:@"["];
    BOOL first = YES;
    for (NSString *phrase in phrases) {
        if (!first) [json appendString:@", "];
        AXAppendJSONString(json, phrase);
        first = NO;
    }
    // Out-of-grammar escape: without it, unsupported speech gets forced
    // into the nearest phrase instead of being rejected.
    [json appendString:@", \"[unk]\"]"];

    [[NSFileManager defaultManager] createDirectoryAtPath:AX_CACHE_DIR
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    NSString *existing = [NSString stringWithContentsOfFile:AX_GRAMMAR_PATH
                                                   encoding:NSUTF8StringEncoding
                                                      error:NULL];
    if ([existing isEqualToString:json]) {
        AX_LOG(@"grammar unchanged (%lu phrases from %lu plugins)",
               (unsigned long)phrases.count, (unsigned long)vocab.count);
        sComposed = YES;
        return;
    }
    NSError *err = nil;
    if (![json writeToFile:AX_GRAMMAR_PATH
                atomically:YES
                  encoding:NSUTF8StringEncoding
                     error:&err]) {
        AX_LOG(@"failed to write %@: %@", AX_GRAMMAR_PATH, err);
        return;
    }
    sComposed = YES;
    AX_LOG(@"composed grammar: %lu phrases from %lu plugins (%lu bytes)",
           (unsigned long)phrases.count, (unsigned long)vocab.count,
           (unsigned long)json.length);
}

+ (NSString *)activeGrammarPath {
    if (sComposed) return AX_GRAMMAR_PATH;
    // A previous launch may have composed it (plugin set unchanged).
    if ([[NSFileManager defaultManager] fileExistsAtPath:AX_GRAMMAR_PATH])
        return AX_GRAMMAR_PATH;
    return nil;
}

@end
