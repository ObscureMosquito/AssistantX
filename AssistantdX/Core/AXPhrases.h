#ifndef ASSISTANTX_AX_PHRASES_H
#define ASSISTANTX_AX_PHRASES_H

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, AXPhraseMatch) {
    AXPhraseMatchWhole = 0,
    AXPhraseMatchPattern = 1,
};

typedef NS_OPTIONS(NSUInteger, AXPhraseTopicFlags) {
    AXPhraseTopicDismiss = 1 << 0,
    AXPhraseTopicListen = 1 << 1,
    AXPhraseTopicRandom = 1 << 2,
    AXPhraseTopicCore = 1 << 3,
};

@interface AXPhraseFile : NSObject

+ (instancetype)fileAtPath:(NSString*)path;

@property (nonatomic, readonly) NSString* language;

- (NSString*)topicForText:(NSString*)text match:(AXPhraseMatch)match;

- (BOOL)text:(NSString*)text reachesTopic:(NSString*)topic;

- (BOOL)hasTopic:(NSString*)topic;
- (AXPhraseTopicFlags)flagsOfTopic:(NSString*)topic;

- (BOOL)pickAnswerOfTopic:(NSString*)topic
                    again:(NSUInteger)again
                 withName:(BOOL)withName
                    shown:(NSString**)shown
                   spoken:(NSString**)spoken;

@end

#ifdef __cplusplus
extern "C" {
#endif

NSString* AXPhrasesNormalize(NSString* text);

NSString* AXPhrasesFill(NSString* text, NSDictionary* (^values)(void));

#ifdef __cplusplus
}
#endif

#endif
