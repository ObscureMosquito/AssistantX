#ifndef ASSISTANTX_AX_LANGUAGE_H
#define ASSISTANTX_AX_LANGUAGE_H

#import <Foundation/Foundation.h>

#define AX_PERSONALITY_DIRECTORY @"/Library/Application Support/AssistantX/Personality"

#ifdef __cplusplus
extern "C" {
#endif

NSString* AXLanguageMatch(NSArray* available, NSString* language);

NSArray* AXBundleLanguages(NSString* bundlePath);

BOOL AXLanguageIsKnown(NSString* language);

NSString* AXLanguageName(NSString* language);

typedef NS_ENUM(NSInteger, AXPluralForm) {
    AXPluralFormOne = 0,
    AXPluralFormOther = 1,
};
AXPluralForm AXLanguagePluralForm(NSString* language, long long count);

BOOL AXLanguageHasSingular(NSString* language);

typedef NS_ENUM(NSInteger, AXLanguageProblem) {
    AXLanguageProblemNotInstalled = 0,
    AXLanguageProblemDamaged,
    AXLanguageProblemInstallation,
};
NSString* AXLanguageProblemSentence(NSString* language, AXLanguageProblem problem);

NSString* AXLanguageList(NSString* language, NSArray* items);

#ifdef __cplusplus
}
#endif

#endif
