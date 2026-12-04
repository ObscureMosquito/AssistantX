#import "AXAceSynth.h"
#import "AXLog.h"
#import "AXInject.h"
#import "AXServer.h"
#import "AXResponseBuilder.h"
#import "AXDisambiguation.h"
#import "AXPlatform.h"
#import <objc/message.h>
#import <objc/runtime.h>

#define AX_LOG(...) AXLogWrite(@"[AX/Synth] " __VA_ARGS__)

Class AXAceClass(const char* className)
{
    if (!className) {
        return Nil;
    }

    Class C = objc_getClass(className);
    if (!C) {
        AX_LOG(@"class not reachable: %s", className);
    }

    return C;
}

id AXAceMakeObject(const char* className, SEL factorySelector)
{
    Class C = AXAceClass(className);
    if (!C) {
        return nil;
    }

    if (factorySelector && [C respondsToSelector:factorySelector]) {
        return [C performSelector:factorySelector];
    }

    return [[[C alloc] init] autorelease];
}

// only iOS 7 SiriViewService aborts on objects without an aceId
static void AXStampAceId(id obj)
{
    if ([obj respondsToSelector:@selector(setAceId:)]) {
        @try {
            [obj performSelector:@selector(setAceId:) withObject:[AXResponseBuilder generateAceId]];
        } @catch (NSException* e) {
            AX_LOG(@"setAceId: threw: %@", e.reason);
        }
    }
}

id AXSynthSpeechRecognized(NSString* text, NSString* refId)
{
    if (text.length == 0) {
        return nil;
    }

    Class TokenC = AXAceClass("SASToken");
    Class IntC = AXAceClass("SASInterpretation");
    Class PhraseC = AXAceClass("SASPhrase");
    Class RecogC = AXAceClass("SASRecognition");
    Class ObjC = AXAceClass("SASSpeechRecognized");
    if (!TokenC || !IntC || !PhraseC || !RecogC || !ObjC) {
        return nil;
    }

    NSArray* words = [text componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSMutableArray* tokens = [NSMutableArray array];
    BOOL first = YES;
    for (NSString* word in words) {
        if (word.length == 0) {
            continue;
        }

        id tok = [[[TokenC alloc] init] autorelease];
        @try {
            [tok setValue:word forKey:@"text"];
            [tok setValue:@(first) forKey:@"removeSpaceBefore"];
            [tok setValue:@NO forKey:@"removeSpaceAfter"];
            [tok setValue:@(100) forKey:@"confidenceScore"];
            [tok setValue:@(0) forKey:@"startTime"];
            [tok setValue:@(0) forKey:@"endTime"];
        } @catch (NSException* e) {
            AX_LOG(@"SASToken KVC failed: %@", e.reason);
            return nil;
        }
        [tokens addObject:tok];
        first = NO;
    }
    if (tokens.count == 0) {
        return nil;
    }

    id interp = [[[IntC alloc] init] autorelease];
    @try {
        [interp setValue:tokens forKey:@"tokens"];
    } @catch (NSException* e) {
        AX_LOG(@"SASInterpretation KVC failed: %@", e.reason);
        return nil;
    }

    id phrase = [[[PhraseC alloc] init] autorelease];
    @try {
        [phrase setValue:@[ interp ] forKey:@"interpretations"];
        [phrase setValue:@NO forKey:@"lowConfidence"];
    } @catch (NSException* e) {
        AX_LOG(@"SASPhrase KVC failed: %@", e.reason);
        return nil;
    }

    id recog = [[[RecogC alloc] init] autorelease];
    @try {
        [recog setValue:@[ phrase ] forKey:@"phrases"];
    } @catch (NSException* e) {
        AX_LOG(@"SASRecognition KVC failed: %@", e.reason);
        return nil;
    }

    id obj = [[[ObjC alloc] init] autorelease];
    @try {
        if (refId) {
            [obj setValue:refId forKey:@"refId"];
        }

        [obj setValue:recog forKey:@"recognition"];
    } @catch (NSException* e) {
        AX_LOG(@"SASSpeechRecognized KVC failed: %@", e.reason);
        return nil;
    }

    if ([obj respondsToSelector:@selector(setSessionId:)]) {
        @try {
            [obj setValue:(refId ?: [AXResponseBuilder generateAceId]) forKey:@"sessionId"];
        } @catch (NSException* e) {
            AX_LOG(@"SASSpeechRecognized setSessionId: failed: %@", e.reason);
        }
    }

    for (id tok in tokens) {
        AXStampAceId(tok);
    }
    AXStampAceId(interp);
    AXStampAceId(phrase);
    AXStampAceId(recog);
    AXStampAceId(obj);

    AX_LOG(@"built SASSpeechRecognized refId=%@ text=\"%@\"", refId, text);
    return obj;
}

BOOL AXInjectAceObject(id aceObject)
{
    return aceObject ? AXServerSend(aceObject) : NO;
}

id AXSynthAddViewsWithUtterance(NSString* text, NSString* refId)
{
    return AXSynthAddViewsWithSpokenUtterance(text, text, refId);
}

static char kAXAfterSpeakingKey;

void AXSynthSetAfterSpeaking(id addViews, AXAfterSpeaking after)
{
    if (!addViews) {
        return;
    }

    objc_setAssociatedObject(addViews, &kAXAfterSpeakingKey, after ? [NSNumber numberWithUnsignedInteger:after] : nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

AXAfterSpeaking AXSynthAfterSpeaking(id addViews)
{
    if (!addViews) {
        return AXAfterSpeakingNothing;
    }

    return [objc_getAssociatedObject(addViews, &kAXAfterSpeakingKey) unsignedIntegerValue];
}

id AXSynthAddViewsWithSpokenUtterance(NSString* text, NSString* spoken, NSString* refId)
{
    if (text.length == 0) {
        return nil;
    }

    id utterance = [AXResponseBuilder buildUtteranceWithText:text speakable:spoken.length ? spoken : text
                                                  identifier:nil];
    if (!utterance) {
        AX_LOG(@"buildUtteranceWithText returned nil for \"%@\"", text);
        return nil;
    }

    id addViews = [AXResponseBuilder buildAddViewsCommandWithViews:@[ utterance ] refId:refId scrollToTop:NO];
    if (!addViews) {
        AX_LOG(@"buildAddViewsCommandWithViews returned nil");
        return nil;
    }

    AX_LOG(@"built SAUIAddViews refId=%@ text=\"%@\"", refId, text);
    return addViews;
}

id AXSynthRequestCompleted(NSString* refId)
{
    id obj = AXAceMakeObject("SARequestCompleted", NULL);
    if (!obj) {
        return nil;
    }

    @try {
        if (refId) {
            [obj setValue:refId forKey:@"refId"];
        }
    } @catch (NSException* e) {
        AX_LOG(@"SARequestCompleted KVC failed: %@", e.reason);
        return nil;
    }
    AXStampAceId(obj);
    AX_LOG(@"built SARequestCompleted refId=%@", refId);
    return obj;
}

id AXSynthResultCallback(NSInteger code, NSArray* commands)
{
    id cb = AXAceMakeObject("SAResultCallback", @selector(resultCallback));
    if (!cb) {
        return nil;
    }

    @try {
        [cb setValue:@(code) forKey:@"code"];
        [cb setValue:(commands ?: @[]) forKey:@"commands"];
    } @catch (NSException* e) {
        AX_LOG(@"SAResultCallback KVC failed: %@", e.reason);
        return nil;
    }
    return cb;
}

id AXSynthRequestCompletedWithCallbacks(NSString* refId, NSArray* callbacks)
{
    id rc = AXSynthRequestCompleted(refId);
    if (!rc) {
        return nil;
    }

    if (callbacks.count > 0) {
        @try {
            [rc setValue:callbacks forKey:@"callbacks"];
        } @catch (NSException* e) {
            AX_LOG(@"SARequestCompleted setCallbacks: failed: %@", e.reason);
            return nil;
        }
        AX_LOG(@"built SARequestCompleted refId=%@ with %lu callback(s)", refId, (unsigned long)callbacks.count);
    }

    return rc;
}

id AXSynthCloseAssistant(NSString* refId)
{
    id obj = AXAceMakeObject("SAUICloseAssistant", @selector(closeAssistant));
    if (!obj) {
        return nil;
    }

    @try {
        if (refId) {
            [obj setValue:refId forKey:@"refId"];
        }
    } @catch (NSException* e) {
        AX_LOG(@"SAUICloseAssistant KVC failed: %@", e.reason);
        return nil;
    }
    AX_LOG(@"built SAUICloseAssistant refId=%@", refId);
    return obj;
}

NSArray* AXSynthSendStartRequest(NSString* utterance)
{
    if (utterance.length == 0) {
        return nil;
    }

    id startRequest = [AXResponseBuilder createSAObject:@"SAStartRequest"];
    id sendCommands = [AXResponseBuilder createSAObject:@"SASendCommands"];
    if (!startRequest || !sendCommands) {
        return nil;
    }

    @try {
        [startRequest setValue:utterance forKey:@"utterance"];
        [startRequest setValue:@NO forKey:@"handsFree"];
        [sendCommands setValue:@[ startRequest ] forKey:@"commands"];
    } @catch (NSException* e) {
        AX_LOG(@"SASendCommands KVC failed: %@", e.reason);
        return nil;
    }
    return @[ sendCommands ];
}

id AXSynthConfirmationResponse(NSString* spokenQuestion, NSString* confirmText, NSString* denyText,
                               NSArray* confirmCommands, NSArray* denyCommands, NSString* refId)
{
    if (spokenQuestion.length == 0) {
        return nil;
    }

    id utterance = [AXResponseBuilder buildUtteranceWithText:spokenQuestion speakable:spokenQuestion identifier:nil];
    if (!utterance) {
        AX_LOG(@"confirmation: buildUtterance returned nil");
        return nil;
    }

    @try {
        [utterance setValue:@YES forKey:@"listenAfterSpeaking"];
    } @catch (NSException* e) {
        AX_LOG(@"listenAfterSpeaking KVC failed: %@", e.reason);
    }

    id confirmView = AXAceMakeObject("SAUIConfirmationView", @selector(confirmationView));
    if (!confirmView) {
        AX_LOG(@"SAUIConfirmationView unavailable, confirmation not built");
        return nil;
    }

    NSString* yesText = confirmText ?: @"Yes";
    NSString* noText = denyText ?: @"No";
    NSArray* yesButton = AXSynthSendStartRequest(yesText);
    NSArray* noButton = AXSynthSendStartRequest(noText);
    if (!yesButton || !noButton) {
        AX_LOG(@"confirmation buttons could not be built");
        return nil;
    }

    @try {
        [confirmView setValue:yesText forKey:@"confirmText"];
        [confirmView setValue:noText forKey:@"denyText"];
        [confirmView setValue:yesButton forKey:@"confirmCommands"];
        [confirmView setValue:noButton forKey:@"denyCommands"];
    } @catch (NSException* e) {
        AX_LOG(@"SAUIConfirmationView KVC failed: %@", e.reason);
        return nil;
    }

    id addViews = [AXResponseBuilder buildAddViewsCommandWithViews:@[ utterance, confirmView ] refId:refId
                                                       scrollToTop:NO];
    if (!addViews) {
        AX_LOG(@"confirmation: buildAddViewsCommand returned nil");
        return nil;
    }

    AXInjectArmConfirmation(confirmCommands, denyCommands, yesText, noText, refId, addViews);

    AX_LOG(@"built confirmation: \"%@\" (confirm=\"%@\" %lu cmds / deny=\"%@\" %lu cmds)", spokenQuestion, confirmText,
           (unsigned long)confirmCommands.count, denyText, (unsigned long)denyCommands.count);
    return addViews;
}

@interface NSObject (AXAceNames)
- (id)propertyForKey:(NSString*)key;
@end

id AXAceValue(id object, NSString* key)
{
    if (!object || key.length == 0) {
        return nil;
    }

    if ([object isKindOfClass:[NSDictionary class]]) {
        NSDictionary* properties = object[@"properties"];
        return [properties isKindOfClass:[NSDictionary class]] ? properties[key] : object[key];
    }

    @try {
        if ([object respondsToSelector:@selector(propertyForKey:)]) {
            return [object propertyForKey:key];
        }

        return [object valueForKey:key];
    } @catch (NSException* e) {
        return nil;
    }
}

static NSString* AXAceLookupClass(NSString* group, NSString* name)
{
    static id context = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class contextClass = objc_getClass("BasicAceContext");
        context = [[contextClass alloc] init];
    });
    SEL lookup = @selector(classWithClassName:group:);
    if (![context respondsToSelector:lookup]) {
        return nil;
    }

    @try {
        Class cls = ((Class (*)(id, SEL, NSString*, NSString*))objc_msgSend)(context, lookup, name, group);
        return cls ? NSStringFromClass(cls) : nil;
    } @catch (NSException* e) {
        return nil;
    }
}

NSString* AXAceClassName(id object)
{
    if (!object) {
        return nil;
    }

    if ([object isKindOfClass:[NSDictionary class]]) {
        NSString* name = object[@"class"] ?: object[@"$class"];
        NSString* group = object[@"group"] ?: object[@"$group"];
        if (![name isKindOfClass:[NSString class]] || ![group isKindOfClass:[NSString class]]) {
            return nil;
        }

        return AXAceLookupClass(group, name);
    }

    return NSStringFromClass([object class]);
}

id AXSynthButton(NSString* text, NSArray* commands)
{
    if (text.length == 0 || commands.count == 0) {
        return nil;
    }

    id button = [AXResponseBuilder createSAObject:@"SAUIButton"];
    @try {
        [button setValue:text forKey:@"text"];
        [button setValue:commands forKey:@"commands"];
    } @catch (NSException* e) {
        AX_LOG(@"SAUIButton KVC failed: %@", e.reason);
        return nil;
    }
    return button;
}

static NSArray* AXSynthSnippetAnswer(NSString* interactionClass, NSString* promptRefId, NSString* utterance)
{
    NSArray* request = AXSynthSendStartRequest(utterance);
    if (!request) {
        return nil;
    }

    id interaction = [AXResponseBuilder createSAObject:interactionClass];
    if (!interaction || promptRefId.length == 0) {
        return request;
    }

    id send = request[0];
    @try {
        [interaction setValue:promptRefId forKey:@"requestId"];
        NSArray* commands = [send valueForKey:@"commands"];
        [send setValue:[@[ interaction ] arrayByAddingObjectsFromArray:commands] forKey:@"commands"];
    } @catch (NSException* e) {
        AX_LOG(@"%@ KVC failed: %@", interactionClass, e.reason);
    }
    return request;
}

id AXSynthSnippetConfirmation(NSString* spokenQuestion, id snippet, NSString* confirmText, NSString* denyText,
                              NSArray* confirmCommands, NSArray* denyCommands, BOOL destructive, NSString* refId)
{
    if (spokenQuestion.length == 0 || !snippet) {
        return nil;
    }

    id utterance = [AXResponseBuilder buildUtteranceWithText:spokenQuestion speakable:spokenQuestion identifier:nil];
    id options = [AXResponseBuilder createSAObject:@"SAUIConfirmationOptions"];
    if (!utterance || !options) {
        return nil;
    }

    NSString* yesText = confirmText ?: @"Yes";
    NSString* noText = denyText ?: @"No";
    NSArray* yes = AXSynthSnippetAnswer(@"SAUIConfirmSnippet", refId, yesText);
    NSArray* no = AXSynthSnippetAnswer(@"SAUICancelSnippet", refId, noText);
    if (!yes || !no) {
        return nil;
    }

    @try {
        [utterance setValue:@YES forKey:@"listenAfterSpeaking"];
        if (AXPlatformIsBefore(6, 0, 0)) {
            [options setValue:yesText forKey:@"submitLabel"];
            [options setValue:noText forKey:@"cancelLabel"];
            [options setValue:yes forKey:@"submitCommands"];
            [options setValue:no forKey:@"cancelCommands"];
        } else {
            [options setValue:yesText forKey:@"confirmText"];
            [options setValue:noText forKey:@"denyText"];
            [options setValue:yes forKey:@"confirmCommands"];
            [options setValue:no forKey:@"denyCommands"];
        }

        [options setValue:destructive ? @"Confirm" : @"Deny" forKey:@"cancelTrigger"];
        [snippet setValue:options forKey:@"confirmationOptions"];
    } @catch (NSException* e) {
        AX_LOG(@"snippet confirmation KVC failed: %@", e.reason);
        return nil;
    }

    id addViews = [AXResponseBuilder buildAddViewsCommandWithViews:@[ utterance, snippet ] refId:refId scrollToTop:NO];
    if (!addViews) {
        return nil;
    }

    @try {
        [addViews setValue:@"Confirmation" forKey:@"dialogPhase"];
    } @catch (NSException* e) {
    }

    AXInjectArmConfirmation(confirmCommands, denyCommands, yesText, noText, refId, addViews);
    AX_LOG(@"built snippet confirmation: \"%@\" (\"%@\" / \"%@\")", spokenQuestion, yesText, noText);
    return addViews;
}

static id AXSynthDisambiguationCommon(NSString* prompt, NSArray* titles, NSArray* resolutionTexts, NSArray* objects,
                                      NSString* refId)
{
    if (prompt.length == 0 || titles.count == 0 || titles.count != resolutionTexts.count ||
        (objects && titles.count != objects.count)) {
        AX_LOG(@"disambiguation: bad args (prompt=%lu titles=%lu res=%lu objects=%lu)", (unsigned long)prompt.length,
               (unsigned long)titles.count, (unsigned long)resolutionTexts.count, (unsigned long)objects.count);
        return nil;
    }

    id list = [AXResponseBuilder createSAObject:@"SAUIDisambiguationList"];
    if (!list) {
        AX_LOG(@"SAUIDisambiguationList not reachable");
        return nil;
    }

    @try {
        [list setValue:@"assistantXDisambiguation" forKey:@"disambiguationKey"];
        [list setValue:@"OK…" forKey:@"selectionResponse"];
        [list setValue:@", " forKey:@"speakableDelimiter"];
        [list setValue:@", or " forKey:@"speakableFinalDelimiter"];
        [list setValue:@"" forKey:@"speakableSuffix"];
        [list setValue:@"OK…" forKey:@"speakableSelectionResponse"];

        NSMutableArray* items = [NSMutableArray array];
        for (NSUInteger i = 0; i < titles.count; i++) {
            id item = [AXResponseBuilder createSAObject:@"SAUIListItem"];
            if (!item) {
                continue;
            }

            NSString* title = titles[i];
            [item setValue:title forKey:@"title"];
            [item setValue:title forKey:@"selectionText"];
            id representedObject = objects ? objects[i] : nil;
            if (representedObject && representedObject != [NSNull null]) {
                [item setValue:representedObject forKey:@"object"];
            }

            NSArray* pick = AXSynthSendStartRequest(resolutionTexts[i]);
            if (pick) {
                [item setValue:pick forKey:@"commands"];
            }

            [items addObject:item];
        }
        [list setValue:items forKey:@"items"];
    } @catch (NSException* e) {
        AX_LOG(@"SAUIDisambiguationList KVC failed: %@", e.reason);
        return nil;
    }

    id utterance = [AXResponseBuilder buildUtteranceWithText:prompt speakable:prompt identifier:nil];
    if (!utterance) {
        return nil;
    }

    @try {
        [utterance setValue:@YES forKey:@"listenAfterSpeaking"];
    } @catch (NSException* e) {
        AX_LOG(@"listenAfterSpeaking KVC failed: %@", e.reason);
    }

    id addViews = [AXResponseBuilder buildAddViewsCommandWithViews:@[ utterance, list ] refId:refId scrollToTop:NO];
    if (!addViews) {
        return nil;
    }

    @try {
        [addViews setValue:@"Clarification" forKey:@"dialogPhase"];
        [addViews setValue:@NO forKey:@"temporary"];
    } @catch (NSException* e) {
        AX_LOG(@"disambiguation dialogPhase KVC failed: %@", e.reason);
    }

    AXDisambiguationArm(titles, resolutionTexts);
    AX_LOG(@"built disambiguation: \"%@\" (%lu options)", prompt, (unsigned long)titles.count);
    return addViews;
}

id AXSynthDisambiguation(NSString* prompt, NSArray* titles, NSArray* resolutionTexts, NSString* refId)
{
    return AXSynthDisambiguationCommon(prompt, titles, resolutionTexts, nil, refId);
}

id AXSynthObjectDisambiguation(NSString* prompt, NSArray* titles, NSArray* resolutionTexts, NSArray* objects,
                               NSString* refId)
{
    return AXSynthDisambiguationCommon(prompt, titles, resolutionTexts, objects, refId);
}
