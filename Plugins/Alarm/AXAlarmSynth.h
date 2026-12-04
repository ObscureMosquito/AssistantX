#ifndef ASSISTANTX_AX_ALARM_SYNTH_H
#define ASSISTANTX_AX_ALARM_SYNTH_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

id AXSynthAlarmCreate(NSInteger hour, NSInteger minute, NSString* label, NSArray* days, NSString* refId);

id AXSynthAlarmSearch(NSString* refId);

id AXSynthAlarmSearchAtTime(NSInteger hour, NSInteger minute, NSString* refId);

id AXSynthAlarmSetEnabled(NSString* alarmId, BOOL enabled, NSString* refId);

id AXSynthAlarmDelete(NSArray* alarmIds, NSString* refId);

id AXSynthAlarmSetTime(NSString* alarmId, NSInteger hour, NSInteger minute, NSString* refId);

id AXAlarmSnippetFor(NSString* alarmId, NSInteger hour, NSInteger minute, NSString* label, NSArray* days, BOOL enabled);

BOOL AXAlarmEntryFields(id entry, NSString** outIdentifier, NSInteger* outHour, NSInteger* outMinute, BOOL* outEnabled);

NSString* AXAlarmEntryLabel(id entry);

NSArray* AXAlarmEntryDays(id entry);

NSArray* AXAlarmResultsFromReply(id reply);

id AXAlarmAddViews(NSString* spoken, id snippet, NSString* refId);
void AXAlarmSay(NSString* spoken, id snippet, NSString* refId);

NSString* AXFormatAlarmTime(NSInteger hour, NSInteger minute);

NSString* AXAlarmSpokenList(NSArray* entries);
id AXAlarmListSnippet(NSArray* entries);
id AXAlarmListSnippetTurned(NSArray* entries, BOOL enabled);

#ifdef __cplusplus
}
#endif

#endif
