#import "AXResponseBuilder.h"
#import "AXPlatform.h"
#import "AXLog.h"
#import <objc/runtime.h>

@implementation AXResponseBuilder

+ (id)buildRequestCompletedWithRefId:(NSString*)refId
{
    BOOL isIOS7 = AXPlatformIsAtLeast(7, 0, 0);

    if (isIOS7) {
        id cmd = [self createSAObject:@"SACommandSucceeded"];
        if (refId) {
            [cmd setValue:refId forKey:@"refId"];
        }

        return cmd;
    } else {
        return @{@"class" : @"RequestCompleted", @"group" : @"com.apple.ace.system", @"refId" : refId ?: @""};
    }
}

+ (id)buildAddViewsCommandWithViews:(NSArray*)views refId:(NSString*)refId scrollToTop:(BOOL)scroll
{
    id command = [self createSAObject:@"SAUIAddViews"];
    if (!command) {
        return nil;
    }

    [command setValue:views forKey:@"views"];
    [command setValue:@(scroll) forKey:@"scrollToTop"];
    if (refId) {
        [command setValue:refId forKey:@"refId"];
    }

    return command;
}

+ (NSString*)generateAceId
{
    CFUUIDRef uuid = CFUUIDCreate(NULL);
    NSString* uuidStr = (NSString*)CFUUIDCreateString(NULL, uuid);
    CFRelease(uuid);
    return [uuidStr autorelease];
}

+ (id)createSAObject:(NSString*)className
{
    Class cls = objc_getClass([className UTF8String]);
    if (!cls) {
        AXLogWrite(@"[AX/Builder] class not found: %@", className);
        return nil;
    }

    id obj = [[cls alloc] init];
    if ([obj respondsToSelector:@selector(setAceId:)]) {
        [obj performSelector:@selector(setAceId:) withObject:[self generateAceId]];
    }

    return [obj autorelease];
}

+ (id)deepMutableCopy:(id)object
{
    if ([object isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary* newDict = [NSMutableDictionary dictionary];
        for (id key in object) {
            newDict[key] = [self deepMutableCopy:object[key]];
        }
        return newDict;
    } else if ([object isKindOfClass:[NSArray class]]) {
        NSMutableArray* newArray = [NSMutableArray array];
        for (id value in object) {
            [newArray addObject:[self deepMutableCopy:value]];
        }
        return newArray;
    }

    return object;
}

+ (id)buildUtteranceWithText:(NSString*)text speakable:(NSString*)speakable identifier:(NSString*)identifier
{
    id utterance = [self createSAObject:@"SAUIAssistantUtteranceView"];
    if (!utterance) {
        return nil;
    }

    [utterance setValue:text forKey:@"text"];
    [utterance setValue:speakable ?: text forKey:@"speakableText"];
    // iOS 7's SiriViewService aborts on a nil dialogIdentifier
    [utterance setValue:(identifier ?: [self generateAceId]) forKey:@"dialogIdentifier"];

    return utterance;
}

+ (id)buildUserUtteranceWithText:(NSString*)text
{
    id utterance = [self createSAObject:@"SAUIUserUtteranceView"];
    if (!utterance) {
        return nil;
    }

    [utterance setValue:text forKey:@"text"];
    return utterance;
}

@end
