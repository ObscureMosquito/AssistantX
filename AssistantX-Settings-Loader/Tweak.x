#import <UIKit/UIKit.h>
#import <Preferences/PSSpecifier.h>
#import <Preferences/PSListController.h>

@interface PSListController (AX)
- (PSSpecifier *)specifier;
- (void)insertSpecifier:(PSSpecifier *)spec afterSpecifier:(PSSpecifier *)after animated:(BOOL)animated;
@end

static NSString *const kAXLinkID = @"AssistantXSettingsLink";
static NSString *const kBundlePath =
    @"/Library/PreferenceBundles/AssistantX-Settings.bundle";

static PSSpecifier *_axBuildLink(void) {
    NSBundle *bundle = [NSBundle bundleWithPath:kBundlePath];
    Class cls = [bundle principalClass] ?: [bundle classNamed:@"AXSRootListController"];

    PSSpecifier *spec =
        [PSSpecifier preferenceSpecifierNamed:@"AssistantX"
                                       target:nil set:NULL get:NULL
                                       detail:cls cell:PSLinkCell edit:nil];
    [spec setIdentifier:kAXLinkID];
    UIImage *icon = [UIImage imageWithContentsOfFile:
        [kBundlePath stringByAppendingPathComponent:@"icon.png"]];
    if (icon) [spec setProperty:icon forKey:@"iconImage"];
    return spec;
}

%hook PSListController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    NSString *ident = [self respondsToSelector:@selector(specifier)]
                        ? [[self specifier] identifier] : nil;
    BOOL isSiri = [NSStringFromClass([self class]) isEqualToString:@"AssistantController"]
               || (ident && [ident caseInsensitiveCompare:@"Assistant"] == NSOrderedSame);
    if (!isSiri) return;

    @try {
        NSArray *specs = [self specifiers];
        for (PSSpecifier *s in specs)
            if ([[s identifier] isEqualToString:kAXLinkID]) return;
        PSSpecifier *link = _axBuildLink();
        if (link && specs.count) {
            PSSpecifier *gap = [PSSpecifier groupSpecifierWithName:@""];
            [self insertSpecifier:gap afterSpecifier:[specs lastObject] animated:NO];
            [self insertSpecifier:link afterSpecifier:gap animated:NO];
        }
    } @catch (NSException *e) {
        NSLog(@"[AssistantX] Siri injection failed: %@", e);
    }
}

%end
