#import "AssistantXPluginSDK.h"
#import <unistd.h>
#import <dlfcn.h>

static const AXHostAPI* gAXHost = NULL;

void AXPluginSDKInit(const AXHostAPI* host)
{
    gAXHost = host;
}
const AXHostAPI* AXPluginHost(void)
{
    return gAXHost;
}

#define AX_HOST (gAXHost)
#define AX_FWD(field, ...)                                                                                             \
    do {                                                                                                               \
        if (AX_HOST && AX_HOST->field)                                                                                 \
            return AX_HOST->field(__VA_ARGS__);                                                                        \
    } while (0)

void AXRegisterIntent(id intent)
{
    if (gAXHost && gAXHost->registerIntent) {
        gAXHost->registerIntent(intent);
    }
}
#ifdef DEBUG
void AXPluginLog(const char* tag, NSString* message)
{
    if (gAXHost && gAXHost->logMessage) {
        gAXHost->logMessage(tag, message);
    }
}
void AXPluginLogf(const char* tag, NSString* format, ...)
{
    if (!gAXHost || !gAXHost->logMessage || !format) {
        return;
    }

    va_list args;
    va_start(args, format);
    NSString* message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    gAXHost->logMessage(tag, message);
    [message release];
}
#endif

Class AXAceClass(const char* className)
{
    if (gAXHost && gAXHost->aceClass) {
        return gAXHost->aceClass(className);
    }

    return Nil;
}
id AXAceMakeObject(const char* className, SEL factorySelector)
{
    AX_FWD(aceMakeObject, className, factorySelector);
    return nil;
}

id AXSynthSpeechRecognized(NSString* text, NSString* refId)
{
    AX_FWD(synthSpeechRecognized, text, refId);
    return nil;
}
id AXSynthAddViewsWithUtterance(NSString* text, NSString* refId)
{
    AX_FWD(synthAddViewsWithUtterance, text, refId);
    return nil;
}
id AXSynthRequestCompleted(NSString* refId)
{
    AX_FWD(synthRequestCompleted, refId);
    return nil;
}
id AXSynthCloseAssistant(NSString* refId)
{
    AX_FWD(synthCloseAssistant, refId);
    return nil;
}
id AXSynthResultCallback(NSInteger code, NSArray* commands)
{
    AX_FWD(synthResultCallback, code, commands);
    return nil;
}
id AXSynthRequestCompletedWithCallbacks(NSString* refId, NSArray* callbacks)
{
    AX_FWD(synthRequestCompletedWithCallbacks, refId, callbacks);
    return nil;
}
id AXSynthConfirmationResponse(NSString* spokenQuestion, NSString* confirmText, NSString* denyText,
                               NSArray* confirmCommands, NSArray* denyCommands, NSString* refId)
{
    AX_FWD(synthConfirmationResponse, spokenQuestion, confirmText, denyText, confirmCommands, denyCommands, refId);
    return nil;
}
id AXPresentDisambiguation(NSString* prompt, NSArray* titles, NSArray* resolutionTexts, NSString* refId)
{
    if (gAXHost && gAXHost->presentDisambiguation) {
        return gAXHost->presentDisambiguation(prompt, titles, resolutionTexts, refId);
    }

    return nil;
}

id AXPresentObjectDisambiguation(NSString* prompt, NSArray* titles, NSArray* resolutionTexts, NSArray* objects,
                                 NSString* refId)
{
    if (gAXHost && gAXHost->presentObjectDisambiguation) {
        return gAXHost->presentObjectDisambiguation(prompt, titles, resolutionTexts, objects, refId);
    }

    return nil;
}

NSInteger AXLocationAuthorizationStatus(void)
{
    if (gAXHost && gAXHost->locationAuthorization) {
        return gAXHost->locationAuthorization();
    }

    return -1;
}
void AXRequestLocation(double timeoutSeconds, void (^completion)(id location, NSInteger status))
{
    if (gAXHost && gAXHost->requestLocation) {
        gAXHost->requestLocation(timeoutSeconds, completion);
    } else if (completion) {
        completion(nil, -1);
    }
}

AXNetworkReachabilityStatus AXNetworkReachability(void)
{
    if (gAXHost && gAXHost->networkReachability) {
        return (AXNetworkReachabilityStatus)gAXHost->networkReachability();
    }

    return AXNetworkReachabilityUnknown;
}

void AXPerformNetworkOperation(double timeoutSeconds, AXNetworkStarterBlock starter,
                               AXNetworkCompletionBlock completion)
{
    if (gAXHost && gAXHost->performNetworkOperation) {
        gAXHost->performNetworkOperation(timeoutSeconds, starter,
                                         ^(id result, id error, AXNetworkOperationResult status) {
                                             if (completion) {
                                                 completion(result, error, status);
                                             }
                                         });
    } else if (completion) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(nil, nil, AXNetworkOperationFailed);
        });
    }
}

AXOSVersion AXCurrentOSVersion(void)
{
    if (gAXHost && gAXHost->currentOSVersion) {
        return gAXHost->currentOSVersion();
    }

    return 0;
}

BOOL AXRunningOnOrAfterIOS(NSUInteger major, NSUInteger minor, NSUInteger patch)
{
    AXOSVersion current = AXCurrentOSVersion();
    return current != 0 && current >= AX_OS_VERSION_MAKE(major, minor, patch);
}

BOOL AXRunningBeforeIOS(NSUInteger major, NSUInteger minor, NSUInteger patch)
{
    AXOSVersion current = AXCurrentOSVersion();
    return current != 0 && current < AX_OS_VERSION_MAKE(major, minor, patch);
}

BOOL AXDeviceIsLocked(void)
{
    if (gAXHost && gAXHost->deviceIsLocked) {
        return gAXHost->deviceIsLocked();
    }

    return NO;
}

void AXWhenDeviceUnlocks(double timeoutSeconds, void (^completion)(BOOL unlocked))
{
    if (gAXHost && gAXHost->whenDeviceUnlocks) {
        gAXHost->whenDeviceUnlocks(timeoutSeconds, completion);
    } else if (completion) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(NO);
        });
    }
}

NSDictionary* AXAssistantData(void)
{
    if (gAXHost && gAXHost->assistantData) {
        return gAXHost->assistantData();
    }

    return nil;
}

NSString* AXPluginLanguage(void)
{
    if (gAXHost && gAXHost->language) {
        NSString* language = gAXHost->language();
        if (language.length) {
            return language;
        }
    }

    return @"en-US";
}

NSLocale* AXPluginLocale(void)
{
    NSString* identifier = [NSLocale canonicalLocaleIdentifierFromString:AXPluginLanguage()];
    return [[[NSLocale alloc] initWithLocaleIdentifier:identifier] autorelease];
}

static NSString* AXPluginBundlePath(void)
{
    static NSString* path;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Dl_info info;
        if (dladdr((const void*)&AXPluginBundlePath, &info) && info.dli_fname) {
            path = [[[NSString stringWithUTF8String:info.dli_fname] stringByDeletingLastPathComponent] retain];
        }
    });
    return path;
}

static NSString* AXPluginStringOrNil(NSString* key)
{
    if (!gAXHost || !gAXHost->localizedString) {
        return nil;
    }

    return gAXHost->localizedString(AXPluginBundlePath(), key);
}

NSString* AXLocalizedString(NSString* key)
{
    NSString* string = AXPluginStringOrNil(key);
    if (string) {
        return string;
    }

    AXPluginLogf("strings", @"no sentence \"%@\" for %@ in %@", key, AXPluginLanguage(),
                 AXPluginBundlePath().lastPathComponent);
    return key;
}

NSString* AXLocalizedPluralString(NSString* key, long long count)
{
    NSString* string = nil;
    if (gAXHost && gAXHost->localizedPluralString) {
        string = gAXHost->localizedPluralString(AXPluginBundlePath(), key, count);
    }

    if (string) {
        return string;
    }

    AXPluginLogf("strings", @"no sentence \"%@.other\" for %@ in %@", key, AXPluginLanguage(),
                 AXPluginBundlePath().lastPathComponent);
    return key;
}

NSString* AXLocalizedList(NSArray* items)
{
    if (gAXHost && gAXHost->localizedList) {
        return gAXHost->localizedList(items);
    }

    return [items componentsJoinedByString:@", "];
}

NSString* AXPluginLanguageChoice(NSArray* codes)
{
    if (gAXHost && gAXHost->languageChoice) {
        return gAXHost->languageChoice(codes);
    }

    return [codes containsObject:@"en"] ? @"en" : nil;
}

#define AX_HOST_HAS(field) (gAXHost && gAXHost->field)

NSArray* AXSendRequestCommands(NSString* utterance)
{
    return AX_HOST_HAS(synthSendRequest) ? gAXHost->synthSendRequest(utterance) : nil;
}

id AXBuildButton(NSString* text, NSArray* commands)
{
    return AX_HOST_HAS(synthButton) ? gAXHost->synthButton(text, commands) : nil;
}

id AXBuildTokenButton(NSString* text, NSString* token)
{
    return AXBuildButton(text, AXSendRequestCommands(token));
}

id AXSynthSnippetConfirmation(NSString* spokenQuestion, id snippet, NSString* confirmText, NSString* denyText,
                              NSArray* confirmCommands, NSArray* denyCommands, BOOL destructive, NSString* refId)
{
    if (!AX_HOST_HAS(synthSnippetConfirmation)) {
        return nil;
    }

    return gAXHost->synthSnippetConfirmation(spokenQuestion, snippet, confirmText, denyText, confirmCommands,
                                             denyCommands, destructive, refId);
}

#define AX_DOMAIN_TIMEOUT 10.0

void AXSendCommand(id command, double timeout, void (^reply)(id reply))
{
    if (AX_HOST_HAS(sendCommand) && command) {
        gAXHost->sendCommand(command, timeout, reply);
    } else if (reply) {
        dispatch_async(dispatch_get_main_queue(), ^{
            reply(nil);
        });
    }
}

id AXAceValue(id object, NSString* key)
{
    return AX_HOST_HAS(aceValue) ? gAXHost->aceValue(object, key) : nil;
}

NSString* AXAceClassName(id object)
{
    return AX_HOST_HAS(aceClassName) ? gAXHost->aceClassName(object) : nil;
}

BOOL AXReplyFailed(id reply)
{
    return !reply || [AXAceClassName(reply) isEqualToString:@"SACommandFailed"];
}

NSURL* AXReplyIdentifier(id reply)
{
    id value = AXAceValue(reply, @"identifier");
    if ([value isKindOfClass:[NSURL class]]) {
        return value;
    }

    if ([value isKindOfClass:[NSString class]] && [value length]) {
        return [NSURL URLWithString:value];
    }

    return nil;
}

id AXAceObject(NSString* className, NSDictionary* properties)
{
    id object = AXCreateSAObject(className);
    if (!object) {
        return nil;
    }

    @try {
        if (AXRunningOnOrAfterIOS(7, 0, 0) && [object respondsToSelector:@selector(setAceId:)]) {
            [object setValue:AXGenerateAceId() forKey:@"aceId"];
        }

        for (NSString* key in properties) {
            [object setValue:properties[key] forKey:key];
        }
    } @catch (NSException* e) {
        AXPluginLog("SDK", [NSString stringWithFormat:@"%@: %@", className, e.reason]);
        return nil;
    }
    return object;
}

id AXDomainReference(NSString* objectClass, NSURL* identifier)
{
    return identifier ? AXAceObject(objectClass, @{@"identifier" : identifier}) : nil;
}

static id AXDomainCommand(NSString* className, NSString* key, id value, NSString* refId)
{
    if (!value) {
        return nil;
    }

    NSMutableDictionary* properties = [NSMutableDictionary dictionaryWithObject:value forKey:key];
    if (refId) {
        properties[@"refId"] = refId;
    }

    return AXAceObject(className, properties);
}

id AXDomainCreateCommand(id object, NSString* refId)
{
    return AXDomainCommand(@"SADomainObjectCreate", @"object", object, refId);
}
id AXDomainCommitCommand(id reference, NSString* refId)
{
    return AXDomainCommand(@"SADomainObjectCommit", @"identifier", reference, refId);
}
id AXDomainRetrieveCommand(NSArray* references, NSString* refId)
{
    return references.count ? AXDomainCommand(@"SADomainObjectRetrieve", @"identifiers", references, refId) : nil;
}
id AXDomainDeleteCommand(id reference, NSString* refId)
{
    return AXDomainCommand(@"SADomainObjectDelete", @"identifier", reference, refId);
}

void AXDomainSave(id object, NSString* refId, void (^done)(NSURL* saved))
{
    NSString* objectClass = AXAceClassName(object);
    done = [[done copy] autorelease];
    id create = AXDomainCreateCommand(object, refId);
    if (!create || !objectClass) {
        if (done) {
            dispatch_async(dispatch_get_main_queue(), ^{
                done(nil);
            });
        }

        return;
    }

    AXSendCommand(create, AX_DOMAIN_TIMEOUT, ^(id created) {
        NSURL* draft = AXReplyFailed(created) ? nil : AXReplyIdentifier(created);
        id commit = AXDomainCommitCommand(AXDomainReference(objectClass, draft), refId);
        if (!commit) {
            if (done) {
                done(nil);
            }

            return;
        }

        AXSendCommand(commit, AX_DOMAIN_TIMEOUT, ^(id committed) {
            if (done) {
                done(AXReplyFailed(committed) ? nil : AXReplyIdentifier(committed));
            }
        });
    });
}

void AXDomainExists(NSString* objectClass, NSURL* identifier, NSString* refId, void (^done)(BOOL exists))
{
    done = [[done copy] autorelease];
    id reference = AXDomainReference(objectClass, identifier);
    id retrieve = reference ? AXDomainRetrieveCommand(@[ reference ], refId) : nil;
    AXSendCommand(retrieve, AX_DOMAIN_TIMEOUT, ^(id reply) {
        id objects = AXReplyFailed(reply) ? nil : AXAceValue(reply, @"objects");
        if (done) {
            done([objects isKindOfClass:[NSArray class]] && [objects count] > 0);
        }
    });
}

NSString* AXRequestShownText(void)
{
    if (gAXHost && gAXHost->shownText) {
        return gAXHost->shownText();
    }

    return nil;
}

NSString* AXRequestShownSpan(NSString* words)
{
    NSString* shown = words.length ? AXRequestShownText() : nil;
    NSRange r = shown ? [shown rangeOfString:words options:NSCaseInsensitiveSearch] : NSMakeRange(NSNotFound, 0);
    return r.location != NSNotFound ? [shown substringWithRange:r] : words;
}

static BOOL AXTextUnspaced(NSString* phrase)
{
    for (NSUInteger i = 0; i < phrase.length; i++) {
        unichar c = [phrase characterAtIndex:i];
        if ((c >= 0x3400 && c <= 0x9FFF) || (c >= 0xF900 && c <= 0xFAFF) || (c >= 0x3040 && c <= 0x30FF) ||
            (c >= 0xFF66 && c <= 0xFF9F)) {
            return YES;
        }
    }
    return NO;
}

static NSRange AXTextPhraseRange(NSString* text, NSString* phrase)
{
    if (text.length == 0 || phrase.length == 0) {
        return NSMakeRange(NSNotFound, 0);
    }

    NSString* lowerText = [text lowercaseString];
    NSString* lowerPhrase =
        [[phrase lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (AXTextUnspaced(lowerPhrase)) {
        return [lowerText rangeOfString:lowerPhrase];
    }

    NSString* padded = [NSString stringWithFormat:@" %@ ", lowerText];
    NSRange r = [padded rangeOfString:[NSString stringWithFormat:@" %@ ", lowerPhrase]];
    if (r.location == NSNotFound) {
        return r;
    }

    return NSMakeRange(r.location, lowerPhrase.length);
}

BOOL AXTextHasPhrase(NSString* text, NSString* phrase)
{
    return AXTextPhraseRange(text, phrase).location != NSNotFound;
}

BOOL AXTextHasWord(NSString* text, NSString* word)
{
    return AXTextHasPhrase(text, word);
}

BOOL AXTextHasAnyPhrase(NSString* text, NSArray* phrases)
{
    for (NSString* phrase in phrases) {
        if ([phrase isKindOfClass:[NSString class]] && AXTextHasPhrase(text, phrase)) {
            return YES;
        }
    }
    return NO;
}

NSString* AXTextAfterPhrase(NSString* text, NSString* phrase)
{
    NSRange r = AXTextPhraseRange(text, phrase);
    if (r.location == NSNotFound) {
        return nil;
    }

    NSString* rest = [[text substringFromIndex:NSMaxRange(r)]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    return rest.length ? rest : nil;
}

NSString* AXLocalizedSpokenString(NSString* key)
{
    NSString* spoken = AXPluginStringOrNil([key stringByAppendingString:@".spoken"]);
    return spoken ?: AXLocalizedString(key);
}

BOOL AXInjectAceObject(id aceObject)
{
    if (gAXHost && gAXHost->injectAceObject) {
        return gAXHost->injectAceObject(aceObject);
    }

    return NO;
}
NSString* AXInjectCurrentSpeechRefId(void)
{
    if (gAXHost && gAXHost->currentSpeechRefId) {
        return gAXHost->currentSpeechRefId();
    }

    return nil;
}
id AXDeferredResponseSentinel(void)
{
    if (gAXHost && gAXHost->deferredResponseSentinel) {
        return gAXHost->deferredResponseSentinel();
    }

    return nil;
}

id AXBuildUtterance(NSString* text, NSString* speakable, NSString* identifier)
{
    AX_FWD(buildUtterance, text, speakable, identifier);
    return nil;
}
id AXBuildUserUtterance(NSString* text)
{
    AX_FWD(buildUserUtterance, text);
    return nil;
}
id AXBuildAddViews(NSArray* views, NSString* refId, BOOL scrollToTop)
{
    AX_FWD(buildAddViews, views, refId, scrollToTop);
    return nil;
}
id AXBuildRequestCompleted(NSString* refId)
{
    AX_FWD(buildRequestCompleted, refId);
    return nil;
}
NSString* AXGenerateAceId(void)
{
    if (gAXHost && gAXHost->generateAceId) {
        return gAXHost->generateAceId();
    }

    return nil;
}
id AXCreateSAObject(NSString* className)
{
    AX_FWD(createSAObject, className);
    return nil;
}
id AXDeepMutableCopy(id object)
{
    AX_FWD(deepMutableCopy, object);
    return nil;
}

BOOL AXCompanionInstalled(NSString* dylibPath)
{
    if (dylibPath.length == 0) {
        return NO;
    }

    return access([dylibPath fileSystemRepresentation], F_OK) == 0;
}

BOOL AXLoadCompanion(NSString* dylibPath)
{
    if (!AXCompanionInstalled(dylibPath)) {
        return NO;
    }

    if (dlopen([dylibPath fileSystemRepresentation], RTLD_LAZY)) {
        AXPluginLogf("Companion", @"loaded %@", dylibPath.lastPathComponent);
        return YES;
    }

    AXPluginLogf("Companion", @"%@ didn't load: %s", dylibPath.lastPathComponent, dlerror());
    return NO;
}

id AXSynthAppPunchOutWithURL(NSString* bundleIdentifier, NSString* punchOutUri, NSString* displayName, NSString* refId)
{
    if (bundleIdentifier.length == 0 || refId.length == 0) {
        return nil;
    }

    id command = AXAceMakeObject("SAUIAppPunchOut", @selector(appPunchOut));
    if (!command) {
        return nil;
    }

    @try {
        [command setValue:refId forKey:@"refId"];
        [command setValue:bundleIdentifier forKey:@"bundleId"];
        if (punchOutUri.length > 0) {
            NSURL* url = [NSURL URLWithString:punchOutUri];
            @try {
                [command setValue:(url ?: (id)punchOutUri) forKey:@"punchOutUri"];
            } @catch (NSException* exception) {
                [command setValue:punchOutUri forKey:@"punchOutUri"];
            }
        }

        if (displayName.length > 0) {
            [command setValue:displayName forKey:@"appDisplayName"];
        }

        [command setValue:@YES forKey:@"appAvailableInStorefront"];
        if ([command respondsToSelector:@selector(setAceId:)]) {
            [command setValue:AXGenerateAceId() forKey:@"aceId"];
        }
    } @catch (NSException* exception) {
        return nil;
    }
    return command;
}
