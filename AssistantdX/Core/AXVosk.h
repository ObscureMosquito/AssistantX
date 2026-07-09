#ifndef ASSISTANTX_AX_VOSK_H
#define ASSISTANTX_AX_VOSK_H

#import <Foundation/Foundation.h>
#import "AXRecognizer.h"

/**
 * Singleton adapter around Vosk (Kaldi) for the offline recognizer.
 * Grammar-restricted decode: the phrase list comes from the enabled
 * plugins' vocab.corpus lines via AXGrammarComposer.
 *
 * Keeps the lifecycle of the PocketSphinx adapter it replaced (see
 * AXRecognizer.h), including the cold-init pending-audio buffer and
 * deferred decode. One deliberate difference: no idle teardown — vosk's
 * model reload costs ~5 s, so the model stays resident. Its graph FSTs are
 * memory-mapped (clean, evictable pages), which keeps the dirty
 * footprint to roughly the acoustic model + i-vector extractor.
 */
@interface AXVosk : NSObject <AXRecognizer>

+ (instancetype)sharedInstance;

@end

#endif
