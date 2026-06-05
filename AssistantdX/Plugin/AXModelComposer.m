#import "AXModelComposer.h"
#import <math.h>

#define AX_LOG(...) NSLog(@"[AX/Composer] " __VA_ARGS__)

#define AX_MODEL_BASE @"/Library/Application Support/AssistantX"
#define AX_CACHE_DIR  @"/var/mobile/Library/Caches/AssistantX"

static NSString *gComposedDict = nil;
static NSString *gComposedLM   = nil;

@implementation AXModelComposer

+ (NSString *)basePath:(NSString *)name {
    return [AX_MODEL_BASE stringByAppendingPathComponent:name];
}

+ (NSString *)activeDictionaryPath {
    return gComposedDict ?: [self basePath:@"assistant.dict"];
}

+ (NSString *)activeLanguageModelPath {
    return gComposedLM ?: [self basePath:@"assistant.lm"];
}

static NSString *AXNormalizeLine(NSString *line) {
    NSMutableString *s = [[line lowercaseString] mutableCopy];
    NSCharacterSet *drop = [NSCharacterSet characterSetWithCharactersInString:@"'.,?!-"];
    NSArray *parts = [s componentsSeparatedByCharactersInSet:drop];
    [s release];
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *p in [[parts componentsJoinedByString:@" "]
                            componentsSeparatedByCharactersInSet:
                                [NSCharacterSet whitespaceCharacterSet]]) {
        if (p.length) [words addObject:p];
    }
    return [words componentsJoinedByString:@" "];
}

static NSString *AXFormatProb(double v) {
    if (v == 0.0) return @"0";
    char buf[32];
    snprintf(buf, sizeof(buf), "%.7f", v);
    NSMutableString *s = [NSMutableString stringWithUTF8String:buf];
    while ([s hasSuffix:@"0"]) [s deleteCharactersInRange:NSMakeRange(s.length - 1, 1)];
    if ([s hasSuffix:@"."]) [s deleteCharactersInRange:NSMakeRange(s.length - 1, 1)];
    return s;
}

static double AXLog10Prob(NSInteger num, NSInteger den) {
    if (num <= 0 || den <= 0) return -99.0;
    return log10((double)num / (double)den);
}

static void AXBump(NSMutableDictionary *counts, NSString *key) {
    counts[key] = @([counts[key] integerValue] + 1);
}

// Mirrors Model Generator/build_lm.py: a maximum-likelihood trigram ARPA with
// zero backoff weights, so an on-device rebuild matches the offline build.
+ (BOOL)buildLanguageModelFromCorpora:(NSArray *)corpusPaths to:(NSString *)outPath {
    NSMutableDictionary *uni = [NSMutableDictionary dictionaryWithObject:@1 forKey:@"<unk>"];
    NSMutableDictionary *bi  = [NSMutableDictionary dictionary];
    NSMutableDictionary *tri = [NSMutableDictionary dictionary];

    for (NSString *path in corpusPaths) {
        NSString *text = [NSString stringWithContentsOfFile:path
                                                   encoding:NSUTF8StringEncoding error:NULL];
        if (!text) continue;
        for (NSString *raw in [text componentsSeparatedByString:@"\n"]) {
            NSString *norm = AXNormalizeLine(raw);
            if (norm.length == 0 || [norm hasPrefix:@"#"]) continue;
            NSMutableArray *toks = [NSMutableArray arrayWithObject:@"<s>"];
            [toks addObjectsFromArray:[norm componentsSeparatedByString:@" "]];
            [toks addObject:@"</s>"];
            for (NSUInteger i = 0; i < toks.count; i++) {
                AXBump(uni, toks[i]);
                if (i + 1 < toks.count)
                    AXBump(bi, [NSString stringWithFormat:@"%@ %@", toks[i], toks[i+1]]);
                if (i + 2 < toks.count)
                    AXBump(tri, [NSString stringWithFormat:@"%@ %@ %@",
                                 toks[i], toks[i+1], toks[i+2]]);
            }
        }
    }

    NSInteger total = 0;
    for (NSNumber *n in uni.allValues) total += n.integerValue;

    NSMutableString *out = [NSMutableString string];
    [out appendString:@"\\data\\\n"];
    [out appendFormat:@"ngram 1=%lu\n", (unsigned long)uni.count];
    [out appendFormat:@"ngram 2=%lu\n", (unsigned long)bi.count];
    [out appendFormat:@"ngram 3=%lu\n\n", (unsigned long)tri.count];

    [out appendString:@"\\1-grams:\n"];
    for (NSString *w in [uni.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        double p = [w isEqualToString:@"<s>"] ? 0.0 : AXLog10Prob([uni[w] integerValue], total);
        [out appendFormat:@"%@\t%@\t0\n", AXFormatProb(p), w];
    }

    [out appendString:@"\n\\2-grams:\n"];
    for (NSString *g in [bi.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSString *w1 = [g componentsSeparatedByString:@" "][0];
        [out appendFormat:@"%@\t%@\t0\n",
            AXFormatProb(AXLog10Prob([bi[g] integerValue], [uni[w1] integerValue])), g];
    }

    [out appendString:@"\n\\3-grams:\n"];
    for (NSString *g in [tri.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSArray *w = [g componentsSeparatedByString:@" "];
        NSString *ctx = [NSString stringWithFormat:@"%@ %@", w[0], w[1]];
        [out appendFormat:@"%@\t%@\n",
            AXFormatProb(AXLog10Prob([tri[g] integerValue], [bi[ctx] integerValue])), g];
    }
    [out appendString:@"\n\\end\\\n"];

    return [out writeToFile:outPath atomically:YES
                   encoding:NSUTF8StringEncoding error:NULL];
}

+ (BOOL)mergeDictionaries:(NSArray *)dictPaths to:(NSString *)outPath {
    NSMutableArray *lines = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSString *path in dictPaths) {
        NSString *text = [NSString stringWithContentsOfFile:path
                                                   encoding:NSUTF8StringEncoding error:NULL];
        for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
            NSString *t = [line stringByTrimmingCharactersInSet:
                              [NSCharacterSet whitespaceCharacterSet]];
            if (t.length && ![seen containsObject:t]) {
                [seen addObject:t];
                [lines addObject:t];
            }
        }
    }
    NSString *out = [[lines componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"];
    return [out writeToFile:outPath atomically:YES
                   encoding:NSUTF8StringEncoding error:NULL];
}

static NSString *AXHashFiles(NSArray *paths) {
    unsigned long long h = 14695981039346656037ULL;
    for (NSString *path in paths) {
        NSData *d = [NSData dataWithContentsOfFile:path];
        const unsigned char *b = d.bytes;
        for (NSUInteger i = 0; i < d.length; i++) {
            h ^= b[i];
            h *= 1099511628211ULL;
        }
        h ^= path.hash;
        h *= 1099511628211ULL;
    }
    return [NSString stringWithFormat:@"%llx", h];
}

+ (void)composeWithPluginVocab:(NSArray *)vocab {
    gComposedDict = nil;
    gComposedLM   = nil;
    if (vocab.count == 0) return;

    NSMutableArray *corpora = [NSMutableArray array];
    NSMutableArray *dicts   = [NSMutableArray array];
    for (NSDictionary *v in vocab) {
        if (v[@"corpus"]) [corpora addObject:v[@"corpus"]];
        if (v[@"dict"])   [dicts addObject:v[@"dict"]];
    }
    if (corpora.count == 0) return;

    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:AX_CACHE_DIR withIntermediateDirectories:YES
                   attributes:nil error:NULL];
    NSString *outDict = [AX_CACHE_DIR stringByAppendingPathComponent:@"composed.dict"];
    NSString *outLM   = [AX_CACHE_DIR stringByAppendingPathComponent:@"composed.lm"];
    NSString *hashFile = [AX_CACHE_DIR stringByAppendingPathComponent:@"model.hash"];

    NSMutableArray *inputs = [NSMutableArray arrayWithArray:corpora];
    [inputs addObjectsFromArray:dicts];
    NSString *hash = AXHashFiles(inputs);

    NSString *cached = [NSString stringWithContentsOfFile:hashFile
                                                 encoding:NSUTF8StringEncoding error:NULL];
    if ([cached isEqualToString:hash] &&
        [fm fileExistsAtPath:outDict] && [fm fileExistsAtPath:outLM]) {
        gComposedDict = [outDict copy];
        gComposedLM   = [outLM copy];
        AX_LOG(@"using cached composed model (%lu plugins)", (unsigned long)vocab.count);
        return;
    }

    if ([self mergeDictionaries:dicts to:outDict] &&
        [self buildLanguageModelFromCorpora:corpora to:outLM]) {
        [hash writeToFile:hashFile atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        gComposedDict = [outDict copy];
        gComposedLM   = [outLM copy];
        AX_LOG(@"composed model from %lu plugins", (unsigned long)vocab.count);
    } else {
        AX_LOG(@"composition failed");
    }
}

@end
