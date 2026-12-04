#import "AXLanguage.h"

#if __has_feature(objc_arc)
#define AX_AUTORELEASE(x) (x)
#else
#define AX_AUTORELEASE(x) [(x) autorelease]
#endif

typedef NS_ENUM(NSInteger, AXPluralRule) {
    AXPluralRuleOneIsSingular,
    AXPluralRuleZeroOneAreSingular,
    AXPluralRuleNoPlural,
};

typedef struct
{
    const char* code;
    const char* name;
    AXPluralRule plural;
    const char *two, *middle, *end;
    const char* problems[3];
} AXLanguageRow;

static const AXLanguageRow kAXLanguages[] = {
    {"en",
     "English",
     AXPluralRuleOneIsSingular,
     "%1$@ and %2$@",
     "%1$@, %2$@",
     "%1$@ and %2$@",
     {"AssistantX doesn't have English installed. Add its speech model in Settings.",
      "The English speech model is damaged or has changed. Install it again in Settings.",
      "There's a problem with the AssistantX installation. Please reinstall the tweak."}},
    {"fr",
     "French",
     AXPluralRuleZeroOneAreSingular,
     "%1$@ et %2$@",
     "%1$@, %2$@",
     "%1$@ et %2$@",
     {"Le français n’est pas installé dans AssistantX. Ajoutez son modèle vocal dans Réglages.",
      "Le modèle vocal français est endommagé ou a été modifié. Réinstallez-le dans Réglages.",
      "L’installation d’AssistantX pose un problème. Veuillez réinstaller le tweak."}},
    {"de",
     "German",
     AXPluralRuleOneIsSingular,
     "%1$@ und %2$@",
     "%1$@, %2$@",
     "%1$@ und %2$@",
     {"Deutsch ist in AssistantX nicht installiert. Füge das Sprachmodell in den Einstellungen hinzu.",
      "Das deutsche Sprachmodell ist beschädigt oder wurde verändert. Installiere es in den Einstellungen erneut.",
      "Mit der Installation von AssistantX stimmt etwas nicht. Bitte installiere den Tweak neu."}},
    {"it",
     "Italian",
     AXPluralRuleOneIsSingular,
     "%1$@ e %2$@",
     "%1$@, %2$@",
     "%1$@ e %2$@",
     {"L’italiano non è installato in AssistantX. Aggiungi il suo modello vocale in Impostazioni.",
      "Il modello vocale italiano è danneggiato o è stato modificato. Installalo di nuovo in Impostazioni.",
      "C’è un problema con l’installazione di AssistantX. Reinstalla il tweak."}},
    {"es",
     "Spanish",
     AXPluralRuleOneIsSingular,
     "%1$@ y %2$@",
     "%1$@, %2$@",
     "%1$@ y %2$@",
     {"AssistantX no tiene el español instalado. Añade su modelo de voz en Ajustes.",
      "El modelo de voz en español está dañado o ha cambiado. Vuelve a instalarlo en Ajustes.",
      "Hay un problema con la instalación de AssistantX. Vuelve a instalar el tweak."}},
    {"ja",
     "Japanese",
     AXPluralRuleNoPlural,
     "%1$@、%2$@",
     "%1$@、%2$@",
     "%1$@、%2$@",
     {"AssistantXに日本語がインストールされていません。「設定」で音声モデルを追加してください。",
      "日本語の音声モデルが破損しているか、変更されています。「設定」でもう一度インストールしてください。",
      "AssistantXのインストールに問題があります。tweakを再インストールしてください。"}},
    {"ko",
     "Korean",
     AXPluralRuleNoPlural,
     "%1$@ 및 %2$@",
     "%1$@, %2$@",
     "%1$@ 및 %2$@",
     {"AssistantX에 한국어가 설치되어 있지 않습니다. 설정에서 음성 모델을 추가하세요.",
      "한국어 음성 모델이 손상되었거나 변경되었습니다. 설정에서 다시 설치하세요.",
      "AssistantX 설치에 문제가 있습니다. tweak을 다시 설치하세요."}},
    {"zh-CN",
     "Chinese (Mandarin, China)",
     AXPluralRuleNoPlural,
     "%1$@和%2$@",
     "%1$@、%2$@",
     "%1$@和%2$@",
     {"AssistantX尚未安装中文。请在“设置”中添加语音模型。", "中文语音模型已损坏或已被更改。请在“设置”中重新安装。",
      "AssistantX的安装出现问题。请重新安装此插件。"}},
    {"zh-TW",
     "Chinese (Mandarin, Taiwan)",
     AXPluralRuleNoPlural,
     "%1$@和%2$@",
     "%1$@、%2$@",
     "%1$@和%2$@",
     {"AssistantX尚未安裝中文。請在「設定」中加入語音模型。", "中文語音模型已損毀或已被更改。請在「設定」中重新安裝。",
      "AssistantX的安裝發生問題。請重新安裝此插件。"}},
    {"zh-HK",
     "Chinese (Cantonese, Hong Kong)",
     AXPluralRuleNoPlural,
     "%1$@同%2$@",
     "%1$@、%2$@",
     "%1$@同%2$@",
     {"AssistantX未安裝廣東話。請喺「設定」度加入語音模型。",
      "廣東話語音模型已經損壞或者被改過。請喺「設定」度重新安裝。", "AssistantX嘅安裝有問題。請重新安裝呢個插件。"}},
};

static NSString* AXLanguageKey(NSString* code)
{
    return [[code stringByReplacingOccurrencesOfString:@"_" withString:@"-"] lowercaseString];
}

static NSString* AXLanguageBase(NSString* code)
{
    return [[AXLanguageKey(code) componentsSeparatedByString:@"-"] objectAtIndex:0];
}

static BOOL AXLanguageRegionIsLanguage(NSString* code)
{
    return [AXLanguageBase(code) isEqualToString:@"zh"];
}

static const AXLanguageRow* AXLanguageRowFor(NSString* language)
{
    if (![language isKindOfClass:[NSString class]]) {
        return NULL;
    }

    NSString* key = AXLanguageKey(language);
    NSString* wanted = AXLanguageRegionIsLanguage(language) ? key : AXLanguageBase(language);
    for (size_t i = 0; i < sizeof(kAXLanguages) / sizeof(kAXLanguages[0]); i++) {
        NSString* code = AXLanguageKey([NSString stringWithUTF8String:kAXLanguages[i].code]);
        if ([code isEqualToString:wanted]) {
            return &kAXLanguages[i];
        }
    }
    return NULL;
}

NSString* AXLanguageMatch(NSArray* available, NSString* language)
{
    if (![language isKindOfClass:[NSString class]] || [language length] == 0) {
        return nil;
    }

    NSString *key = AXLanguageKey(language), *base = AXLanguageBase(language);
    BOOL exactOnly = AXLanguageRegionIsLanguage(language);
    NSString *sameBase = nil, *baseOnly = nil;
    for (NSString* code in available) {
        if (![code isKindOfClass:[NSString class]]) {
            continue;
        }

        NSString* other = AXLanguageKey(code);
        if ([other isEqualToString:key]) {
            return code;
        }

        if (exactOnly) {
            continue;
        }

        if ([other isEqualToString:base]) {
            baseOnly = code;
        } else if (!sameBase && [AXLanguageBase(code) isEqualToString:base]) {
            sameBase = code;
        }
    }
    return baseOnly ?: sameBase;
}

NSArray* AXBundleLanguages(NSString* bundlePath)
{
    NSMutableArray* languages = [NSMutableArray array];
    NSArray* entries = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:bundlePath error:NULL];
    for (NSString* name in entries) {
        if ([[name pathExtension] isEqualToString:@"lproj"] && [name length] > 6) {
            [languages addObject:[name stringByDeletingPathExtension]];
        }
    }
    return languages;
}

BOOL AXLanguageIsKnown(NSString* language)
{
    return AXLanguageRowFor(language) != NULL;
}

NSString* AXLanguageName(NSString* language)
{
    const AXLanguageRow* row = AXLanguageRowFor(language);
    if (row) {
        return [NSString stringWithUTF8String:row->name];
    }

    NSLocale* english = AX_AUTORELEASE([[NSLocale alloc] initWithLocaleIdentifier:@"en"]);
    return [english displayNameForKey:NSLocaleLanguageCode value:AXLanguageBase(language)] ?: language;
}

static AXPluralRule AXLanguagePluralRule(NSString* language)
{
    const AXLanguageRow* row = AXLanguageRowFor(language);
    return row ? row->plural : AXPluralRuleNoPlural;
}

AXPluralForm AXLanguagePluralForm(NSString* language, long long count)
{
    switch (AXLanguagePluralRule(language)) {
    case AXPluralRuleOneIsSingular:
        return count == 1 ? AXPluralFormOne : AXPluralFormOther;
    case AXPluralRuleZeroOneAreSingular:
        return (count == 0 || count == 1) ? AXPluralFormOne : AXPluralFormOther;
    case AXPluralRuleNoPlural:
    default:
        return AXPluralFormOther;
    }
}

BOOL AXLanguageHasSingular(NSString* language)
{
    return AXLanguagePluralRule(language) != AXPluralRuleNoPlural;
}

NSString* AXLanguageProblemSentence(NSString* language, AXLanguageProblem problem)
{
    if (problem < 0 || problem > AXLanguageProblemInstallation) {
        return nil;
    }

    const AXLanguageRow* row = AXLanguageRowFor(language) ?: &kAXLanguages[0];
    return [NSString stringWithUTF8String:row->problems[problem]];
}

NSString* AXLanguageList(NSString* language, NSArray* items)
{
    NSUInteger n = [items count];
    if (n == 0) {
        return @"";
    }

    if (n == 1) {
        return [[items objectAtIndex:0] description];
    }

    const AXLanguageRow* row = AXLanguageRowFor(language);
    NSString* two = row ? [NSString stringWithUTF8String:row->two] : @"%1$@, %2$@";
    NSString* middle = row ? [NSString stringWithUTF8String:row->middle] : @"%1$@, %2$@";
    NSString* end = row ? [NSString stringWithUTF8String:row->end] : @"%1$@, %2$@";
    if (n == 2) {
        return [NSString stringWithFormat:two, [items objectAtIndex:0], [items objectAtIndex:1]];
    }

    NSString* list = [[items objectAtIndex:0] description];
    for (NSUInteger i = 1; i + 1 < n; i++) {
        list = [NSString stringWithFormat:middle, list, [items objectAtIndex:i]];
    }
    return [NSString stringWithFormat:end, list, [items objectAtIndex:n - 1]];
}
