#ifndef ASSISTANTX_AX_PERSONALITY_H
#define ASSISTANTX_AX_PERSONALITY_H

#import <Foundation/Foundation.h>
#import "AXLanguage.h"

#ifdef __cplusplus
extern "C" {
#endif

void AXPersonalityInstall(void);

NSString* AXSay(NSString* topic, NSString* fallback, NSString** spoken);

id AXSayAddViews(NSString* topic, NSString* fallback, NSString* refId);

BOOL AXSiriLanguageUsable(AXLanguageProblem* problem);

id AXLanguageProblemAddViews(AXLanguageProblem problem, NSString* refId);

BOOL AXUnderstands(NSString* topic, NSString* text);

#ifdef __cplusplus
}
#endif

#endif
