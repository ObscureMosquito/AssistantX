#import <Foundation/Foundation.h>
#import "AXPhrases.h"
#import "AXLanguage.h"

void AXLogWrite(NSString* format, ...)
{
    if (!getenv("AX_CHECK_LOG")) {
        return;
    }

    va_list args;
    va_start(args, format);
    NSString* line = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    fprintf(stderr, "%s\n", line.UTF8String);
    [line release];
}

static NSArray* AXCheckLines(NSString* path)
{
    NSString* text =
        path ? [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL]
             : [[[NSString alloc] initWithData:[[NSFileHandle fileHandleWithStandardInput] readDataToEndOfFile]
                                      encoding:NSUTF8StringEncoding] autorelease];
    return [text componentsSeparatedByString:@"\n"];
}

static int AXCheckNormalize(void)
{
    NSUInteger checked = 0, failed = 0;
    for (NSString* line in AXCheckLines(nil)) {
        NSArray* parts = [line componentsSeparatedByString:@"\t"];
        if (parts.count != 2) {
            continue;
        }

        NSString* mine = AXPhrasesNormalize(parts[0]);
        checked++;
        if (![mine isEqualToString:parts[1]]) {
            failed++;
            printf("normalize \"%s\": compiler \"%s\", daemon \"%s\"\n", [parts[0] UTF8String], [parts[1] UTF8String],
                   mine.UTF8String);
        }
    }
    printf("normalize: %lu checked, %lu differ\n", (unsigned long)checked, (unsigned long)failed);
    return failed ? 1 : 0;
}

static int AXCheckMatch(NSString* axp, NSString* tests)
{
    AXPhraseFile* file = [AXPhraseFile fileAtPath:axp];
    if (!file) {
        printf("%s: not a valid phrase file\n", axp.UTF8String);
        return 1;
    }

    NSUInteger checked = 0, failed = 0, number = 0;
    for (NSString* raw in AXCheckLines(tests)) {
        number++;
        NSString* line = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (line.length == 0 || [line hasPrefix:@";"]) {
            continue;
        }

        NSRange arrow = [line rangeOfString:@"=>"];
        if (arrow.location == NSNotFound) {
            printf("%s:%lu: no \"=>\"\n", tests.UTF8String, (unsigned long)number);
            failed++;
            continue;
        }

        NSCharacterSet* space = [NSCharacterSet whitespaceCharacterSet];
        NSString* said = [[line substringToIndex:arrow.location] stringByTrimmingCharactersInSet:space];
        NSString* want = [[line substringFromIndex:NSMaxRange(arrow)] stringByTrimmingCharactersInSet:space];

        BOOL negated = [want hasPrefix:@"!core."];
        if (negated || [want hasPrefix:@"core."]) {
            NSString* topic = negated ? [want substringFromIndex:1] : want;
            if (![file hasTopic:topic]) {
                printf("%s:%lu: no topic %s\n", tests.UTF8String, (unsigned long)number, topic.UTF8String);
                failed++;
                continue;
            }

            BOOL reaches = [file text:said reachesTopic:topic];
            checked++;
            if (reaches == negated) {
                failed++;
                printf("%s:%lu: \"%s\" %s %s\n", tests.UTF8String, (unsigned long)number, said.UTF8String,
                       reaches ? "reaches" : "doesn't reach", topic.UTF8String);
            }

            continue;
        }

        NSString* got = [file topicForText:said match:AXPhraseMatchWhole];
        if (!got) {
            got = [file topicForText:said match:AXPhraseMatchPattern];
            if (got) {
                got = [got stringByAppendingString:@" *"];
            }
        }

        if (!got) {
            got = @"-";
        }

        checked++;
        if (![got isEqualToString:want]) {
            failed++;
            printf("%s:%lu: \"%s\" => %s, expected %s\n", tests.UTF8String, (unsigned long)number, said.UTF8String,
                   got.UTF8String, want.UTF8String);
        }
    }
    printf("%s: %lu checked, %lu failed\n", tests.lastPathComponent.UTF8String, (unsigned long)checked,
           (unsigned long)failed);
    return failed ? 1 : 0;
}

static NSArray* AXCheckWords(NSString* text, NSString* separator)
{
    NSMutableArray* words = [NSMutableArray array];
    NSCharacterSet* space = [NSCharacterSet whitespaceCharacterSet];
    for (NSString* w in [text componentsSeparatedByString:separator]) {
        NSString* t = [w stringByTrimmingCharactersInSet:space];
        if (t.length) {
            [words addObject:t];
        }
    }
    return words;
}

static int AXCheckLanguage(NSString* tests)
{
    NSUInteger checked = 0, failed = 0, number = 0;
    NSCharacterSet* space = [NSCharacterSet whitespaceCharacterSet];
    for (NSString* raw in AXCheckLines(tests)) {
        number++;
        NSString* line = [raw stringByTrimmingCharactersInSet:space];
        if (line.length == 0 || [line hasPrefix:@";"]) {
            continue;
        }

        NSRange arrow = [line rangeOfString:@"=>" options:NSBackwardsSearch];
        NSString* left = [[line substringToIndex:arrow.location] stringByTrimmingCharactersInSet:space];
        NSString* want = [[line substringFromIndex:NSMaxRange(arrow)] stringByTrimmingCharactersInSet:space];
        NSArray* head = AXCheckWords([left componentsSeparatedByString:@":"][0], @" ");
        NSString* rest = [left rangeOfString:@":"].location == NSNotFound
                             ? @""
                             : [left substringFromIndex:[left rangeOfString:@":"].location + 1];
        NSString* got = nil;
        if ([head[0] isEqualToString:@"match"]) {
            got = AXLanguageMatch(AXCheckWords(rest, @" "), head[1]) ?: @"-";
        } else if ([head[0] isEqualToString:@"plural"]) {
            got = AXLanguagePluralForm(head[1], [head[2] longLongValue]) == AXPluralFormOne ? @"one" : @"other";
        } else if ([head[0] isEqualToString:@"known"]) {
            got = AXLanguageIsKnown(head[1]) ? @"yes" : @"no";
        } else if ([head[0] isEqualToString:@"list"]) {
            got = AXLanguageList(head[1], AXCheckWords(rest, @"|"));
        } else {
            printf("%s:%lu: unknown test \"%s\"\n", tests.UTF8String, (unsigned long)number, [head[0] UTF8String]);
            failed++;
            continue;
        }

        checked++;
        if (![got isEqualToString:want]) {
            failed++;
            printf("%s:%lu: %s => %s, expected %s\n", tests.UTF8String, (unsigned long)number, left.UTF8String,
                   got.UTF8String, want.UTF8String);
        }
    }
    printf("%s: %lu checked, %lu failed\n", tests.lastPathComponent.UTF8String, (unsigned long)checked,
           (unsigned long)failed);
    return failed ? 1 : 0;
}

int main(int argc, char** argv)
{
    @autoreleasepool {
        if (argc == 2 && strcmp(argv[1], "normalize") == 0) {
            return AXCheckNormalize();
        }

        if (argc == 3 && strcmp(argv[1], "language") == 0) {
            return AXCheckLanguage([NSString stringWithUTF8String:argv[2]]);
        }

        if (argc == 4 && strcmp(argv[1], "match") == 0) {
            return AXCheckMatch([NSString stringWithUTF8String:argv[2]], [NSString stringWithUTF8String:argv[3]]);
        }

        fprintf(stderr, "usage: check normalize < pairs\n"
                        "       check language TESTS\n"
                        "       check match FILE.axp TESTS\n");
        return 2;
    }
}
