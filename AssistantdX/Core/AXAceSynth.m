#import "AXAceSynth.h"
#import "AXInject.h"
#import "AXResponseBuilder.h"
#import <objc/message.h>

#define AX_LOG(...) NSLog(@"[AX/Synth] " __VA_ARGS__)

Class AXAceClass(const char *className) {
    if (!className) return Nil;
    Class C = objc_getClass(className);
    if (!C) {
        AX_LOG(@"class not reachable: %s", className);
    }
    return C;
}

id AXAceMakeObject(const char *className, SEL factorySelector) {
    Class C = AXAceClass(className);
    if (!C) return nil;
    if (factorySelector && [C respondsToSelector:factorySelector]) {
        return [C performSelector:factorySelector];
    }
    return [[[C alloc] init] autorelease];
}

id AXSynthSpeechRecognized(NSString *text, NSString *refId) {
    if (text.length == 0) return nil;

    Class TokenC  = AXAceClass("SASToken");
    Class IntC    = AXAceClass("SASInterpretation");
    Class PhraseC = AXAceClass("SASPhrase");
    Class RecogC  = AXAceClass("SASRecognition");
    Class ObjC    = AXAceClass("SASSpeechRecognized");
    if (!TokenC || !IntC || !PhraseC || !RecogC || !ObjC) return nil;

    NSArray *words = [text componentsSeparatedByCharactersInSet:
                            [NSCharacterSet whitespaceCharacterSet]];
    NSMutableArray *tokens = [NSMutableArray array];
    BOOL first = YES;
    for (NSString *word in words) {
        if (word.length == 0) continue;
        id tok = [[[TokenC alloc] init] autorelease];
        @try {
            [tok setValue:word forKey:@"text"];
            [tok setValue:@(first) forKey:@"removeSpaceBefore"];
            [tok setValue:@NO forKey:@"removeSpaceAfter"];
            [tok setValue:@(100) forKey:@"confidenceScore"];
            [tok setValue:@(0) forKey:@"startTime"];
            [tok setValue:@(0) forKey:@"endTime"];
        } @catch (NSException *e) {
            AX_LOG(@"SASToken KVC failed: %@", e.reason);
            return nil;
        }
        [tokens addObject:tok];
        first = NO;
    }
    if (tokens.count == 0) return nil;

    id interp = [[[IntC alloc] init] autorelease];
    @try {
        [interp setValue:tokens forKey:@"tokens"];
    } @catch (NSException *e) {
        AX_LOG(@"SASInterpretation KVC failed: %@", e.reason);
        return nil;
    }

    id phrase = [[[PhraseC alloc] init] autorelease];
    @try {
        [phrase setValue:@[interp] forKey:@"interpretations"];
        [phrase setValue:@NO forKey:@"lowConfidence"];
    } @catch (NSException *e) {
        AX_LOG(@"SASPhrase KVC failed: %@", e.reason);
        return nil;
    }

    id recog = [[[RecogC alloc] init] autorelease];
    @try {
        [recog setValue:@[phrase] forKey:@"phrases"];
    } @catch (NSException *e) {
        AX_LOG(@"SASRecognition KVC failed: %@", e.reason);
        return nil;
    }

    id obj = [[[ObjC alloc] init] autorelease];
    @try {
        if (refId) [obj setValue:refId forKey:@"refId"];
        [obj setValue:recog forKey:@"recognition"];
    } @catch (NSException *e) {
        AX_LOG(@"SASSpeechRecognized KVC failed: %@", e.reason);
        return nil;
    }

    AX_LOG(@"built SASSpeechRecognized refId=%@ text=\"%@\"", refId, text);
    return obj;
}

void AXMarkRequestOutstanding(NSString *refId) {
    if (refId.length == 0) return;

    Class CC = AXAceClass("ADCommandCenter");
    if (!CC) return;

    id cc = nil;
    @try {
        cc = [CC performSelector:@selector(sharedCommandCenter)];
    } @catch (NSException *e) {
        AX_LOG(@"AXMarkRequestOutstanding sharedCommandCenter threw: %@", e.reason);
        return;
    }
    if (!cc || ![cc respondsToSelector:@selector(_addOutstandingRequestId:)]) {
        AX_LOG(@"_addOutstandingRequestId: not reachable");
        return;
    }

    @try {
        ((void (*)(id, SEL, id))objc_msgSend)(
            cc, @selector(_addOutstandingRequestId:), refId);
        AX_LOG(@"marked refId outstanding: %@", refId);
    } @catch (NSException *e) {
        AX_LOG(@"_addOutstandingRequestId: threw: %@", e.reason);
    }
}

BOOL AXInjectAceObject(id aceObject) {
    if (!aceObject) return NO;

    Class CC = AXAceClass("ADCommandCenter");
    if (!CC) return NO;
    id cc = nil;
    @try {
        cc = [CC performSelector:@selector(sharedCommandCenter)];
    } @catch (NSException *e) {
        AX_LOG(@"sharedCommandCenter threw: %@", e.reason);
        return NO;
    }
    if (!cc) {
        AX_LOG(@"sharedCommandCenter returned nil");
        return NO;
    }

    id session = nil;
    @try {
        session = [cc valueForKey:@"_session"];
    } @catch (NSException *e) {
        AX_LOG(@"_session ivar access threw: %@", e.reason);
        return NO;
    }
    if (!session) {
        AX_LOG(@"current session is nil; daemon not in a session");
        return NO;
    }

    // aceConnection:didReceiveAceObject: silently returns unless the
    // connection arg equals the session's stored connection ivar (offset
    // +24). No public accessor: try the known ivar name, else match +24.
    Class sessionClass = [session class];
    id connection = nil;
    Ivar iv = class_getInstanceVariable(sessionClass, "_serverConnection");
    if (iv) {
        connection = object_getIvar(session, iv);
    } else {
        unsigned int count = 0;
        Ivar *ivars = class_copyIvarList(sessionClass, &count);
        for (unsigned int i = 0; i < count; i++) {
            if (ivar_getOffset(ivars[i]) == 24) {
                connection = object_getIvar(session, ivars[i]);
                AX_LOG(@"resolved connection ivar by offset: name=%s",
                       ivar_getName(ivars[i]));
                break;
            }
        }
        if (ivars) free(ivars);
    }
    if (!connection) {
        AX_LOG(@"session connection ivar not found or nil; cannot inject");
        return NO;
    }

    SEL sel = @selector(aceConnection:didReceiveAceObject:);
    if (![session respondsToSelector:sel]) {
        AX_LOG(@"session doesn't respond to aceConnection:didReceiveAceObject:");
        return NO;
    }

    AX_LOG(@"injecting %@ via ADSession ingress (connection=%p)",
           NSStringFromClass([aceObject class]), connection);

    id heldObj        = [aceObject retain];
    id heldSession    = [session retain];
    id heldConnection = [connection retain];
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            ((void (*)(id, SEL, id, id))objc_msgSend)(
                heldSession, sel, heldConnection, heldObj);
        } @catch (NSException *e) {
            NSLog(@"[AX/Synth] aceConnection:didReceiveAceObject: threw: %@", e.reason);
        }
        [heldObj release];
        [heldSession release];
        [heldConnection release];
    });
    return YES;
}

id AXSynthAddViewsWithUtterance(NSString *text, NSString *refId) {
    if (text.length == 0) return nil;

    id utterance = [AXResponseBuilder buildUtteranceWithText:text
                                                   speakable:text
                                                  identifier:nil];
    if (!utterance) {
        AX_LOG(@"buildUtteranceWithText returned nil for \"%@\"", text);
        return nil;
    }

    id addViews = [AXResponseBuilder buildAddViewsCommandWithViews:@[ utterance ]
                                                              refId:refId
                                                        scrollToTop:NO];
    if (!addViews) {
        AX_LOG(@"buildAddViewsCommandWithViews returned nil");
        return nil;
    }

    AX_LOG(@"built SAUIAddViews refId=%@ text=\"%@\"", refId, text);
    return addViews;
}

id AXSynthRequestCompleted(NSString *refId) {
    id obj = AXAceMakeObject("SARequestCompleted", NULL);
    if (!obj) return nil;
    @try {
        if (refId) [obj setValue:refId forKey:@"refId"];
    } @catch (NSException *e) {
        AX_LOG(@"SARequestCompleted KVC failed: %@", e.reason);
        return nil;
    }
    AX_LOG(@"built SARequestCompleted refId=%@", refId);
    return obj;
}

id AXSynthResultCallback(NSInteger code, NSArray *commands) {
    id cb = AXAceMakeObject("SAResultCallback",
                            @selector(resultCallback));
    if (!cb) return nil;
    @try {
        [cb setValue:@(code)                forKey:@"code"];
        [cb setValue:(commands ?: @[])      forKey:@"commands"];
    } @catch (NSException *e) {
        AX_LOG(@"SAResultCallback KVC failed: %@", e.reason);
        return nil;
    }
    return cb;
}

id AXSynthRequestCompletedWithCallbacks(NSString *refId,
                                         NSArray *callbacks)
{
    id rc = AXSynthRequestCompleted(refId);
    if (!rc) return nil;
    if (callbacks.count > 0) {
        @try {
            [rc setValue:callbacks forKey:@"callbacks"];
        } @catch (NSException *e) {
            AX_LOG(@"SARequestCompleted setCallbacks: failed: %@",
                   e.reason);
            return nil;
        }
        AX_LOG(@"built SARequestCompleted refId=%@ with %lu callback(s)",
               refId, (unsigned long)callbacks.count);
    }
    return rc;
}

id AXSynthCloseAssistant(NSString *refId) {
    id obj = AXAceMakeObject("SAUICloseAssistant", @selector(closeAssistant));
    if (!obj) return nil;
    @try {
        if (refId) [obj setValue:refId forKey:@"refId"];
    } @catch (NSException *e) {
        AX_LOG(@"SAUICloseAssistant KVC failed: %@", e.reason);
        return nil;
    }
    AX_LOG(@"built SAUICloseAssistant refId=%@", refId);
    return obj;
}

id AXSynthConfirmationResponse(NSString *spokenQuestion,
                                NSString *confirmText,
                                NSString *denyText,
                                NSArray *confirmCommands,
                                NSArray *denyCommands,
                                NSString *refId)
{
    if (spokenQuestion.length == 0) return nil;

    // listenAfterSpeaking (on the utterance's SAAceView base) tells
    // SpringBoard to reopen the mic after TTS -- enables a verbal yes/no.
    id utterance = [AXResponseBuilder buildUtteranceWithText:spokenQuestion
                                                   speakable:spokenQuestion
                                                  identifier:nil];
    if (!utterance) {
        AX_LOG(@"confirmation: buildUtterance returned nil");
        return nil;
    }
    @try {
        [utterance setValue:@YES forKey:@"listenAfterSpeaking"];
    } @catch (NSException *e) {
        AX_LOG(@"listenAfterSpeaking KVC failed: %@", e.reason);
    }

    id confirmView = AXAceMakeObject("SAUIConfirmationView",
                                     @selector(confirmationView));
    if (!confirmView) {
        AX_LOG(@"SAUIConfirmationView not reachable; cannot build confirmation");
        return nil;
    }
    @try {
        [confirmView setValue:(confirmText ?: @"Yes") forKey:@"confirmText"];
        [confirmView setValue:(denyText    ?: @"No")  forKey:@"denyText"];
        [confirmView setValue:(confirmCommands ?: @[]) forKey:@"confirmCommands"];
        [confirmView setValue:(denyCommands    ?: @[]) forKey:@"denyCommands"];
    } @catch (NSException *e) {
        AX_LOG(@"SAUIConfirmationView KVC failed: %@", e.reason);
        return nil;
    }

    id addViews = [AXResponseBuilder buildAddViewsCommandWithViews:
                                          @[ utterance, confirmView ]
                                                              refId:refId
                                                        scrollToTop:NO];
    if (!addViews) {
        AX_LOG(@"confirmation: buildAddViewsCommand returned nil");
        return nil;
    }

    AXInjectArmConfirmation(confirmCommands, denyCommands, refId);

    AX_LOG(@"built confirmation: \"%@\" (confirm=\"%@\" %lu cmds / deny=\"%@\" %lu cmds)",
           spokenQuestion,
           confirmText, (unsigned long)confirmCommands.count,
           denyText,    (unsigned long)denyCommands.count);
    return addViews;
}
