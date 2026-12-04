#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import "AXSModelsListController.h"
#import "AXSPrefs.h"
#import "AXModels.h"
#import "Vendor/SFPFilePicker/SFPFilePicker.h"

@interface PSListController (AX)
- (void)reloadSpecifiers;
@end

@interface UITableViewCell (AX)
- (PSSpecifier*)specifier;
@end

@interface AXSModelsListController () <SFPFilePickerDelegate, UIActionSheetDelegate, UIAlertViewDelegate>
@end

@implementation AXSModelsListController {
    BOOL _busy;
    NSString* _added;
    NSString* _pendingPath;
    NSString* _deletingPath;
}

static NSString* AXSModelSize(NSString* path)
{
    NSDictionary* attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
    return [NSString stringWithFormat:@"%.0f MB", [attributes fileSize] / 1000000.0];
}

- (NSArray*)specifiers
{
    if (_specifiers) {
        return _specifiers;
    }

    NSMutableArray* specs = [NSMutableArray array];

    NSArray* languages = [AXModelLanguages() sortedArrayUsingSelector:@selector(caseInsensitiveCompare:)];
    PSSpecifier* installed = [PSSpecifier groupSpecifierWithName:@"Installed"];
    [installed setProperty:languages.count ? @"Siri and dictation each use the model for their language."
                                           : @"No speech models are installed."
                    forKey:@"footerText"];
    [specs addObject:installed];
    for (NSString* code in languages) {
        NSString* path = [AX_MODELS_DIRECTORY
            stringByAppendingPathComponent:[code stringByAppendingPathExtension:AX_MODELS_EXTENSION]];
        PSSpecifier* row = [PSSpecifier preferenceSpecifierNamed:AXSLanguageFullName(code) target:self set:NULL
                                                             get:@selector(readModelState:)
                                                          detail:nil
                                                            cell:PSTitleValueCell
                                                            edit:nil];
        [row setProperty:path forKey:@"axModelPath"];
        [specs addObject:row];
    }

    PSSpecifier* add = [PSSpecifier groupSpecifierWithName:nil];
    [add setProperty:@"Pick an .axm file, or upload one from a computer on the same network. "
                     @"New models take a few seconds to check."
              forKey:@"footerText"];
    [specs addObject:add];
    NSString* title = _busy    ? @"Checking the Model…"
                      : _added ? [NSString stringWithFormat:@"%@ Model Added", AXSLanguageFullName(_added)]
                               : @"Add a Speech Model…";
    PSSpecifier* button = [PSSpecifier preferenceSpecifierNamed:title target:self set:NULL get:NULL detail:nil
                                                           cell:PSButtonCell
                                                           edit:nil];
    button->action = @selector(addModel:);
    if (_busy) {
        [button setProperty:@YES forKey:@"axBusy"];
    }

    [specs addObject:button];

    _specifiers = specs;
    return _specifiers;
}

- (id)readModelState:(PSSpecifier*)spec
{
    NSString* path = [spec propertyForKey:@"axModelPath"];
    return AXModelStateOfPath(path) == AXModelStateReady ? AXSModelSize(path) : @"Add It Again";
}

- (void)axReload
{
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    if (_busy) {
        return;
    }

    AXModelCleanUp();
    [self axReload];
}

- (UITableViewCell*)tableView:(UITableView*)tableView cellForRowAtIndexPath:(NSIndexPath*)indexPath
{
    UITableViewCell* cell = [super tableView:tableView cellForRowAtIndexPath:indexPath];
    PSSpecifier* spec = [cell respondsToSelector:@selector(specifier)] ? [cell specifier] : nil;
    if ([cell.accessoryView isKindOfClass:[UIActivityIndicatorView class]]) {
        cell.accessoryView = nil;
        cell.userInteractionEnabled = YES;
    }

    if ([[spec propertyForKey:@"axBusy"] boolValue]) {
        UIActivityIndicatorView* spinner =
            [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
        [spinner startAnimating];
        cell.accessoryView = spinner;
        cell.userInteractionEnabled = NO;
    } else if ([spec propertyForKey:@"axModelPath"]) {
        cell.selectionStyle = UITableViewCellSelectionStyleBlue;
        cell.userInteractionEnabled = YES;
    }

    return cell;
}

- (void)tableView:(UITableView*)tableView didSelectRowAtIndexPath:(NSIndexPath*)indexPath
{
    UITableViewCell* cell = [tableView cellForRowAtIndexPath:indexPath];
    PSSpecifier* spec = [cell respondsToSelector:@selector(specifier)] ? [cell specifier] : nil;
    NSString* path = [spec propertyForKey:@"axModelPath"];
    if (path && !_busy) {
        [tableView deselectRowAtIndexPath:indexPath animated:YES];
        _deletingPath = path;
        UIActionSheet* sheet =
            [[UIActionSheet alloc] initWithTitle:nil delegate:self cancelButtonTitle:@"Cancel"
                          destructiveButtonTitle:[NSString stringWithFormat:@"Delete %@ Model", [spec name]]
                               otherButtonTitles:nil];
        [sheet showInView:self.view];
        return;
    }

    [super tableView:tableView didSelectRowAtIndexPath:indexPath];
}

- (void)actionSheet:(UIActionSheet*)sheet clickedButtonAtIndex:(NSInteger)index
{
    NSString* path = _deletingPath;
    _deletingPath = nil;
    if (index != sheet.destructiveButtonIndex || !path) {
        return;
    }

    AXModelRemove(path);
    AXSRestartSiri();
    [self axReload];
}

- (void)addModel:(PSSpecifier*)spec
{
    if (_busy) {
        return;
    }

    SFPFilePickerFilter* filter = [[SFPFilePickerFilter alloc] init];
    filter.allowedExtensions = @[ AX_MODELS_EXTENSION ];
    SFPFilePickerViewController* picker = [SFPFilePickerViewController pickerWithFilter:filter delegate:self];
    picker.showsCancelButton = YES;
    picker.allowsHTTPUpload = YES;
    UINavigationController* nav = [[UINavigationController alloc] initWithRootViewController:picker];
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)filePickerDidCancel:(SFPFilePickerViewController*)picker
{
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)filePicker:(SFPFilePickerViewController*)picker didSelectFileAtPath:(NSString*)path
{
    [self dismissViewControllerAnimated:YES completion:nil];
    NSString* code = AXModelLanguageOfPath(path);
    if (!code) {
        [self axShowProblem:@"This file isn't a speech model for this version of "
                            @"AssistantX."];
        return;
    }

    NSString* installed =
        [AX_MODELS_DIRECTORY stringByAppendingPathComponent:[code stringByAppendingPathExtension:AX_MODELS_EXTENSION]];
    if ([[NSFileManager defaultManager] fileExistsAtPath:installed]) {
        _pendingPath = path;
        NSString* name = AXSLanguageFullName(code);
        UIAlertView* alert =
            [[UIAlertView alloc] initWithTitle:[NSString stringWithFormat:@"Replace the %@ Model?", name]
                                       message:[NSString stringWithFormat:@"The speech model installed "
                                                                          @"for %@ is replaced by this one.",
                                                                          name]
                                      delegate:self
                             cancelButtonTitle:@"Cancel"
                             otherButtonTitles:@"Replace", nil];
        [alert show];
        return;
    }

    [self axInstall:path];
}

- (void)alertView:(UIAlertView*)alert clickedButtonAtIndex:(NSInteger)index
{
    NSString* path = _pendingPath;
    _pendingPath = nil;
    if (path && index != alert.cancelButtonIndex) {
        [self axInstall:path];
    }
}

- (void)axSetBusy:(BOOL)busy
{
    _busy = busy;
    self.navigationItem.hidesBackButton = busy;
    UINavigationController* nav = self.navigationController;
    if ([nav respondsToSelector:@selector(interactivePopGestureRecognizer)]) {
        nav.interactivePopGestureRecognizer.enabled = !busy;
    }

    [self axReload];
}

- (void)axInstall:(NSString*)path
{
    _added = nil;
    [self axSetBusy:YES];
    UIApplication* app = [UIApplication sharedApplication];
    __block UIBackgroundTaskIdentifier task = UIBackgroundTaskInvalid;
    task = [app beginBackgroundTaskWithExpirationHandler:^{
        [app endBackgroundTask:task];
        task = UIBackgroundTaskInvalid;
    }];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSString* language = nil;
        NSString* problem = AXModelInstall(path, &language);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!problem) {
                AXSRestartSiri();
                _added = [language copy];
            }

            [self axSetBusy:NO];
            if (problem) {
                [self axShowProblem:problem];
            }

            NSString* shown = _added;
            if (shown) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                    if (_added == shown && !_busy) {
                        _added = nil;
                        [self axReload];
                    }
                });
            }

            if (task != UIBackgroundTaskInvalid) {
                [app endBackgroundTask:task];
                task = UIBackgroundTaskInvalid;
            }
        });
    });
}

- (void)axShowProblem:(NSString*)problem
{
    UIAlertView* alert = [[UIAlertView alloc] initWithTitle:@"Speech Model Not Added" message:problem delegate:nil
                                          cancelButtonTitle:@"OK"
                                          otherButtonTitles:nil];
    [alert show];
}

@end
