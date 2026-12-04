#ifndef ASSISTANTX_AX_REMINDER_SYNTH_H
#define ASSISTANTX_AX_REMINDER_SYNTH_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

#define AX_REMINDER_CLASS @"SAReminderObject"

id AXReminderObject(NSString* subject, NSDate* dueDate, NSString* repeatUnit);
id AXSynthReminderSearch(NSDate* dueAfter, NSDate* dueBefore, NSString* subject, NSString* refId);
NSArray* AXReminderSearchResults(id reply);

id AXReminderSnippet(NSArray* identifiers);
id AXReminderAddViews(NSString* spoken, NSArray* views, NSString* dialogPhase, NSString* refId);

#ifdef __cplusplus
}
#endif

#endif
