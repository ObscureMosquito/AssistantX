#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSListItemsController.h>
#import <Preferences/PSSpecifier.h>
#import "AXSServerOptionsListController.h"
#import "AXSPrefs.h"

@interface PSListController (AX)
- (void)reloadSpecifiers;
@end

@interface PSSpecifier (AX)
- (void)setValues:(NSArray*)values titles:(NSArray*)titles shortTitles:(NSArray*)shortTitles;
@end

@interface UITableViewCell (AX)
- (PSSpecifier*)specifier;
- (void)setCellEnabled:(BOOL)enabled;
@end

@implementation AXSServerOptionsListController

- (id)readLocalMode:(PSSpecifier*)spec
{
    return AXSLocalMode();
}

- (void)setLocalMode:(id)value forSpecifier:(PSSpecifier*)spec
{
    AXSPrefSet(AX_SETTING_LOCAL_MODE, value);
}

- (id)readServerRecognition:(PSSpecifier*)spec
{
    if (![AXSLocalMode() isEqualToString:AX_LOCAL_MODE_ALWAYS]) {
        return @YES;
    }

    return @(AXSPrefBool(AX_SETTING_SERVER_RECOGNITION, NO));
}

- (void)setServerRecognition:(id)value forSpecifier:(PSSpecifier*)spec
{
    AXSPrefSet(AX_SETTING_SERVER_RECOGNITION, @([value boolValue]));
}

- (id)readAnswerLocally:(PSSpecifier*)spec
{
    NSString* mode = AXSLocalMode();
    if ([mode isEqualToString:AX_LOCAL_MODE_ALWAYS]) {
        return @YES;
    }

    if ([mode isEqualToString:AX_LOCAL_MODE_NEVER]) {
        return @NO;
    }

    NSString* pid = [spec propertyForKey:@"axPluginID"];
    id chosen = [[AXSPrefs() objectForKey:AX_SETTING_ANSWER_LOCALLY] objectForKey:pid];
    if ([chosen isKindOfClass:[NSNumber class]]) {
        return chosen;
    }

    return [spec propertyForKey:@"axDefault"] ?: @NO;
}

- (void)setAnswerLocally:(id)value forSpecifier:(PSSpecifier*)spec
{
    NSString* pid = [spec propertyForKey:@"axPluginID"];
    NSMutableDictionary* chosen =
        [[AXSPrefs() objectForKey:AX_SETTING_ANSWER_LOCALLY] mutableCopy] ?: [NSMutableDictionary dictionary];
    [chosen setObject:@([value boolValue]) forKey:pid];
    AXSPrefSet(AX_SETTING_ANSWER_LOCALLY, chosen);
}

#ifdef DEBUG
- (id)readLogFile:(PSSpecifier*)spec
{
    return @(AXSPrefBool(AX_SETTING_LOG_FILE, NO));
}

- (void)setLogFile:(id)value forSpecifier:(PSSpecifier*)spec
{
    AXSPrefSet(AX_SETTING_LOG_FILE, @([value boolValue]));
}

- (void)restartSiri:(PSSpecifier*)spec
{
    AXSRestartSiri();
    UIAlertView* alert = [[UIAlertView alloc] initWithTitle:@"Siri Restarted"
                                                    message:@"Siri will restart the next time it is used."
                                                   delegate:nil
                                          cancelButtonTitle:@"OK"
                                          otherButtonTitles:nil];
    [alert show];
}
#endif

- (PSSpecifier*)switchNamed:(NSString*)name get:(SEL)get set:(SEL)set
{
    return [PSSpecifier preferenceSpecifierNamed:name target:self set:set get:get detail:nil cell:PSSwitchCell
                                            edit:nil];
}

- (NSArray*)specifiers
{
    if (_specifiers) {
        return _specifiers;
    }

    NSString* mode = AXSLocalMode();
    BOOL always = [mode isEqualToString:AX_LOCAL_MODE_ALWAYS];
    BOOL fails = [mode isEqualToString:AX_LOCAL_MODE_FAILS];
    BOOL offline = [mode isEqualToString:AX_LOCAL_MODE_OFFLINE];
    BOOL serverAnswers = fails || offline;
    NSMutableArray* specs = [NSMutableArray array];

    PSSpecifier* modeGroup = [PSSpecifier groupSpecifierWithName:@"Answer on This Device"];
    [modeGroup setProperty:always    ? @"Every request is always answered on this device."
                           : fails   ? @"This device only answers when the server fails to recognize the intent."
                           : offline ? @"This device only answers when offline."
                                     : @"Every request is always answered on the server."
                    forKey:@"footerText"];
    [specs addObject:modeGroup];
    PSSpecifier* modeRow = [PSSpecifier preferenceSpecifierNamed:@"Use This Device" target:self
                                                             set:@selector(setLocalMode:forSpecifier:)
                                                             get:@selector(readLocalMode:)
                                                          detail:[PSListItemsController class]
                                                            cell:PSLinkListCell
                                                            edit:nil];
    [modeRow setValues:@[ AX_LOCAL_MODE_ALWAYS, AX_LOCAL_MODE_FAILS, AX_LOCAL_MODE_OFFLINE, AX_LOCAL_MODE_NEVER ]
                titles:@[ @"Always", @"When the Server Fails", @"Only When Offline", @"Never" ]
           shortTitles:@[ @"Always", @"When Server Fails", @"When Offline", @"Never" ]];
    [specs addObject:modeRow];

    PSSpecifier* recognitionGroup = [PSSpecifier groupSpecifierWithName:@"Speech Recognition"];
    [recognitionGroup
        setProperty:always ? @"Uses the server's recognition when it's reachable. Answers still come from this device."
                           : @"The server recognizes speech in this mode."
             forKey:@"footerText"];
    [specs addObject:recognitionGroup];
    PSSpecifier* recognition = [self switchNamed:@"Recognize on Server" get:@selector(readServerRecognition:)
                                             set:@selector(setServerRecognition:forSpecifier:)];
    if (!always) {
        [recognition setProperty:@YES forKey:@"axDisabled"];
    }

    [specs addObject:recognition];

    PSSpecifier* localGroup = [PSSpecifier groupSpecifierWithName:@"Always Answer on This Device"];
    [localGroup setProperty:serverAnswers ? @"These plugins answer on this device even when the server is available."
                            : always      ? @"Every plugin already answers on this device."
                                          : @"Nothing is answered on this device."
                     forKey:@"footerText"];
    [specs addObject:localGroup];
    for (NSDictionary* plugin in AXSInstalledPlugins()) {
        if (AXSPluginRequirement(plugin)) {
            continue;
        }

        PSSpecifier* row = [self switchNamed:[plugin objectForKey:@"AXDisplayName"] get:@selector(readAnswerLocally:)
                                         set:@selector(setAnswerLocally:forSpecifier:)];
        [row setProperty:[plugin objectForKey:@"AXBundleIdentifier"] forKey:@"axPluginID"];
        [row setProperty:@([[plugin objectForKey:@"AXAnswerLocallyByDefault"] boolValue]) forKey:@"axDefault"];
        if (!serverAnswers) {
            [row setProperty:@YES forKey:@"axDisabled"];
        }

        [specs addObject:row];
    }

#ifdef DEBUG
    PSSpecifier* diagnosticsGroup = [PSSpecifier groupSpecifierWithName:@"Diagnostics"];
    [diagnosticsGroup setProperty:@"Saves a log to /var/mobile/Library/Logs/AssistantX." forKey:@"footerText"];
    [specs addObject:diagnosticsGroup];
    [specs addObject:[self switchNamed:@"Write Log File" get:@selector(readLogFile:)
                                   set:@selector(setLogFile:forSpecifier:)]];
    PSSpecifier* restart = [PSSpecifier preferenceSpecifierNamed:@"Restart Siri" target:self set:NULL get:NULL
                                                          detail:nil
                                                            cell:PSButtonCell
                                                            edit:nil];
    restart->action = @selector(restartSiri:);
    [specs addObject:restart];
#endif

    _specifiers = specs;
    return _specifiers;
}

- (id)init
{
    if ((self = [super init])) {
        if ([self respondsToSelector:@selector(setTitle:)]) {
            [self setTitle:@"Server Options"];
        }
    }

    return self;
}

- (void)viewWillAppear:(BOOL)animated
{
    _specifiers = nil;
    [self reloadSpecifiers];
    [super viewWillAppear:animated];
}

- (UITableViewCell*)tableView:(UITableView*)tableView cellForRowAtIndexPath:(NSIndexPath*)indexPath
{
    UITableViewCell* cell = [super tableView:tableView cellForRowAtIndexPath:indexPath];
    PSSpecifier* spec = [cell respondsToSelector:@selector(specifier)] ? [cell specifier] : nil;
    BOOL disabled = [[spec propertyForKey:@"axDisabled"] boolValue];
    if ([cell respondsToSelector:@selector(setCellEnabled:)]) {
        [cell setCellEnabled:!disabled];
    }

    cell.userInteractionEnabled = !disabled;
    cell.textLabel.alpha = disabled ? 0.5f : 1.0f;
    return cell;
}

@end
