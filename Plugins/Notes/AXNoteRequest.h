#ifndef ASSISTANTX_AX_NOTE_REQUEST_H
#define ASSISTANTX_AX_NOTE_REQUEST_H

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, AXNoteAction) {
    AXNoteActionNone = 0,
    AXNoteActionCreate,
    AXNoteActionShow,
};

typedef NS_ENUM(NSInteger, AXNoteRange) {
    AXNoteRangeAll = 0,
    AXNoteRangeToday,
    AXNoteRangeYesterday,
    AXNoteRangeThisWeek,
    AXNoteRangeLastWeek,
};

@interface AXNoteRequest : NSObject
@property (nonatomic, assign) AXNoteAction action;
@property (nonatomic, copy) NSString* contents;
@property (nonatomic, copy) NSString* query;
@property (nonatomic, assign) AXNoteRange range;

- (void)getRangeFrom:(NSDate**)from to:(NSDate**)to now:(NSDate*)now;
@end

#endif
