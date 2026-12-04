#import <Foundation/Foundation.h>
#import <substrate.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import "AXPlatform.h"
#import "AXSettings.h"
#import "AXLog.h"

static NSDictionary* AXCompanionsForBundleIdentifier(void)
{
    static NSDictionary* map = nil;
    if (!map) {
        NSString* weatherX = @"/Library/MobileSubstrate/DynamicLibraries/WeatherX.dylib";
        map = [[NSDictionary alloc] initWithObjectsAndKeys:@[ weatherX ], @"com.apple.stocks.assistantui",
                                                           @[ weatherX ], @"com.apple.stocks.siriui", @[ weatherX ],
                                                           @"com.apple.weather.assistantui", nil];
    }

    return map;
}

static void AXLoadCompanionsForBundle(NSBundle* bundle)
{
    if (![bundle isKindOfClass:[NSBundle class]]) {
        return;
    }

    NSString* identifier = [bundle bundleIdentifier];
    if (!identifier.length) {
        return;
    }

    NSArray* paths = [AXCompanionsForBundleIdentifier() objectForKey:identifier];
    if (!paths.count) {
        return;
    }

    static NSMutableSet* loaded = nil;
    if (!loaded) {
        loaded = [[NSMutableSet alloc] init];
    }

    for (NSString* path in paths) {
        if ([loaded containsObject:path]) {
            continue;
        }

        if (dlopen([path fileSystemRepresentation], RTLD_LAZY)) {
            [loaded addObject:path];
            AXLogWrite(@"[AX/SpringBoard] companion loaded for %@: %@", identifier, path);
        } else {
            AXLogWrite(@"[AX/SpringBoard] companion unavailable for %@: %@ (%s)", identifier, path, dlerror());
        }
    }
}

static BOOL (*gOrigAFConnectionIsAvailable)(id, SEL) = NULL;
static IMP gOrigCompleteActivation = NULL;
static BOOL (*gOrigIsSiriAvailable)(id, SEL) = NULL;

static BOOL AXDeviceCanAnswer(void)
{
    return AXSettingsLocalMode() != AXLocalModeNever;
}

static BOOL AX_af_isAvailable(id self, SEL _cmd)
{
    if (!AXDeviceCanAnswer()) {
        return gOrigAFConnectionIsAvailable(self, _cmd);
    }

    return YES;
}

static void AX_ac_completeActivation(id self, SEL _cmd, id options)
{
    Ivar iv = class_getInstanceVariable([self class], "_connectionCurrentlyAvailable");
    if (iv && AXDeviceCanAnswer()) {
        ptrdiff_t off = ivar_getOffset(iv);
        *((char*)self + off) = 1;
    }

    ((void (*)(id, SEL, id))gOrigCompleteActivation)(self, _cmd, options);
}

static BOOL AX_isSiriAvailable(id self, SEL _cmd)
{
    if (!AXDeviceCanAnswer()) {
        return gOrigIsSiriAvailable(self, _cmd);
    }

    return YES;
}

static void AXInstallAFConnectionHookIfPossible(void)
{
    static BOOL installed = NO;
    if (installed) {
        return;
    }

    Class C = objc_getClass("AFConnection");
    if (!C) {
        return;
    }

    MSHookMessageEx(object_getClass(C), @selector(isAvailable), (IMP)AX_af_isAvailable,
                    (IMP*)&gOrigAFConnectionIsAvailable);
    installed = YES;
    AXLogWrite(@"[AX/SpringBoard] AFConnection availability hook installed");
}

static void AXInstallACAssistantControllerHookIfPossible(void)
{
    static BOOL installed = NO;
    if (installed) {
        return;
    }

    Class C = objc_getClass("ACAssistantController");
    if (!C) {
        return;
    }

    MSHookMessageEx(C, @selector(_completeActivationWithOptions:), (IMP)AX_ac_completeActivation,
                    &gOrigCompleteActivation);
    installed = YES;
    AXLogWrite(@"[AX/SpringBoard] ACAssistantController hook installed");
}

static void AXInstallSiriAvailabilityHookIfPossible(void)
{
    static BOOL installed = NO;
    if (installed) {
        return;
    }

    Class C = objc_getClass("AFUISiriSession");
    if (!C) {
        return;
    }

    MSHookMessageEx(object_getClass(C), @selector(isSiriAvailable), (IMP)AX_isSiriAvailable,
                    (IMP*)&gOrigIsSiriAvailable);
    installed = YES;
    AXLogWrite(@"[AX/SpringBoard] AFUISiriSession availability hook installed");
}

static void AXInstallUIHooks(void)
{
    if (AXPlatformIsBefore(6, 0, 0)) {
        AXInstallAFConnectionHookIfPossible();
    } else if (AXPlatformIsBefore(7, 0, 0)) {
        AXInstallACAssistantControllerHookIfPossible();
    } else {
        AXInstallSiriAvailabilityHookIfPossible();
    }
}

%ctor {
    @autoreleasepool {
        if (!AXPlatformIsAtLeast(5, 0, 0)) {
            return;
        }

        AXInstallUIHooks();

        for (NSBundle* bundle in [NSBundle allBundles]) {
            AXLoadCompanionsForBundle(bundle);
        }

        [[NSNotificationCenter defaultCenter] addObserverForName:NSBundleDidLoadNotification object:nil queue:nil
                                                      usingBlock:^(NSNotification* note) {
                                                          AXInstallUIHooks();
                                                          AXLoadCompanionsForBundle([note object]);
                                                      }];

        AXLogWrite(@"[AX/SpringBoard] UI-side init complete");
    }
}
