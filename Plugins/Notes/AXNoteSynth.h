#ifndef ASSISTANTX_AX_NOTE_SYNTH_H
#define ASSISTANTX_AX_NOTE_SYNTH_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

id AXSynthNoteCreate(NSString* contents, NSString* refId);
id AXSynthNoteSearch(NSString* query, NSDate* from, NSDate* to, NSString* refId);
id AXNoteSnippet(NSArray* notes);
id AXNoteObject(NSURL* identifier, NSString* contents);
NSArray* AXNoteSearchResults(id reply);
id AXNoteAddViews(NSString* spoken, id snippet, NSString* dialogPhase, NSString* refId);

#ifdef __cplusplus
}
#endif

#endif
