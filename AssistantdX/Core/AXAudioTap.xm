#import <Foundation/Foundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <substrate.h>
#import <pthread.h>

#import "AXSphinx.h"
#import "AXInject.h"
#import "AXAceSynth.h"
#import "AXConfig.h"
#import "../Plugin/AXPluginLoader.h"

#define AX_LOG(...) NSLog(@"[AX/Tap] " __VA_ARGS__)
#define AX_MAX_QUEUES 4

typedef struct {
    AudioQueueRef           aq;
    AudioQueueInputCallback callback;
    void *                  userData;
} AXQueueEntry;

static AXQueueEntry      sQueues[AX_MAX_QUEUES];
static pthread_mutex_t   sQueueLock = PTHREAD_MUTEX_INITIALIZER;

static void AXRegisterQueue(AudioQueueRef aq,
                            AudioQueueInputCallback cb,
                            void *ud) {
    pthread_mutex_lock(&sQueueLock);
    for (int i = 0; i < AX_MAX_QUEUES; i++) {
        if (sQueues[i].aq == NULL || sQueues[i].aq == aq) {
            sQueues[i].aq       = aq;
            sQueues[i].callback = cb;
            sQueues[i].userData = ud;
            pthread_mutex_unlock(&sQueueLock);
            return;
        }
    }
    pthread_mutex_unlock(&sQueueLock);
    AX_LOG(@"queue registry full, dropping aq=%p", aq);
}

static AudioQueueInputCallback AXLookupCallback(AudioQueueRef aq) {
    pthread_mutex_lock(&sQueueLock);
    for (int i = 0; i < AX_MAX_QUEUES; i++) {
        if (sQueues[i].aq == aq) {
            AudioQueueInputCallback cb = sQueues[i].callback;
            pthread_mutex_unlock(&sQueueLock);
            return cb;
        }
    }
    pthread_mutex_unlock(&sQueueLock);
    return NULL;
}

static void AXForgetQueue(AudioQueueRef aq) {
    pthread_mutex_lock(&sQueueLock);
    for (int i = 0; i < AX_MAX_QUEUES; i++) {
        if (sQueues[i].aq == aq) {
            sQueues[i].aq       = NULL;
            sQueues[i].callback = NULL;
            sQueues[i].userData = NULL;
            break;
        }
    }
    pthread_mutex_unlock(&sQueueLock);
}

static void AXTappingInputCallback(void *userData,
                                   AudioQueueRef aq,
                                   AudioQueueBufferRef buf,
                                   const AudioTimeStamp *ts,
                                   UInt32 npd,
                                   const AudioStreamPacketDescription *pds) {
    @autoreleasepool {
        if (buf && buf->mAudioData && buf->mAudioDataByteSize > 0) {
            [[AXSphinx sharedInstance]
                processSamples:(const int16_t *)buf->mAudioData
                         count:buf->mAudioDataByteSize / 2];
        }

        AudioQueueInputCallback orig = AXLookupCallback(aq);
        if (orig) {
            orig(userData, aq, buf, ts, npd, pds);
        }
    }
}

static OSStatus (*orig_AudioQueueNewInput)(
    const AudioStreamBasicDescription *inFormat,
    AudioQueueInputCallback            inCallback,
    void *                             inUserData,
    CFRunLoopRef                       inLoop,
    CFStringRef                        inMode,
    UInt32                             inFlags,
    AudioQueueRef *                    outAQ) = NULL;

static OSStatus replacement_AudioQueueNewInput(
    const AudioStreamBasicDescription *inFormat,
    AudioQueueInputCallback            inCallback,
    void *                             inUserData,
    CFRunLoopRef                       inLoop,
    CFStringRef                        inMode,
    UInt32                             inFlags,
    AudioQueueRef *                    outAQ) {

    AX_LOG(@"AudioQueueNewInput rate=%.0f channels=%u fmt=0x%08x callback=%p",
           inFormat ? inFormat->mSampleRate : 0.0,
           inFormat ? (unsigned)inFormat->mChannelsPerFrame : 0,
           inFormat ? (unsigned)inFormat->mFormatID : 0,
           inCallback);

    OSStatus result = orig_AudioQueueNewInput(inFormat,
                                              AXTappingInputCallback,
                                              inUserData,
                                              inLoop, inMode, inFlags,
                                              outAQ);

    if (result == noErr && outAQ && *outAQ) {
        AXRegisterQueue(*outAQ, inCallback, inUserData);
        AX_LOG(@"substituted: aq=%p orig=%p", *outAQ, inCallback);
    } else {
        AX_LOG(@"AudioQueueNewInput failed: %d (no substitution)", (int)result);
    }
    return result;
}

static OSStatus (*orig_AudioQueueDispose)(AudioQueueRef aq,
                                          Boolean immediate) = NULL;

static OSStatus replacement_AudioQueueDispose(AudioQueueRef aq,
                                              Boolean immediate) {
    AXForgetQueue(aq);
    return orig_AudioQueueDispose(aq, immediate);
}

%group AssistantdAudioTap

%hook ADSpeechManager

- (void)voiceControllerDidStartRecording:(id)vc successfully:(BOOL)success {
    @autoreleasepool {
        if (success) {
            if (kAXOfflineMode) {
                AXInjectBeginOfflineSession();
            }
            [[AXSphinx sharedInstance] startUtterance];
        }
    }
    %orig;
}

- (void)voiceControllerDidStopRecording:(id)vc forReason:(int)reason {
    @autoreleasepool {
        AXSphinx *sphinx = [AXSphinx sharedInstance];
        NSString *hyp = [sphinx endUtterance];

        if (kAXOfflineMode) {
            if (hyp.length > 0) {
                AXInjectArmOfflineDelivery(hyp);
            } else if (sphinx.deferredDecodeInFlight) {
                AX_LOG(@"deferred decode in flight; spinner will show via natural %%orig");
            } else {
                NSError *err = [NSError errorWithDomain:@"SiriSpeechErrorDomain"
                                                  code:0
                                              userInfo:@{
                    NSLocalizedDescriptionKey: @"No speech recognized"
                }];
                @try {
                    [self performSelector:@selector(_setRecordingError:)
                               withObject:err];
                    AX_LOG(@"set ADSpeechManager._recordingError; natural failure pipeline will fire");
                } @catch (NSException *e) {
                    AX_LOG(@"_setRecordingError: threw: %@", e.reason);
                }
            }
        } else if (hyp.length > 0) {
            AXInjectStorePendingHypothesis(hyp);
        }
    }
    %orig;
}

%end

%end

%ctor {
    @autoreleasepool {
        MSHookFunction((void *)AudioQueueNewInput,
                       (void *)replacement_AudioQueueNewInput,
                       (void **)&orig_AudioQueueNewInput);
        MSHookFunction((void *)AudioQueueDispose,
                       (void *)replacement_AudioQueueDispose,
                       (void **)&orig_AudioQueueDispose);

        %init(AssistantdAudioTap);
        AXInjectInstall();

        if (kAXOfflineMode) {
            [[AXSphinx sharedInstance] setDeferredDecodeHandler:^(NSString *hyp) {
                if (hyp.length > 0) {
                    AXInjectDeliverOffline(hyp);
                    return;
                }

                NSString *refId = AXInjectCurrentSpeechRefId();
                if (!refId) {
                    AX_LOG(@"deferred handler: no refId; cannot dismiss spinner");
                    return;
                }
                AXSphinxLoadOutcome outcome =
                    [[AXSphinx sharedInstance] lastLoadOutcome];
                NSString *msg;
                if (outcome == AXSphinxLoadOutcomeFailedFilesMissing ||
                    outcome == AXSphinxLoadOutcomeFailedInitError) {
                    msg = @"There's a problem with the Assistant-X "
                          @"installation. Please reinstall the tweak.";
                    AX_LOG(@"deferred handler: load failed (outcome=%ld); "
                           @"injecting installation-error utterance",
                           (long)outcome);
                } else {
                    msg = @"Sorry, I didn't catch that.";
                }
                id addViews = AXSynthAddViewsWithUtterance(msg, refId);
                if (addViews) AXInjectAceObject(addViews);
                id rc = AXSynthRequestCompleted(refId);
                if (rc) AXInjectAceObject(rc);
            }];

            dispatch_async(dispatch_get_global_queue(
                DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                AXPluginLoaderLoadAll();
                [[AXSphinx sharedInstance] ensureLoaded];
            });
        } else {
            AXPluginLoaderLoadAll();
        }

        AX_LOG(@"audio tap initialized in assistantd");
    }
}
