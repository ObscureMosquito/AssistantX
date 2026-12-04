#import "AXPersonality.h"
#import "AXAceSynth.h"
#import "AXIntent.h"
#import "AXIntentRegistry.h"
#import "AXLog.h"
#import "AXPhrases.h"
#import "AXLanguage.h"
#import "AXModels.h"
#import "../Server/AXServer.h"
#import <pthread.h>
#import <sys/sysctl.h>

#define AX_LOG(...) AXLogWrite(@"[AX/Personality] " __VA_ARGS__)
#define AX_PERSONALITY_DIR AX_PERSONALITY_DIRECTORY

#define AX_AGAIN_WITHIN 600.0

static pthread_mutex_t sFileLock = PTHREAD_MUTEX_INITIALIZER;
static NSString* sFileLanguage;
static AXPhraseFile* sFile;
static BOOL sFileUnreadable;

static AXPhraseFile* AXPersonalityFile(void)
{
    NSString* language = AXServerLanguage();
    pthread_mutex_lock(&sFileLock);
    if (![language isEqualToString:sFileLanguage]) {
        NSMutableArray* available = [NSMutableArray array];
        for (NSString* name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:AX_PERSONALITY_DIR
                                                                                   error:NULL]) {
            if ([[name pathExtension] isEqualToString:@"axp"]) {
                [available addObject:[name stringByDeletingPathExtension]];
            }
        }
        NSString* code = AXLanguageMatch(available, language);
        AXPhraseFile* file =
            code ? [AXPhraseFile
                       fileAtPath:[AX_PERSONALITY_DIR
                                      stringByAppendingPathComponent:[code stringByAppendingPathExtension:@"axp"]]]
                 : nil;
        [sFile release];
        sFile = [file retain];
        sFileUnreadable = code && !file;
        [sFileLanguage release];
        sFileLanguage = [language copy];
        if (file) {
            AX_LOG(@"Siri's language %@: %@.axp", language, code);
        } else {
            AX_LOG(@"Siri's language %@ has no phrase file (built-in sentences only, no small talk)", language);
        }
    }

    AXPhraseFile* file = [[sFile retain] autorelease];
    pthread_mutex_unlock(&sFileLock);
    return file;
}

static NSString* AXPersonalityName(void)
{
    id name = [AXServerAssistantData() objectForKey:@"firstName"];
    return [name isKindOfClass:[NSString class]] && [name length] ? name : nil;
}

static NSString* AXPersonalityDevice(void)
{
    char machine[32] = {0};
    size_t len = sizeof(machine) - 1;
    sysctlbyname("hw.machine", machine, &len, NULL, 0);
    if (strncmp(machine, "iPad", 4) == 0) {
        return @"iPad";
    }

    if (strncmp(machine, "iPod", 4) == 0) {
        return @"iPod touch";
    }

    return @"iPhone";
}

static NSString* AXPersonalityDate(NSString* format)
{
    NSDateFormatter* formatter = [[[NSDateFormatter alloc] init] autorelease];
    if (format) {
        formatter.locale = [[[NSLocale alloc] initWithLocaleIdentifier:AXServerLanguage()] autorelease];
        formatter.dateFormat = format;
    } else {
        formatter.dateStyle = NSDateFormatterNoStyle;
        formatter.timeStyle = NSDateFormatterShortStyle;
    }

    return [formatter stringFromDate:[NSDate date]];
}

static NSString* AXPersonalityFill(NSString* text, NSString* name)
{
    return AXPhrasesFill(text, ^NSDictionary* {
        return @{
            @"name" : name ?: @"",
            @"time" : AXPersonalityDate(nil),
            @"day" : AXPersonalityDate(@"EEEE"),
            @"device" : AXPersonalityDevice(),
            @"year" : AXPersonalityDate(@"yyyy"),
        };
    });
}

static BOOL AXPersonalityAnswer(AXPhraseFile* file, NSString* topic, NSUInteger again, NSString** shown,
                                NSString** spoken)
{
    NSString* name = AXPersonalityName();
    NSString *s = nil, *sp = nil;
    if (![file pickAnswerOfTopic:topic again:again withName:name != nil shown:&s spoken:&sp]) {
        return NO;
    }

    *shown = AXPersonalityFill(s, name);
    if (spoken) {
        *spoken = AXPersonalityFill(sp, name);
    }

    return YES;
}

NSString* AXSay(NSString* topic, NSString* fallback, NSString** spoken)
{
    NSString *shown = nil, *said = nil;
    if (!AXPersonalityAnswer(AXPersonalityFile(), topic, 0, &shown, &said)) {
        shown = said = fallback;
    }

    if (spoken) {
        *spoken = said;
    }

    return shown;
}

id AXSayAddViews(NSString* topic, NSString* fallback, NSString* refId)
{
    NSString* spoken = nil;
    NSString* shown = AXSay(topic, fallback, &spoken);
    return AXSynthAddViewsWithSpokenUtterance(shown, spoken, refId);
}

BOOL AXSiriLanguageUsable(AXLanguageProblem* problem)
{
    AXPhraseFile* file = AXPersonalityFile();
    pthread_mutex_lock(&sFileLock);
    BOOL unreadable = sFileUnreadable;
    pthread_mutex_unlock(&sFileLock);
    AXLanguageProblem why;
    if (unreadable) {
        why = AXLanguageProblemInstallation;
    } else if (!file) {
        why = AXLanguageProblemNotInstalled;
    } else {
        switch (AXModelStateOfPath(AXModelPathForLanguage(AXServerLanguage()))) {
        case AXModelStateReady:
            return YES;
        case AXModelStateMissing:
            why = AXLanguageProblemNotInstalled;
            break;
        default:
            why = AXLanguageProblemDamaged;
            break;
        }
    }

    if (problem) {
        *problem = why;
    }

    return NO;
}

id AXLanguageProblemAddViews(AXLanguageProblem problem, NSString* refId)
{
    return AXSynthAddViewsWithUtterance(AXLanguageProblemSentence(AXServerLanguage(), problem), refId);
}

BOOL AXUnderstands(NSString* topic, NSString* text)
{
    if (text.length == 0) {
        return NO;
    }

    return [AXPersonalityFile() text:text reachesTopic:topic];
}

static pthread_mutex_t sAgainLock = PTHREAD_MUTEX_INITIALIZER;
static NSString* sLastTopic;
static NSUInteger sLastAgain;
static CFAbsoluteTime sLastTime;

static NSUInteger AXPersonalityAgain(NSString* topic)
{
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    pthread_mutex_lock(&sAgainLock);
    NSUInteger again = [topic isEqualToString:sLastTopic] && now - sLastTime < AX_AGAIN_WITHIN ? sLastAgain + 1 : 0;
    [sLastTopic release];
    sLastTopic = [topic copy];
    sLastAgain = again;
    sLastTime = now;
    pthread_mutex_unlock(&sAgainLock);
    return again;
}

@interface AXPersonalityIntent : NSObject <AXIntent>
- (AXPhraseMatch)match;
@end

@interface AXPersonalityPhraseIntent : AXPersonalityIntent
@end

@interface AXPersonalityPatternIntent : AXPersonalityIntent
@end

@implementation AXPersonalityIntent

- (AXPhraseMatch)match
{
    return AXPhraseMatchWhole;
}

- (id)responseForText:(NSString*)text refId:(NSString*)refId
{
    AXPhraseFile* file = AXPersonalityFile();
    NSString* topic = [file topicForText:text match:[self match]];
    if (!topic) {
        return nil;
    }

    NSUInteger again = AXPersonalityAgain(topic);
    NSString *shown = nil, *spoken = nil;
    if (!AXPersonalityAnswer(file, topic, again, &shown, &spoken)) {
        return nil;
    }

    AX_LOG(@"\"%@\" is %@%@", text, topic,
           again ? [NSString stringWithFormat:@" (again, %lu)", (unsigned long)again] : @"");

    id views = AXSynthAddViewsWithSpokenUtterance(shown, spoken, refId);
    AXPhraseTopicFlags flags = [file flagsOfTopic:topic];
    AXAfterSpeaking after = AXAfterSpeakingNothing;
    if (flags & AXPhraseTopicDismiss) {
        after |= AXAfterSpeakingClose;
    }

    if (flags & AXPhraseTopicListen) {
        after |= AXAfterSpeakingListen;
    }

    AXSynthSetAfterSpeaking(views, after);
    return views;
}

@end

@implementation AXPersonalityPhraseIntent
- (NSInteger)priority
{
    return NSIntegerMax;
}
@end

@implementation AXPersonalityPatternIntent
- (NSInteger)priority
{
    return NSIntegerMin;
}
- (AXPhraseMatch)match
{
    return AXPhraseMatchPattern;
}
@end

void AXPersonalityInstall(void)
{
    AXIntentRegistry* registry = [AXIntentRegistry sharedRegistry];
    [registry registerIntent:[[[AXPersonalityPhraseIntent alloc] init] autorelease]];
    [registry registerIntent:[[[AXPersonalityPatternIntent alloc] init] autorelease]];
}
