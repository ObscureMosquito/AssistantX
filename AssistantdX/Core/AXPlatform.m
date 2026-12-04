#import "AXPlatform.h"
#import "AXLog.h"
#import <objc/runtime.h>

static AXOSVersion AXParseProductVersion(NSString* string)
{
    NSArray* parts = [string componentsSeparatedByString:@"."];
    NSUInteger major = parts.count > 0 ? [[parts objectAtIndex:0] integerValue] : 0;
    NSUInteger minor = parts.count > 1 ? [[parts objectAtIndex:1] integerValue] : 0;
    NSUInteger patch = parts.count > 2 ? [[parts objectAtIndex:2] integerValue] : 0;
    if (major == 0 || major > 255 || minor > 255 || patch > 255) {
        return 0;
    }

    return AX_OS_VERSION_MAKE(major, minor, patch);
}

AXOSVersion AXPlatformVersion(void)
{
    static AXOSVersion version;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSDictionary* systemVersion =
            [NSDictionary dictionaryWithContentsOfFile:@"/System/Library/CoreServices/SystemVersion.plist"];
        version = AXParseProductVersion([systemVersion objectForKey:@"ProductVersion"]);

        if (version == 0) {
            if (kCFCoreFoundationVersionNumber >= 847.20) {
                version = AX_IOS_7_0;
            } else if (kCFCoreFoundationVersionNumber >= 793.00) {
                version = AX_IOS_6_0;
            } else if (kCFCoreFoundationVersionNumber >= 675.00) {
                version = AX_IOS_5_0;
            } else {
                version = AX_OS_VERSION_MAKE(4, 0, 0);
            }
        }

        AXLogWrite(@"[AX/Platform] detected iOS %u.%u.%u", (unsigned)AX_OS_VERSION_MAJOR(version),
                   (unsigned)AX_OS_VERSION_MINOR(version), (unsigned)AX_OS_VERSION_PATCH(version));
    });
    return version;
}

BOOL AXPlatformIsAtLeast(NSUInteger major, NSUInteger minor, NSUInteger patch)
{
    return AXPlatformVersion() >= AX_OS_VERSION_MAKE(major, minor, patch);
}

BOOL AXPlatformIsBefore(NSUInteger major, NSUInteger minor, NSUInteger patch)
{
    return AXPlatformVersion() < AX_OS_VERSION_MAKE(major, minor, patch);
}

static id AXArrayObjectAtIndexedSubscript(NSArray* self, SEL _cmd, NSUInteger index)
{
    return [self objectAtIndex:index];
}

static void AXMutableArraySetObjectAtIndexedSubscript(NSMutableArray* self, SEL _cmd, id object, NSUInteger index)
{
    if (index == [self count]) {
        [self addObject:object];
    } else {
        [self replaceObjectAtIndex:index withObject:object];
    }
}

static id AXDictionaryObjectForKeyedSubscript(NSDictionary* self, SEL _cmd, id key)
{
    return [self objectForKey:key];
}

static void AXMutableDictionarySetObjectForKeyedSubscript(NSMutableDictionary* self, SEL _cmd, id object, id key)
{
    if (object) {
        [self setObject:object forKey:key];
    } else {
        [self removeObjectForKey:key];
    }
}

static void AXAddMethodIfMissing(Class cls, SEL selector, IMP imp, const char* types)
{
    if (!cls || [cls instancesRespondToSelector:selector]) {
        return;
    }

    class_addMethod(cls, selector, imp, types);
}

void AXPlatformInstallCompatibility(void)
{
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        char getIndexed[16], setIndexed[16], getKeyed[16], setKeyed[16];
        snprintf(getIndexed, sizeof(getIndexed), "%s%s%s%s", @encode(id), @encode(id), @encode(SEL),
                 @encode(NSUInteger));
        snprintf(setIndexed, sizeof(setIndexed), "%s%s%s%s%s", @encode(void), @encode(id), @encode(SEL), @encode(id),
                 @encode(NSUInteger));
        snprintf(getKeyed, sizeof(getKeyed), "%s%s%s%s", @encode(id), @encode(id), @encode(SEL), @encode(id));
        snprintf(setKeyed, sizeof(setKeyed), "%s%s%s%s%s", @encode(void), @encode(id), @encode(SEL), @encode(id),
                 @encode(id));
        AXAddMethodIfMissing([NSArray class], @selector(objectAtIndexedSubscript:),
                             (IMP)AXArrayObjectAtIndexedSubscript, getIndexed);
        AXAddMethodIfMissing([NSMutableArray class], @selector(setObject:atIndexedSubscript:),
                             (IMP)AXMutableArraySetObjectAtIndexedSubscript, setIndexed);
        AXAddMethodIfMissing([NSDictionary class], @selector(objectForKeyedSubscript:),
                             (IMP)AXDictionaryObjectForKeyedSubscript, getKeyed);
        AXAddMethodIfMissing([NSMutableDictionary class], @selector(setObject:forKeyedSubscript:),
                             (IMP)AXMutableDictionarySetObjectForKeyedSubscript, setKeyed);
    });
}
