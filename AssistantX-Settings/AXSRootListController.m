#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <spawn.h>
#import <sys/wait.h>
#import "AXSRootListController.h"

#define AX_PREFS_PATH  @"/var/mobile/Library/Preferences/com.skyglow.assistantx.plist"
#define AX_PLUGINS_DIR @"/Library/Application Support/AssistantX/Plugins"

@interface PSListController (AX)
- (void)reloadSpecifiers;
@end

@interface UITableViewCell (AX)
- (PSSpecifier *)specifier;
@end

static void AXStateChanged(CFNotificationCenterRef center, void *observer,
                           CFStringRef name, const void *object,
                           CFDictionaryRef userInfo);

@implementation AXSRootListController {
    NSString *_pendingPluginID;
}

- (NSDictionary *)axPrefs {
    return [NSDictionary dictionaryWithContentsOfFile:AX_PREFS_PATH] ?: @{};
}

- (void)axRestartDaemon {
    pid_t pid;
    const char *argv[] = { "killall", "-9", "assistantd", NULL };
    if (posix_spawn(&pid, "/usr/bin/killall", NULL, NULL,
                    (char *const *)argv, NULL) == 0) {
        waitpid(pid, NULL, 0);
    }
}

- (void)axWrite:(NSDictionary *)prefs {
    [prefs writeToFile:AX_PREFS_PATH atomically:YES];
    [self axRestartDaemon];
}

- (void)axReloadFromDisk {
    _specifiers = nil;
    [self reloadSpecifiers];
}

#pragma mark - Switch get/set (healthy plugins only)

- (id)readPluginValue:(PSSpecifier *)spec {
    NSString *pid = [spec propertyForKey:@"axPluginID"];
    id listed = [[self axPrefs][@"PluginsEnabled"] objectForKey:pid];
    return [listed isKindOfClass:[NSNumber class]] ? listed : @YES;
}

- (void)setPluginValue:(id)value forSpecifier:(PSSpecifier *)spec {
    NSString *pid = [spec propertyForKey:@"axPluginID"];
    NSMutableDictionary *prefs = [[self axPrefs] mutableCopy];
    NSMutableDictionary *enabled = [prefs[@"PluginsEnabled"] mutableCopy] ?: [NSMutableDictionary dictionary];
    enabled[pid] = @([value boolValue]);
    prefs[@"PluginsEnabled"] = enabled;
    [self axWrite:prefs];
}

#pragma mark - Crashed rows (no toggle; tap the row to re-enable)

- (void)showCrashAlertForSpecifier:(PSSpecifier *)spec {
    if (_pendingPluginID) return;
    _pendingPluginID = [spec propertyForKey:@"axPluginID"];
    NSString *what = [[spec propertyForKey:@"axCrashed"] isEqualToString:@"load"]
        ? @"crashed while loading, so AssistantX disabled it to keep Siri working."
        : @"crashed while handling a request.";
    UIAlertView *alert = [[UIAlertView alloc]
        initWithTitle:@"Plugin Crashed"
              message:[NSString stringWithFormat:
                          @"This plugin previously %@ Enable it to clear the warning "
                          @"and try it again.", what]
             delegate:self
    cancelButtonTitle:@"Cancel"
    otherButtonTitles:@"Enable", nil];
    [alert show];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    NSString *pid = _pendingPluginID;
    _pendingPluginID = nil;
    if (buttonIndex == alertView.cancelButtonIndex || !pid) return;

    NSMutableDictionary *prefs = [[self axPrefs] mutableCopy];
    NSMutableDictionary *crashed = [prefs[@"PluginsCrashed"] mutableCopy];
    [crashed removeObjectForKey:pid];
    prefs[@"PluginsCrashed"] = crashed;
    NSMutableDictionary *enabled = [prefs[@"PluginsEnabled"] mutableCopy] ?: [NSMutableDictionary dictionary];
    enabled[pid] = @YES;
    prefs[@"PluginsEnabled"] = enabled;
    [self axWrite:prefs];

    _specifiers = nil;
    [self reloadSpecifiers];
}

#pragma mark - Specifiers

- (NSArray *)specifiers {
    if (_specifiers) return _specifiers;

    NSMutableArray *specs = [NSMutableArray array];

    PSSpecifier *pluginsGroup = [PSSpecifier groupSpecifierWithName:@"Plugins"];
    [pluginsGroup setProperty:@"Choose which intents AssistantX responds to. "
                               @"Changes apply when you leave this screen."
                       forKey:@"footerText"];
    [specs addObject:pluginsGroup];

    NSDictionary *crashed = [self axPrefs][@"PluginsCrashed"];
    NSArray *entries = [[NSFileManager defaultManager]
        contentsOfDirectoryAtPath:AX_PLUGINS_DIR error:NULL];
    for (NSString *name in [entries sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)]) {
        if ([name hasPrefix:@"."] || ![[name pathExtension] isEqualToString:@"asxplugin"]) continue;
        NSString *infoPath = [[AX_PLUGINS_DIR stringByAppendingPathComponent:name]
            stringByAppendingPathComponent:@"Info.plist"];
        NSDictionary *meta = [NSDictionary dictionaryWithContentsOfFile:infoPath];
        NSString *pid = meta[@"AXBundleIdentifier"];
        if (!pid || ([meta[@"AXCore"] boolValue] &&
                     [pid hasPrefix:@"com.skyglow.assistantx."])) continue;
        NSString *label = meta[@"AXDisplayName"] ?: name;
        PSSpecifier *row;
        if (crashed[pid]) {
            row = [PSSpecifier preferenceSpecifierNamed:label
                                                 target:self set:NULL get:NULL
                                                 detail:nil cell:PSLinkCell edit:nil];
            [row setProperty:crashed[pid] forKey:@"axCrashed"];
        } else {
            row = [PSSpecifier preferenceSpecifierNamed:label
                                                 target:self
                                                    set:@selector(setPluginValue:forSpecifier:)
                                                    get:@selector(readPluginValue:)
                                                 detail:nil cell:PSSwitchCell edit:nil];
        }
        [row setProperty:pid forKey:@"axPluginID"];
        [specs addObject:row];
    }

    _specifiers = specs;
    return _specifiers;
}

#pragma mark - Crashed row appearance + tap

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [super tableView:tableView cellForRowAtIndexPath:indexPath];
    PSSpecifier *spec = [cell respondsToSelector:@selector(specifier)] ? [cell specifier] : nil;
    if ([spec propertyForKey:@"axCrashed"]) {
        UILabel *warn = [[UILabel alloc] init];
        warn.text = @"⚠️";
        warn.font = [UIFont systemFontOfSize:18.0f];
        warn.backgroundColor = [UIColor clearColor];
        [warn sizeToFit];
        cell.accessoryView = warn;
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.selectionStyle = UITableViewCellSelectionStyleGray;
        cell.userInteractionEnabled = YES;
    }
    return cell;
}

- (NSIndexPath *)tableView:(UITableView *)tableView
  willSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    PSSpecifier *spec = [cell respondsToSelector:@selector(specifier)] ? [cell specifier] : nil;
    return [spec propertyForKey:@"axCrashed"] ? indexPath : nil;
}

- (void)tableView:(UITableView *)tableView
        didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    PSSpecifier *spec = [cell respondsToSelector:@selector(specifier)] ? [cell specifier] : nil;
    if ([spec propertyForKey:@"axCrashed"]) {
        [tableView deselectRowAtIndexPath:indexPath animated:YES];
        [self showCrashAlertForSpecifier:spec];
    }
}

#pragma mark - Header + apply-on-exit

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self axInstallHeader];

    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge const void *)self, AXStateChanged,
        CFSTR("com.skyglow.assistantx.statechanged"), NULL,
        CFNotificationSuspensionBehaviorCoalesce);
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    CFNotificationCenterRemoveObserver(CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge const void *)self,
        CFSTR("com.skyglow.assistantx.statechanged"), NULL);
}

- (UIView *)axTableView {
    if ([self respondsToSelector:@selector(table)]) {
        return [self performSelector:@selector(table)];
    }
    return (UIView *)[self valueForKey:@"_table"];
}

- (void)axInstallHeader {
    UIView *table = [self axTableView];
    if (![table respondsToSelector:@selector(setTableHeaderView:)]) return;
    if ([(id)table tableHeaderView]) return;

    CGFloat w = table.bounds.size.width > 10 ? table.bounds.size.width : 320.0f;
    CGFloat imageSize = 90.0f, topPad = 19.0f;

    UIImageView *iconView = [[UIImageView alloc]
        initWithFrame:CGRectMake((w - imageSize) / 2.0f, topPad, imageSize, imageSize)];
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    iconView.autoresizingMask =
        UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    NSBundle *b = [NSBundle bundleForClass:[self class]];
    NSString *iconPath = [b pathForResource:@"AssistantX" ofType:@"png"];
    UIImage *icon = [UIImage imageWithContentsOfFile:iconPath];
    if (icon) iconView.image = icon;

    CGFloat titleY = topPad + imageSize + 10.0f;
    UILabel *title = [[UILabel alloc] init];
    title.text = @"AssistantX";
    title.font = [UIFont boldSystemFontOfSize:17.0f];
    title.textColor = [UIColor colorWithRed:0.18f green:0.18f blue:0.18f alpha:1.0f];
    title.shadowColor = [UIColor colorWithWhite:1.0f alpha:0.7f];
    title.shadowOffset = CGSizeMake(0, 1);
    title.textAlignment = NSTextAlignmentCenter;
    title.backgroundColor = [UIColor clearColor];
    title.autoresizingMask =
        UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    [title sizeToFit];
    title.frame = CGRectMake((w - title.frame.size.width) / 2.0f, titleY,
                             title.frame.size.width, title.frame.size.height);

    CGFloat bodyY = titleY + title.frame.size.height + 4.0f;
    UILabel *body = [[UILabel alloc] init];
    body.text = @"Toggle which intents AssistantX should respond to and load, unselected ones will not be speech-recognized.";
    body.font = [UIFont systemFontOfSize:13.0f];
    body.textColor = [UIColor colorWithRed:0.38f green:0.38f blue:0.42f alpha:1.0f];
    body.shadowColor = [UIColor colorWithWhite:1.0f alpha:0.6f];
    body.shadowOffset = CGSizeMake(0, 1);
    body.textAlignment = NSTextAlignmentCenter;
    body.backgroundColor = [UIColor clearColor];
    body.numberOfLines = 0;
    body.autoresizingMask =
        UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    CGSize bodyFit = [body sizeThatFits:CGSizeMake(w - 48.0f, 999.0f)];
    body.frame = CGRectMake((w - bodyFit.width) / 2.0f, bodyY, bodyFit.width, bodyFit.height);

    UIView *header = [[UIView alloc]
        initWithFrame:CGRectMake(0, 0, w, bodyY + bodyFit.height + 24.0f)];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:iconView];
    [header addSubview:title];
    [header addSubview:body];
    [(id)table setTableHeaderView:header];
}

@end

static void AXStateChanged(CFNotificationCenterRef center, void *observer,
                           CFStringRef name, const void *object,
                           CFDictionaryRef userInfo) {
    AXSRootListController *self = (__bridge AXSRootListController *)observer;
    dispatch_async(dispatch_get_main_queue(), ^{ [self axReloadFromDisk]; });
}
