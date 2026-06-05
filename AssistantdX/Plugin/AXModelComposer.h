#ifndef ASSISTANTX_AX_MODEL_COMPOSER_H
#define ASSISTANTX_AX_MODEL_COMPOSER_H

#import <Foundation/Foundation.h>

@interface AXModelComposer : NSObject

/**
 * Builds the recognizer dictionary and language model from the vocabulary
 * fragments contributed by enabled plugins. Each element of `vocab` is a
 * dictionary with "corpus" and "dict" file paths. A no-op when `vocab` is
 * empty. The result is cached and only rebuilt when the input set changes.
 */
+ (void)composeWithPluginVocab:(NSArray *)vocab;

/**
 * Dictionary / language-model paths the recognizer should load: the composed
 * files when a composition is active, otherwise nothing (no enabled plugins).
 */
+ (NSString *)activeDictionaryPath;
+ (NSString *)activeLanguageModelPath;

@end

#endif
