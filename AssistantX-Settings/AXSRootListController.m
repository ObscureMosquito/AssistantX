#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import "AXSRootListController.h"
#import "AXSServerOptionsListController.h"
#import "AXSModelsListController.h"
#import "AXSPrefs.h"

@interface PSListController (AX)
- (void)reloadSpecifiers;
- (void)reloadSpecifier:(PSSpecifier*)specifier;
@end

@interface PSSpecifier (AX)
- (void)setKeyboardType:(UIKeyboardType)type
               autoCaps:(UITextAutocapitalizationType)autoCaps
         autoCorrection:(UITextAutocorrectionType)autoCorrection;
@end

@interface UITableViewCell (AX)
- (PSSpecifier*)specifier;
- (void)setCellEnabled:(BOOL)enabled;
@end

@implementation AXSRootListController

- (id)readServerAddress:(PSSpecifier*)spec
{
    NSString* address = [AXSPrefs() objectForKey:AX_SETTING_SERVER_ADDRESS];
    return [address isKindOfClass:[NSString class]] ? address : @"";
}

- (void)setServerAddress:(id)value forSpecifier:(PSSpecifier*)spec
{
    NSString* address = AXSNormalizedServerAddress(value);
    if (!address) {
        UIAlertView* alert = [[UIAlertView alloc] initWithTitle:@"Invalid Server Address"
                                                        message:@"Enter a host name or address, like "
                                                                @"\"siri.example.com\" or \"192.168.1.5:4443\", or "
                                                                @"leave it empty to use Apple's server."
                                                       delegate:nil
                                              cancelButtonTitle:@"OK"
                                              otherButtonTitles:nil];
        [alert show];
        [self reloadSpecifier:spec];
        return;
    }

    AXSPrefSet(AX_SETTING_SERVER_ADDRESS, address.length ? address : nil);
}

- (id)readPluginValue:(PSSpecifier*)spec
{
    NSString* pid = [spec propertyForKey:@"axPluginID"];
    id listed = [[AXSPrefs() objectForKey:AX_SETTING_PLUGINS_ENABLED] objectForKey:pid];
    return [listed isKindOfClass:[NSNumber class]] ? listed : @YES;
}

- (void)setPluginValue:(id)value forSpecifier:(PSSpecifier*)spec
{
    NSString* pid = [spec propertyForKey:@"axPluginID"];
    NSMutableDictionary* enabled =
        [[AXSPrefs() objectForKey:AX_SETTING_PLUGINS_ENABLED] mutableCopy] ?: [NSMutableDictionary dictionary];
    [enabled setObject:@([value boolValue]) forKey:pid];
    AXSPrefSet(AX_SETTING_PLUGINS_ENABLED, enabled);
}

- (id)readPluginRequirement:(PSSpecifier*)spec
{
    return [spec propertyForKey:@"axRequirement"];
}

- (void)axReloadFromDisk
{
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (NSArray*)specifiers
{
    if (_specifiers) {
        return _specifiers;
    }

    NSMutableArray* specs = [NSMutableArray array];

    BOOL ready = NO;
    AXSLanguageState(&ready);
    PSSpecifier* languageGroup = [PSSpecifier groupSpecifierWithName:@"Language"];
    [languageGroup setProperty:ready ? @"Set in General > Siri > Language."
                                     : @"Set in General > Siri > Language. This language isn't supported yet."
                        forKey:@"footerText"];
    [specs addObject:languageGroup];
    [specs addObject:[PSSpecifier preferenceSpecifierNamed:@"Speech Models" target:self set:NULL get:NULL
                                                    detail:[AXSModelsListController class]
                                                      cell:PSLinkCell
                                                      edit:nil]];

    PSSpecifier* serverGroup = [PSSpecifier groupSpecifierWithName:@"Server"];
    [serverGroup setProperty:@"Leave the address empty to use Apple's server." forKey:@"footerText"];
    [specs addObject:serverGroup];

    PSSpecifier* address = [PSSpecifier preferenceSpecifierNamed:@"Address" target:self
                                                             set:@selector(setServerAddress:forSpecifier:)
                                                             get:@selector(readServerAddress:)
                                                          detail:nil
                                                            cell:PSEditTextCell
                                                            edit:nil];
    [address setProperty:@"Apple" forKey:@"placeholder"];
    if ([address respondsToSelector:@selector(setKeyboardType:autoCaps:autoCorrection:)]) {
        [address setKeyboardType:UIKeyboardTypeURL autoCaps:UITextAutocapitalizationTypeNone
                  autoCorrection:UITextAutocorrectionTypeNo];
    }

    [specs addObject:address];

    [specs addObject:[PSSpecifier preferenceSpecifierNamed:@"Server Options" target:self set:NULL get:NULL
                                                    detail:[AXSServerOptionsListController class]
                                                      cell:PSLinkCell
                                                      edit:nil]];

    PSSpecifier* pluginsGroup = [PSSpecifier groupSpecifierWithName:@"Plugins"];
    [pluginsGroup setProperty:@"Choose which intents AssistantX responds to." forKey:@"footerText"];
    [specs addObject:pluginsGroup];

    for (NSDictionary* plugin in AXSInstalledPlugins()) {
        NSString* pid = [plugin objectForKey:@"AXBundleIdentifier"];
        NSString* label = [plugin objectForKey:@"AXDisplayName"];
        NSString* requirement = AXSPluginRequirement(plugin);
        PSSpecifier* row;
        if (requirement) {
            row = [PSSpecifier preferenceSpecifierNamed:label target:self set:NULL get:@selector(readPluginRequirement:)
                                                 detail:nil
                                                   cell:PSTitleValueCell
                                                   edit:nil];
            [row setProperty:requirement forKey:@"axRequirement"];
            [row setProperty:@YES forKey:@"axDisabled"];
        } else {
            row = [PSSpecifier preferenceSpecifierNamed:label target:self set:@selector(setPluginValue:forSpecifier:)
                                                    get:@selector(readPluginValue:)
                                                 detail:nil
                                                   cell:PSSwitchCell
                                                   edit:nil];
        }

        [row setProperty:pid forKey:@"axPluginID"];
        [specs addObject:row];
    }

    _specifiers = specs;
    return _specifiers;
}

- (UITableViewCell*)tableView:(UITableView*)tableView cellForRowAtIndexPath:(NSIndexPath*)indexPath
{
    UITableViewCell* cell = [super tableView:tableView cellForRowAtIndexPath:indexPath];
    PSSpecifier* spec = [cell respondsToSelector:@selector(specifier)] ? [cell specifier] : nil;
    if ([[spec propertyForKey:@"axDisabled"] boolValue]) {
        if ([cell respondsToSelector:@selector(setCellEnabled:)]) {
            [cell setCellEnabled:NO];
        }

        cell.userInteractionEnabled = NO;
        cell.textLabel.alpha = 0.5f;
    }

    return cell;
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    [self axInstallHeader];
    [self axReloadFromDisk];
}

- (UIView*)axTableView
{
    if ([self respondsToSelector:@selector(table)]) {
        return [self performSelector:@selector(table)];
    }

    return (UIView*)[self valueForKey:@"_table"];
}

- (void)axInstallHeader
{
    UIView* table = [self axTableView];
    if (![table respondsToSelector:@selector(setTableHeaderView:)]) {
        return;
    }

    if ([(id)table tableHeaderView]) {
        return;
    }

    CGFloat w = table.bounds.size.width > 10 ? table.bounds.size.width : 320.0f;
    CGFloat imageSize = 90.0f, topPad = 19.0f;

    UIImageView* iconView =
        [[UIImageView alloc] initWithFrame:CGRectMake((w - imageSize) / 2.0f, topPad, imageSize, imageSize)];
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    iconView.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    NSBundle* b = [NSBundle bundleForClass:[self class]];
    UIImage* icon = [UIImage imageWithContentsOfFile:[b pathForResource:@"AssistantX" ofType:@"png"]];
    if (icon) {
        iconView.image = icon;
    }

    CGFloat titleY = topPad + imageSize + 10.0f;
    UILabel* title = [[UILabel alloc] init];
    title.text = @"AssistantX";
    title.font = [UIFont boldSystemFontOfSize:17.0f];
    title.textColor = [UIColor colorWithRed:0.18f green:0.18f blue:0.18f alpha:1.0f];
    title.shadowColor = [UIColor colorWithWhite:1.0f alpha:0.7f];
    title.shadowOffset = CGSizeMake(0, 1);
    title.textAlignment = NSTextAlignmentCenter;
    title.backgroundColor = [UIColor clearColor];
    title.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    [title sizeToFit];
    title.frame =
        CGRectMake((w - title.frame.size.width) / 2.0f, titleY, title.frame.size.width, title.frame.size.height);

    CGFloat bodyY = titleY + title.frame.size.height + 4.0f;
    UILabel* body = [[UILabel alloc] init];
    body.text = @"Choose the server Siri uses and which plugins answer on "
                @"this device.";
    body.font = [UIFont systemFontOfSize:13.0f];
    body.textColor = [UIColor colorWithRed:0.38f green:0.38f blue:0.42f alpha:1.0f];
    body.shadowColor = [UIColor colorWithWhite:1.0f alpha:0.6f];
    body.shadowOffset = CGSizeMake(0, 1);
    body.textAlignment = NSTextAlignmentCenter;
    body.backgroundColor = [UIColor clearColor];
    body.numberOfLines = 0;
    body.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    CGSize bodyFit = [body sizeThatFits:CGSizeMake(w - 48.0f, 999.0f)];
    body.frame = CGRectMake((w - bodyFit.width) / 2.0f, bodyY, bodyFit.width, bodyFit.height);

    UIView* header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, bodyY + bodyFit.height + 24.0f)];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:iconView];
    [header addSubview:title];
    [header addSubview:body];
    [(id)table setTableHeaderView:header];
}

@end
