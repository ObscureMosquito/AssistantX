#import "AXServer.h"
#import "AXLog.h"

#import <dlfcn.h>
#import <pthread.h>
#import <sys/stat.h>

#import "AXAceSynth.h"
#import "AXDeviceState.h"
#import "AXDisambiguation.h"
#import "AXInject.h"
#import "AXIntentRegistry.h"
#import "AXPersonality.h"
#import "AXLanguage.h"
#import "AXModels.h"
#import "AXRecognizer.h"
#import "AXResponseBuilder.h"
#import "AXSettings.h"
#import "AXSpeexDecoder.h"
#import "AXTransport.h"

#define AX_LOG(...) AXLogWrite(@"[AX/Server] " __VA_ARGS__)

#define AX_SERVER_MAX_SPEECH_SECONDS 30.0
#define AX_SERVER_SAMPLE_RATE 16000.0

@interface AXServerSpeech : NSObject
@property (nonatomic, copy) NSString* refId;
@property (nonatomic, assign) BOOL recognizable;
@property (nonatomic, retain) AXSpeexDecoder* speex;
@property (nonatomic, assign) BOOL finished;
@property (nonatomic, assign) BOOL clientFinished;
@property (nonatomic, assign) BOOL decodeFailed;
@property (nonatomic, assign) NSUInteger packetCount;
@property (nonatomic, assign) NSUInteger byteCount;
@property (nonatomic, assign) NSUInteger sampleCount;
@property (nonatomic, assign) BOOL dictation;
@property (nonatomic, copy) NSString* language;
@property (nonatomic, retain) NSMutableData* recording;
@end

@implementation AXServerSpeech
- (void)dealloc
{
    [_refId release];
    [_language release];
    [_speex release];
    [_recording release];
    [super dealloc];
}
@end

@interface AXServerSentCommand : NSObject
@property (nonatomic, retain) id command;
@property (nonatomic, copy) void (^replyHandler)(id reply);
@end

@implementation AXServerSentCommand
- (void)dealloc
{
    [_command release];
    [_replyHandler release];
    [super dealloc];
}
@end

#define AX_SERVER_SENT_LIMIT 128

static dispatch_queue_t sQueue;
static AXServerSpeech* sSpeech;
static NSString* sAssistantDataAnchor;

// Guarded by sClientLock because AXServerSend runs on any thread
static pthread_mutex_t sClientLock = PTHREAD_MUTEX_INITIALIZER;
static NSMutableDictionary* sSentCommands;
static NSMutableArray* sSentOrder;
static id sRequestOrigin;
static NSDictionary* sAssistantData;
static NSString* sSessionLanguage;
static CFAbsoluteTime sRequestOriginTime;
static NSMutableDictionary* sOpenRequests;
static NSMutableArray* sCancelled;

// The client fails a request that shows no UI for 15 s after recording ends
#define AX_SERVER_PROGRESS_AFTER 7.0
#define AX_SERVER_GIVE_UP_AFTER 15.0

@interface AXServerOpenRequest : NSObject
@property (nonatomic, assign) BOOL showedSomething;
@end

@implementation AXServerOpenRequest
@end

static id AXServerValue(id object, NSString* key)
{
    @try {
        return [object valueForKey:key];
    } @catch (NSException* exception) {
        return nil;
    }
}

static id AXServerMake(const char* className, NSString* refId)
{
    id object = AXAceMakeObject(className, NULL);
    if (!object) {
        return nil;
    }

    @try {
        [object setValue:[AXResponseBuilder generateAceId] forKey:@"aceId"];
        if (refId) {
            [object setValue:refId forKey:@"refId"];
        }
    } @catch (NSException* exception) {
        AX_LOG(@"cannot build %s: %@", className, exception.reason);
        return nil;
    }
    return object;
}

static void AXServerSet(id object, NSString* key, id value)
{
    @try {
        [object setValue:value forKey:key];
    } @catch (NSException* exception) {
        AX_LOG(@"%@.%@ not settable: %@", NSStringFromClass([object class]), key, exception.reason);
    }
}

static NSString* AXServerString(id object, NSString* key)
{
    id value = AXServerValue(object, key);
    return [value isKindOfClass:[NSString class]] ? value : nil;
}

static void AXServerRemember(id command, void (^replyHandler)(id))
{
    NSString* aceId = AXServerString(command, @"aceId");
    if (aceId.length == 0) {
        return;
    }

    AXServerSentCommand* sent = [[[AXServerSentCommand alloc] init] autorelease];
    sent.command = command;
    sent.replyHandler = replyHandler;
    pthread_mutex_lock(&sClientLock);
    if (!sSentCommands) {
        sSentCommands = [[NSMutableDictionary alloc] init];
        sSentOrder = [[NSMutableArray alloc] init];
    }

    if (!sSentCommands[aceId]) {
        [sSentOrder addObject:aceId];
    }

    sSentCommands[aceId] = sent;
    while (sSentOrder.count > AX_SERVER_SENT_LIMIT) {
        [sSentCommands removeObjectForKey:sSentOrder[0]];
        [sSentOrder removeObjectAtIndex:0];
    }
    pthread_mutex_unlock(&sClientLock);
}

static AXServerSentCommand* AXServerTakeSent(NSString* aceId)
{
    if (aceId.length == 0) {
        return nil;
    }

    pthread_mutex_lock(&sClientLock);
    AXServerSentCommand* sent = [[sSentCommands[aceId] retain] autorelease];
    if (sent) {
        [sSentCommands removeObjectForKey:aceId];
        [sSentOrder removeObject:aceId];
    }

    pthread_mutex_unlock(&sClientLock);
    return sent;
}

static void AXServerDeliverReply(AXServerSentCommand* sent, id reply)
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (sent.replyHandler) {
            sent.replyHandler(reply);
        }
    });
}

// The client drops the reply to a command that has no aceId
static void AXServerEnsureAceId(id object)
{
    if (AXServerString(object, @"aceId").length == 0) {
        AXServerSet(object, @"aceId", [AXResponseBuilder generateAceId]);
    }
}

static void AXServerRequestClosed(NSString* refId)
{
    if (refId.length == 0) {
        return;
    }

    pthread_mutex_lock(&sClientLock);
    [sOpenRequests removeObjectForKey:refId];
    pthread_mutex_unlock(&sClientLock);
}

#define AX_SERVER_CANCELLED_LIMIT 16
static void AXServerRequestCancelled(NSString* refId)
{
    if (refId.length == 0) {
        return;
    }

    AXServerRequestClosed(refId);
    pthread_mutex_lock(&sClientLock);
    if (!sCancelled) {
        sCancelled = [[NSMutableArray alloc] init];
    }

    [sCancelled addObject:[[refId copy] autorelease]];
    if (sCancelled.count > AX_SERVER_CANCELLED_LIMIT) {
        [sCancelled removeObjectAtIndex:0];
    }

    pthread_mutex_unlock(&sClientLock);
}

static BOOL AXServerWasCancelled(NSString* refId)
{
    if (refId.length == 0) {
        return NO;
    }

    pthread_mutex_lock(&sClientLock);
    BOOL cancelled = [sCancelled containsObject:refId];
    pthread_mutex_unlock(&sClientLock);
    return cancelled;
}

static void AXServerNoteSent(id object)
{
    NSString* refId = AXServerString(object, @"refId");
    if (refId.length == 0) {
        return;
    }

    NSString* className = NSStringFromClass([object class]);
    pthread_mutex_lock(&sClientLock);
    AXServerOpenRequest* request = sOpenRequests[refId];
    if (request) {
        if ([className isEqualToString:@"SARequestCompleted"] || [className isEqualToString:@"SASSpeechFailure"]) {
            [sOpenRequests removeObjectForKey:refId];
        } else if ([className hasPrefix:@"SAUI"]) {
            request.showedSomething = YES;
        }
    }

    pthread_mutex_unlock(&sClientLock);
}

static id AXServerSay(NSString* topic, NSString* fallback, NSString* refId, NSString* dialogPhase)
{
    id addViews = AXSayAddViews(topic, fallback, refId);
    if (addViews) {
        AXServerSet(addViews, @"dialogPhase", dialogPhase);
    }

    return addViews;
}

static void AXServerRequestOpened(NSString* refId)
{
    if (refId.length == 0) {
        return;
    }

    AXServerOpenRequest* request = [[[AXServerOpenRequest alloc] init] autorelease];
    NSString* key = [[refId copy] autorelease];
    pthread_mutex_lock(&sClientLock);
    if (!sOpenRequests) {
        sOpenRequests = [[NSMutableDictionary alloc] init];
    }

    sOpenRequests[key] = request;
    pthread_mutex_unlock(&sClientLock);

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(AX_SERVER_PROGRESS_AFTER * NSEC_PER_SEC)), sQueue, ^{
        pthread_mutex_lock(&sClientLock);
        BOOL silent = sOpenRequests[key] == request && !request.showedSomething;
        pthread_mutex_unlock(&sClientLock);
        if (!silent) {
            return;
        }

        AX_LOG(@"request %@ showed no UI after %.0fs (wait prompt sent)", key, AX_SERVER_PROGRESS_AFTER);
        AXServerSend(AXServerSay(@"core.one_moment", @"One moment…", key, @"Reflection"));
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(AX_SERVER_GIVE_UP_AFTER * NSEC_PER_SEC)), sQueue, ^{
        pthread_mutex_lock(&sClientLock);
        BOOL open = sOpenRequests[key] == request;
        pthread_mutex_unlock(&sClientLock);
        if (!open) {
            return;
        }

        AX_LOG(@"request %@ timed out after %.0fs", key, AX_SERVER_GIVE_UP_AFTER);
        AXServerSend(AXServerSay(@"core.too_long", @"Sorry, that took too long. Please try again.", key, @"Error"));
        AXServerSend(AXSynthRequestCompleted(key));
    });
}

BOOL AXServerSend(id object)
{
    if (!object) {
        return NO;
    }

    NSString* refId = AXServerString(object, @"refId");
    if (AXServerWasCancelled(refId)) {
        if (AXInjectTakeSentPromptRefId(object).length > 0) {
            AXInjectClearConfirmation();
        }

        AX_LOG(@"dropping %@ for cancelled request %@", NSStringFromClass([object class]), refId);
        return NO;
    }

    AXServerEnsureAceId(object);
    AXServerRemember(object, nil);
    if (!AXTransportDeliver(object)) {
        return NO;
    }

    AXServerNoteSent(object);

    NSString* promptRefId = AXInjectTakeSentPromptRefId(object);
    if (promptRefId.length > 0) {
        AX_LOG(@"request %@ completed after the confirmation prompt", promptRefId);
        AXServerSend(AXSynthRequestCompleted(promptRefId));
    }

    return YES;
}

void AXServerSendCommand(id command, NSTimeInterval timeout, void (^replyHandler)(id reply))
{
    if (!command) {
        return;
    }

    if (!replyHandler) {
        AXServerSend(command);
        return;
    }

    AXServerEnsureAceId(command);
    NSString* aceId = AXServerString(command, @"aceId");
    AXServerRemember(command, replyHandler);
    if (!AXTransportDeliver(command)) {
        AXServerSentCommand* sent = AXServerTakeSent(aceId);
        if (sent) {
            AXServerDeliverReply(sent, nil);
        }

        return;
    }

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MAX(0.5, timeout) * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
                       AXServerSentCommand* sent = AXServerTakeSent(aceId);
                       if (sent) {
                           AX_LOG(@"no reply to %@ within %.1fs", NSStringFromClass([command class]), timeout);
                           sent.replyHandler(nil);
                       }
                   });
}

id AXServerLastRequestOrigin(NSTimeInterval* secondsSinceReceived)
{
    pthread_mutex_lock(&sClientLock);
    id origin = [[sRequestOrigin retain] autorelease];
    CFAbsoluteTime received = sRequestOriginTime;
    pthread_mutex_unlock(&sClientLock);
    if (secondsSinceReceived) {
        *secondsSinceReceived = origin ? MAX(0.0, CFAbsoluteTimeGetCurrent() - received) : 0.0;
    }

    return origin;
}

static NSString* AXServerNewIdentifier(void)
{
    CFUUIDRef uuid = CFUUIDCreate(NULL);
    NSString* string = [(NSString*)CFUUIDCreateString(NULL, uuid) autorelease];
    CFRelease(uuid);
    return string;
}

static NSString* AXServerCodecName(id codec)
{
    if ([codec isKindOfClass:[NSString class]]) {
        return codec;
    }

    if ([codec respondsToSelector:@selector(intValue)]) {
        NSString* (*toString)(int) = (NSString * (*)(int)) dlsym(RTLD_DEFAULT, "stringForSASCodec");
        if (toString) {
            return toString([codec intValue]);
        }
    }

    return nil;
}

static BOOL AXServerCodecIsPCM16k(NSString* codec)
{
    return [codec isEqualToString:@"PCM_Mono_16Bit_16000Hz"];
}

static BOOL AXServerCodecIsSpeexWideband(NSString* codec)
{
    return [codec hasPrefix:@"Speex_WB"];
}

static NSString* AXServerSpeechFailureMessage(AXServerSpeech* speech, NSString** spoken)
{
    AXRecognizerLoadOutcome outcome = [AXActiveRecognizer() lastLoadOutcome];
    NSString* language = speech.dictation && speech.language.length ? speech.language : AXServerLanguage();
    if (outcome == AXRecognizerLoadOutcomeNoModel || outcome == AXRecognizerLoadOutcomeUnchecked ||
        outcome == AXRecognizerLoadOutcomeFailedInitError) {
        NSString* sentence = AXLanguageProblemSentence(language, outcome == AXRecognizerLoadOutcomeNoModel
                                                                     ? AXLanguageProblemNotInstalled
                                                                     : AXLanguageProblemDamaged);
        if (spoken) {
            *spoken = sentence;
        }

        return sentence;
    }
    if (!speech.recognizable || speech.decodeFailed) {
        return AXSay(@"core.audio_problem", @"Sorry, I couldn't process the audio from this device.", spoken);
    }

    return AXSay(@"core.not_heard", @"Sorry, I didn't catch that.", spoken);
}

#define AX_RECORDINGS_LIMIT 500

static void AXServerAppendLE32(NSMutableData* d, uint32_t v)
{
    uint8_t b[4] = {v, v >> 8, v >> 16, v >> 24};
    [d appendBytes:b length:4];
}

static void AXServerAppendLE16(NSMutableData* d, uint16_t v)
{
    uint8_t b[2] = {v, v >> 8};
    [d appendBytes:b length:2];
}

static void AXServerSaveRecording(AXServerSpeech* speech, NSString* hyp)
{
    NSData* pcm = speech.recording;
    if (pcm.length == 0) {
        return;
    }

    NSString* kind = speech.dictation ? @"dictation" : @"speech";
    NSString* recognized = hyp ?: @"";
    NSString* refId = speech.refId ?: @"";
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        NSFileManager* fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath:AX_RECORDINGS_PATH withIntermediateDirectories:YES attributes:nil error:NULL];
        NSDateFormatter* df = [[[NSDateFormatter alloc] init] autorelease];
        [df setLocale:[[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"] autorelease]];
        [df setDateFormat:@"yyyyMMdd-HHmmss"];
        NSString* base = [NSString stringWithFormat:@"%@-%@-%@", [df stringFromDate:[NSDate date]],
                                                    refId.length >= 8 ? [refId substringToIndex:8] : refId, kind];
        NSString* stem = [AX_RECORDINGS_PATH stringByAppendingPathComponent:base];

        NSMutableData* wav = [NSMutableData dataWithCapacity:44 + pcm.length];
        [wav appendBytes:"RIFF" length:4];
        AXServerAppendLE32(wav, (uint32_t)(36 + pcm.length));
        [wav appendBytes:"WAVEfmt " length:8];
        AXServerAppendLE32(wav, 16);
        AXServerAppendLE16(wav, 1);
        AXServerAppendLE16(wav, 1);
        AXServerAppendLE32(wav, (uint32_t)AX_SERVER_SAMPLE_RATE);
        AXServerAppendLE32(wav, (uint32_t)AX_SERVER_SAMPLE_RATE * 2);
        AXServerAppendLE16(wav, 2);
        AXServerAppendLE16(wav, 16);
        [wav appendBytes:"data" length:4];
        AXServerAppendLE32(wav, (uint32_t)pcm.length);
        [wav appendData:pcm];
        BOOL ok = [wav writeToFile:[stem stringByAppendingPathExtension:@"wav"] atomically:YES];
        NSString* note =
            [NSString stringWithFormat:@"%@\t%@\t%.2f\n", kind, recognized, pcm.length / 2 / AX_SERVER_SAMPLE_RATE];
        [note writeToFile:[stem stringByAppendingPathExtension:@"txt"] atomically:YES encoding:NSUTF8StringEncoding
                    error:NULL];
        if (!ok) {
            AX_LOG(@"couldn't save the recording %@", base);
        }

        NSArray* names = [[fm contentsOfDirectoryAtPath:AX_RECORDINGS_PATH
                                                  error:NULL] sortedArrayUsingSelector:@selector(compare:)];
        NSMutableArray* wavs = [NSMutableArray array];
        for (NSString* name in names) {
            if ([name.pathExtension isEqualToString:@"wav"]) {
                [wavs addObject:name];
            }
        }
        for (NSUInteger i = 0; i + AX_RECORDINGS_LIMIT < wavs.count; i++) {
            NSString* old = [AX_RECORDINGS_PATH stringByAppendingPathComponent:[wavs objectAtIndex:i]];
            [fm removeItemAtPath:old error:NULL];
            [fm removeItemAtPath:[[old stringByDeletingPathExtension] stringByAppendingPathExtension:@"txt"]
                           error:NULL];
        }
    });
}

static void AXServerAnswerSpeech(AXServerSpeech* speech, NSString* hyp)
{
    if (speech.recording) {
        AXServerSaveRecording(speech, hyp);
    }

    if (speech != sSpeech) {
        AX_LOG(@"dropping result for superseded request %@", speech.refId);
        return;
    }

    // sSpeech holds the only reference, copy what is needed before releasing it
    NSString* refId = [[speech.refId retain] autorelease];
    BOOL dictation = speech.dictation;
    NSString* dictationLanguage = [[speech.language retain] autorelease];
    BOOL clientFinished = speech.clientFinished;
    NSString* spoken = nil;
    NSString* message = hyp.length > 0 ? nil : AXServerSpeechFailureMessage(speech, &spoken);
    [sSpeech release];
    sSpeech = nil;
    speech = nil;

    if (hyp.length > 0) {
        AX_LOG(@"request %@ recognized \"%@\"%@", refId, hyp, dictation ? @" (dictation)" : @"");
        if (dictation) {
            AXInjectAnswerDictation(hyp, refId, dictationLanguage);
        } else {
            AXInjectAnswerSpeech(hyp, refId);
        }

        return;
    }

    AX_LOG(@"request %@ recognized nothing (answering \"%@\")", refId, message);
    if (!clientFinished || dictation) {
        id failure = AXServerMake("SASSpeechFailure", refId);
        AXServerSet(failure, @"reasonDescription", message);
        AXServerSend(failure);
        return;
    }

    AXServerSend(AXSynthAddViewsWithSpokenUtterance(message, spoken, refId));
    AXServerSend(AXSynthRequestCompleted(refId));
}

static void AXServerFinishSpeech(AXServerSpeech* speech, NSString* why)
{
    if (!speech || speech.finished) {
        return;
    }

    speech.finished = YES;
    AX_LOG(@"request %@ end of speech (%@): %lu packets, %lu bytes, %.1fs "
           @"of audio%@",
           speech.refId, why, (unsigned long)speech.packetCount, (unsigned long)speech.byteCount,
           speech.sampleCount / AX_SERVER_SAMPLE_RATE,
           speech.speex ? [NSString stringWithFormat:@" (Speex decode %.1f ms)", speech.speex.decodeTime * 1000.0]
                        : @"");
    AXServerRequestOpened(speech.refId);
    id<AXRecognizer> recognizer = AXActiveRecognizer();
    NSString* hyp = [recognizer endUtteranceWithContext:speech.refId];
    if (hyp.length == 0 && [recognizer deferredDecodeInFlight]) {
        return;
    }

    AXServerAnswerSpeech(speech, hyp);
}

static void AXServerDropSpeech(NSString* why)
{
    if (!sSpeech) {
        return;
    }

    AX_LOG(@"request %@ dropped: %@", sSpeech.refId, why);
    if (!sSpeech.finished) {
        [AXActiveRecognizer() endUtteranceWithContext:nil];
    }

    [sSpeech release];
    sSpeech = nil;
}

static void AXServerStartSpeech(id start, NSString* refId)
{
    if (sSpeech) {
        AXServerDropSpeech(@"superseded by a new request");
    }

    NSString* codec = AXServerCodecName(AXServerValue(start, @"codec"));
    AXServerSpeech* speech = [[AXServerSpeech alloc] init];
    speech.refId = refId;
    if (AXServerCodecIsSpeexWideband(codec)) {
        speech.speex = [[[AXSpeexDecoder alloc] initWithSampleRate:AX_SERVER_SAMPLE_RATE] autorelease];
        speech.recognizable = speech.speex != nil;
    } else {
        speech.recognizable = AXServerCodecIsPCM16k(codec);
    }

    speech.dictation = [NSStringFromClass([start class]) rangeOfString:@"Dictation"].location != NSNotFound;
    if (speech.dictation) {
        speech.language = AXServerString(start, @"language");
    }

    if (speech.dictation && speech.language.length) {
        AXModelState state = AXModelStateOfPath(AXModelPathForLanguage(speech.language));
        if (state != AXModelStateReady) {
            AX_LOG(@"dictation %@ in %@ failed (no model ready)", refId, speech.language);
            id failure = AXServerMake("SASSpeechFailure", refId);
            AXServerSet(failure, @"reasonDescription",
                        AXLanguageProblemSentence(speech.language, state == AXModelStateMissing
                                                                       ? AXLanguageProblemNotInstalled
                                                                       : AXLanguageProblemDamaged));
            AXServerSend(failure);
            [speech release];
            return;
        }
    }

    if (speech.recognizable && AXSettingsSaveRecordings()) {
        speech.recording = [NSMutableData data];
    }

    sSpeech = speech;
    AX_LOG(@"speech request %@ codec=%@%@", refId, codec,
           speech.recognizable ? @"" : @" (cannot decode: not recognizable)");

    [AXActiveRecognizer()
        startUtteranceInLanguage:speech.dictation && speech.language.length ? speech.language : AXServerLanguage()];
}

static void AXServerSpeechPacket(id packet)
{
    AXServerSpeech* speech = sSpeech;
    if (!speech) {
        return;
    }

    NSArray* chunks = AXServerValue(packet, @"packets");
    NSUInteger bytes = 0;
    for (NSData* chunk in chunks) {
        if ([chunk isKindOfClass:[NSData class]]) {
            bytes += chunk.length;
        }
    }
    speech.packetCount += 1;
    speech.byteCount += bytes;
    if (speech.packetCount == 1) {
        AX_LOG(@"request %@ audio started (%lu chunks, %lu bytes in the first "
               @"packet)",
               speech.refId, (unsigned long)chunks.count, (unsigned long)bytes);
    }

    if (speech.finished || !speech.recognizable) {
        return;
    }

    id<AXRecognizer> recognizer = AXActiveRecognizer();
    for (NSData* chunk in chunks) {
        if (![chunk isKindOfClass:[NSData class]] || chunk.length == 0) {
            continue;
        }

        NSData* pcm = chunk;
        if (speech.speex) {
            NSMutableData* decoded = [NSMutableData data];
            if (![speech.speex decodePacket:chunk into:decoded]) {
                speech.decodeFailed = YES;
            }

            pcm = decoded;
        }

        NSUInteger count = pcm.length / sizeof(int16_t);
        if (count == 0) {
            continue;
        }

        [recognizer processSamples:(const int16_t*)pcm.bytes count:count];
        [speech.recording appendBytes:pcm.bytes length:count * sizeof(int16_t)];
        speech.sampleCount += count;
    }
    if (speech.sampleCount >= AX_SERVER_MAX_SPEECH_SECONDS * AX_SERVER_SAMPLE_RATE) {
        AXServerFinishSpeech(speech, @"maximum duration");
    }
}

static void AXServerSetAssistantData(id object)
{
    NSDictionary* plist =
        [object respondsToSelector:@selector(dictionary)] ? [object performSelector:@selector(dictionary)] : nil;
    NSDictionary* properties = [plist isKindOfClass:[NSDictionary class]] ? plist[@"properties"] : nil;
    if (![properties isKindOfClass:[NSDictionary class]]) {
        return;
    }

    pthread_mutex_lock(&sClientLock);
    [sAssistantData release];
    sAssistantData = [properties copy];
    pthread_mutex_unlock(&sClientLock);
    AX_LOG(@"assistant data: temperatureUnit=%@ region=%@ (%lu keys)", properties[@"temperatureUnit"],
           properties[@"region"], (unsigned long)properties.count);
}

static void AXServerSetSessionLanguage(id object)
{
    NSString* language = AXServerString(object, @"language");
    if (language.length == 0) {
        return;
    }

    pthread_mutex_lock(&sClientLock);
    BOOL changed = ![language isEqualToString:sSessionLanguage];
    if (changed) {
        [sSessionLanguage release];
        sSessionLanguage = [language copy];
    }

    pthread_mutex_unlock(&sClientLock);
    if (changed) {
        AX_LOG(@"session language: %@", language);
    }
}

static NSString* AXServerSettingLanguage(void)
{
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    static NSString* cached;
    static struct timespec stamps[2];
    static BOOL read;
    const char* paths[] = AX_SIRI_LANGUAGE_FILES;
    struct timespec now[2];
    memset(now, 0, sizeof(now));
    for (int i = 0; i < 2; i++) {
        struct stat st;
        if (stat(paths[i], &st) == 0) {
            now[i] = st.st_mtimespec;
        }
    }
    pthread_mutex_lock(&lock);
    if (!read || memcmp(now, stamps, sizeof(now)) != 0) {
        NSString* language = AXSiriLanguageSettingIfSet();
        if (read && !(language == cached || [language isEqualToString:cached])) {
            AX_LOG(@"Siri's language changed to %@", language ?: @"(unset)");
        }

        [cached release];
        cached = [language copy];
        memcpy(stamps, now, sizeof(now));
        read = YES;
    }

    NSString* language = [[cached retain] autorelease];
    pthread_mutex_unlock(&lock);
    return language;
}

// The setting wins because iOS 7.1 reloads sessions with the old language
NSString* AXServerLanguage(void)
{
    NSString* setting = AXServerSettingLanguage();
    if (setting) {
        return setting;
    }

    pthread_mutex_lock(&sClientLock);
    NSString* language = [[sSessionLanguage retain] autorelease];
    pthread_mutex_unlock(&sClientLock);
    return language ?: @"en-US";
}

NSDictionary* AXServerAssistantData(void)
{
    pthread_mutex_lock(&sClientLock);
    NSDictionary* data = [[sAssistantData retain] autorelease];
    pthread_mutex_unlock(&sClientLock);
    return data;
}

static void AXServerClearContext(void)
{
    BOOL listPending = AXDisambiguationPending();
    if (listPending) {
        AXDisambiguationClear();
    }

    AXInjectClearConfirmation();
    [[AXIntentRegistry sharedRegistry] contextCleared];
    AX_LOG(@"context cleared%@", listPending ? @" (dropped an open list)" : @"");
}

static void AXServerSetRestrictions(id object)
{
    NSArray* restrictions = AXServerValue(object, @"restrictions");
    if (![restrictions isKindOfClass:[NSArray class]]) {
        restrictions = nil;
    }

    BOOL locked = NO;
    for (id restriction in restrictions) {
        NSString* name = [restriction description];
        if ([name rangeOfString:@"notification" options:NSCaseInsensitiveSearch].location == NSNotFound) {
            locked = YES;
            break;
        }
    }
    AX_LOG(@"restrictions %@ -> device %@", [restrictions componentsJoinedByString:@", "] ?: @"(none)",
           locked ? @"locked" : @"unlocked");
    AXDeviceStateDidChange(locked);
}

static void AXServerSetRequestOrigin(id origin)
{
    NSMutableArray* waiting = [NSMutableArray array];
    pthread_mutex_lock(&sClientLock);
    [sRequestOrigin release];
    sRequestOrigin = [origin retain];
    sRequestOriginTime = CFAbsoluteTimeGetCurrent();
    for (NSString* aceId in [[sSentOrder copy] autorelease]) {
        AXServerSentCommand* sent = sSentCommands[aceId];
        if (sent.replyHandler && [NSStringFromClass([sent.command class]) isEqualToString:@"SAGetRequestOrigin"]) {
            [waiting addObject:sent];
            [sSentCommands removeObjectForKey:aceId];
            [sSentOrder removeObject:aceId];
        }
    }
    pthread_mutex_unlock(&sClientLock);
    for (AXServerSentCommand* sent in waiting) {
        AXServerDeliverReply(sent, origin);
    }
}

static void AXServerHandle(id object)
{
    NSString* className = NSStringFromClass([object class]);
    if ([className isEqualToString:@"SASSpeechPacket"]) {
        AXServerSpeechPacket(object);
        return;
    }

    NSString* aceId = AXServerValue(object, @"aceId");
    NSString* refId = AXServerValue(object, @"refId");
    AX_LOG(@"<- %@ aceId=%@ refId=%@", className, aceId, refId);

    AXServerSentCommand* sent = AXServerTakeSent(refId);
    if (sent) {
        if ([className isEqualToString:@"SASetRequestOrigin"]) {
            AXServerSetRequestOrigin(object);
        }

        AXServerDeliverReply(sent, object);
        return;
    }

    if ([className isEqualToString:@"SALoadAssistant"]) {
        AXServerSetSessionLanguage(object);
        id loaded = AXServerMake("SAAssistantLoaded", aceId);
        AXServerSet(loaded, @"version", @"AssistantX");
        if (sAssistantDataAnchor) {
            AXServerSet(loaded, @"dataAnchor", sAssistantDataAnchor);
        }

        AXServerSet(loaded, @"requestSync", @NO);
        AXServerSet(loaded, @"syncAnchors", @[]);
        AXServerSend(loaded);
    } else if ([className isEqualToString:@"SACreateAssistant"]) {
        AXServerSetSessionLanguage(object);
        id created = AXServerMake("SAAssistantCreated", aceId);
        AXServerSet(created, @"assistantId", AXServerNewIdentifier());
        AXServerSet(created, @"speechId", AXServerNewIdentifier());
        AXServerSend(created);
        id loaded = AXServerMake("SAAssistantLoaded", aceId);
        AXServerSet(loaded, @"version", @"AssistantX");
        AXServerSet(loaded, @"requestSync", @NO);
        AXServerSet(loaded, @"syncAnchors", @[]);
        AXServerSend(loaded);
    } else if ([className isEqualToString:@"SADestroyAssistant"]) {
        AXServerSend(AXServerMake("SAAssistantDestroyed", aceId));
    } else if ([className isEqualToString:@"SASetAssistantData"]) {
        id anchor = AXServerValue(object, @"anchor");
        [sAssistantDataAnchor release];
        sAssistantDataAnchor = [anchor isKindOfClass:[NSString class]] ? [anchor copy] : nil;
        AXServerSetAssistantData(object);
    } else if ([className isEqualToString:@"SASyncGetAnchors"]) {
        id response = AXServerMake("SASyncGetAnchorsResponse", aceId);
        AXServerSet(response, @"anchors", @[]);
        AXServerSend(response);
    } else if ([className isEqualToString:@"SASyncChunk"]) {
        AXServerSend(AXServerMake("SASyncChunkAccepted", aceId));
    } else if ([className isEqualToString:@"SASStartSpeechRequest"] ||
               [className isEqualToString:@"SASStartSpeechDictation"]) {
        AXServerStartSpeech(object, aceId);
    } else if ([className isEqualToString:@"SASFinishSpeech"]) {
        if (sSpeech && (!refId || [refId isEqual:sSpeech.refId])) {
            sSpeech.clientFinished = YES;
            AXServerFinishSpeech(sSpeech, @"client finished");
        }
    } else if ([className isEqualToString:@"SASCancelSpeech"]) {
        AXServerRequestCancelled(refId);
        if (sSpeech && (!refId || [refId isEqual:sSpeech.refId])) {
            AXServerDropSpeech(@"client cancelled speech");
        }
    } else if ([className isEqualToString:@"SACancelRequest"]) {
        AXServerRequestCancelled(refId);
        if (sSpeech && [refId isEqual:sSpeech.refId]) {
            AXServerDropSpeech(@"client cancelled the request");
        }

        AXServerSend(AXServerMake("SACancelSucceeded", aceId));
    } else if ([className isEqualToString:@"SAStartRequest"]) {
        id utterance = AXServerValue(object, @"utterance");
        if ([utterance isKindOfClass:[NSString class]] && [(NSString*)utterance length] > 0) {
            AXServerRequestOpened(aceId);
            AXInjectAnswerRequest(utterance, aceId);
        }
    } else if ([className isEqualToString:@"SASStartCorrectedSpeechRequest"]) {
        id utterance = AXServerValue(object, @"utterance");
        if (![utterance isKindOfClass:[NSString class]]) {
            utterance = nil;
        }

        AXServerRequestOpened(aceId);
        AX_LOG(@"request %@: the bubble was edited to \"%@\"", aceId, utterance);
        if (!AXInjectAnswerRecognized(utterance, aceId, nil)) {
            AXServerSend(AXServerSay(@"core.not_heard", @"Sorry, I didn't catch that.", aceId, @"Error"));
            AXServerSend(AXSynthRequestCompleted(aceId));
        }
    } else if ([className isEqualToString:@"SAClearContext"]) {
        AXServerClearContext();
    } else if ([className isEqualToString:@"SARollbackRequest"]) {
        AX_LOG(@"rollback of %@ unsupported (context stays cleared)", AXServerValue(object, @"requestId"));
    } else if ([className isEqualToString:@"SASetRestrictions"]) {
        AXServerSetRestrictions(object);
    } else if ([className isEqualToString:@"SASetRequestOrigin"]) {
        AXServerSetRequestOrigin(object);
    }
}

void AXServerInstall(void)
{
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sQueue = dispatch_queue_create("com.skyglow.assistantx.server", DISPATCH_QUEUE_SERIAL);
    });

    [AXActiveRecognizer() setDeferredDecodeHandler:^(NSString* hyp, id context) {
        dispatch_async(sQueue, ^{
            @autoreleasepool {
                AXServerSpeech* speech = sSpeech;
                if (!speech || !speech.finished || ![speech.refId isEqual:context]) {
                    AX_LOG(@"discarding deferred result for request %@", context);
                    return;
                }

                AXServerAnswerSpeech(speech, hyp);
            }
        });
    }];
    AX_LOG(@"built-in ACE server ready");
}

BOOL AXServerOwnsReply(NSString* refId)
{
    if (refId.length == 0) {
        return NO;
    }

    pthread_mutex_lock(&sClientLock);
    BOOL mine = [sSentCommands objectForKey:refId] != nil;
    pthread_mutex_unlock(&sClientLock);
    return mine;
}

void AXServerNote(id aceObject)
{
    if (!aceObject || !sQueue) {
        return;
    }

    dispatch_async(sQueue, ^{
        @autoreleasepool {
            @try {
                NSString* className = NSStringFromClass([aceObject class]);
                if ([className isEqualToString:@"SASetAssistantData"]) {
                    AXServerSetAssistantData(aceObject);
                } else if ([className isEqualToString:@"SALoadAssistant"] ||
                           [className isEqualToString:@"SACreateAssistant"]) {
                    AXServerSetSessionLanguage(aceObject);
                } else if ([className isEqualToString:@"SASetRestrictions"]) {
                    AXServerSetRestrictions(aceObject);
                } else if ([className isEqualToString:@"SASetRequestOrigin"]) {
                    AXServerSetRequestOrigin(aceObject);
                } else if ([className isEqualToString:@"SAClearContext"]) {
                    AXServerClearContext();
                }
            } @catch (NSException* exception) {
                AX_LOG(@"noting %@ threw: %@", NSStringFromClass([aceObject class]), exception.reason);
            }
        }
    });
}

void AXServerAnswerRecognized(NSString* text, NSString* refId, NSSet* onlyPlugins, void (^done)(BOOL))
{
    if (!sQueue) {
        if (done) {
            done(NO);
        }

        return;
    }

    text = [[text copy] autorelease];
    refId = [[refId copy] autorelease];
    done = [[done copy] autorelease];
    dispatch_async(sQueue, ^{
        @autoreleasepool {
            BOOL answered = NO;
            AXServerRequestOpened(refId);
            @try {
                answered = AXInjectAnswerRecognized(text, refId, onlyPlugins);
            } @catch (NSException* exception) {
                AX_LOG(@"answering the server's text threw: %@", exception.reason);
            }
            if (!answered) {
                AXServerRequestClosed(refId);
            }

            if (done) {
                done(answered);
            }
        }
    });
}

void AXServerReceive(id aceObject)
{
    if (!aceObject || !sQueue) {
        return;
    }

    dispatch_async(sQueue, ^{
        @autoreleasepool {
            @try {
                AXServerHandle(aceObject);
            } @catch (NSException* exception) {
                AX_LOG(@"handling %@ threw: %@", NSStringFromClass([aceObject class]), exception.reason);
            }
        }
    });
}
