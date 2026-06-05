#import <Foundation/Foundation.h>
#import <substrate.h>
#import <objc/runtime.h>

static IMP gOrigCompleteActivation = NULL;

static void AX_ac_completeActivation(id self, SEL _cmd, id options) {
    Ivar iv = class_getInstanceVariable([self class], "_connectionCurrentlyAvailable");
    if (iv) {
        ptrdiff_t off = ivar_getOffset(iv);
        *((char *)self + off) = 1;
    }
    ((void (*)(id, SEL, id))gOrigCompleteActivation)(self, _cmd, options);
}

static void AXInstallACAssistantControllerHookIfPossible(void) {
    static BOOL installed = NO;
    if (installed) return;
    Class C = objc_getClass("ACAssistantController");
    if (!C) return;
    MSHookMessageEx(C, @selector(_completeActivationWithOptions:),
                    (IMP)AX_ac_completeActivation, &gOrigCompleteActivation);
    installed = YES;
    NSLog(@"[AssistantX] ACAssistantController hook installed");
}

%ctor {
    @autoreleasepool {
        NSString *systemVersion = [[UIDevice currentDevice] systemVersion];
        if (!([systemVersion compare:@"6.0" options:NSNumericSearch] != NSOrderedAscending &&
              [systemVersion compare:@"6.1.6" options:NSNumericSearch] != NSOrderedDescending)) {
            return;
        }

        AXInstallACAssistantControllerHookIfPossible();

        [[NSNotificationCenter defaultCenter]
            addObserverForName:NSBundleDidLoadNotification
                        object:nil
                         queue:nil
                    usingBlock:^(NSNotification *note) {
            AXInstallACAssistantControllerHookIfPossible();
        }];

        NSLog(@"[AssistantX] SpringBoard-side init complete");
    }
}
