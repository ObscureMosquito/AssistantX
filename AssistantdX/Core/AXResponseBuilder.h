#ifndef ASSISTANTX_AX_RESPONSE_BUILDER_H
#define ASSISTANTX_AX_RESPONSE_BUILDER_H

#import <Foundation/Foundation.h>

@interface AXResponseBuilder : NSObject

#pragma mark - Core Commands

/** Build a "request completed" command (SAObject on iOS 7+, dict otherwise). */
+ (id)buildRequestCompletedWithRefId:(NSString *)refId;

/** Build an SAUIAddViews command with the given views array. */
+ (id)buildAddViewsCommandWithViews:(NSArray *)views
                             refId:(NSString *)refId
                       scrollToTop:(BOOL)scroll;

#pragma mark - SAObject Creation Helpers

/** Generate a UUID-based ace ID. */
+ (NSString *)generateAceId;

/** Create an SAObject instance by class name, setting aceId if supported. */
+ (id)createSAObject:(NSString *)className;

/** Deep-copy a dictionary/array structure making all containers mutable. */
+ (id)deepMutableCopy:(id)object;

#pragma mark - View Components Builders

/** Build an SAUIAssistantUtteranceView (Siri's spoken response). */
+ (id)buildUtteranceWithText:(NSString *)text
                   speakable:(NSString *)speakable
                  identifier:(NSString *)identifier;

/** Build an SAUIUserUtteranceView (the user's silent chat bubble). */
+ (id)buildUserUtteranceWithText:(NSString *)text;

@end

#endif