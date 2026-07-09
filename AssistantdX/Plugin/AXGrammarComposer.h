#ifndef ASSISTANTX_AX_GRAMMAR_COMPOSER_H
#define ASSISTANTX_AX_GRAMMAR_COMPOSER_H

#import <Foundation/Foundation.h>

/**
 * Builds the Vosk grammar (JSON array of allowed phrases) from the
 * vocabulary fragments contributed by enabled plugins: each vocab.corpus
 * line becomes one grammar phrase, plus a bare "[unk]" entry so
 * out-of-grammar speech is rejected instead of misrecognized.
 */
@interface AXGrammarComposer : NSObject

/**
 * Compose from plugin vocab (array of {"corpus": path}). A no-op when
 * `vocab` is empty. Only rewrites the grammar file when the phrase set
 * actually changed.
 */
+ (void)composeWithPluginVocab:(NSArray *)vocab;

/** Path of the composed grammar JSON, or nil if none was composed. */
+ (NSString *)activeGrammarPath;

@end

#endif
