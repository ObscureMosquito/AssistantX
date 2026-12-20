#ifndef SFP_FILE_PICKER_H
#define SFP_FILE_PICKER_H

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@interface SFPFilePickerFilter : NSObject
@property (nonatomic, retain) NSArray *allowedExtensions;
@property (nonatomic, retain) NSArray *allowedFilenames;
@property (nonatomic, retain) NSArray *allowedPaths;
@end

@class SFPFilePickerViewController;

@protocol SFPFilePickerDelegate <NSObject>
- (void)filePicker:(SFPFilePickerViewController *)picker didSelectFileAtPath:(NSString *)path;
@optional
- (void)filePickerDidCancel:(SFPFilePickerViewController *)picker;
@end

@interface SFPFilePickerViewController : UITableViewController
- (instancetype)initWithPath:(NSString *)path
                      filter:(SFPFilePickerFilter *)filter
                    delegate:(id<SFPFilePickerDelegate>)delegate;
+ (instancetype)pickerWithFilter:(SFPFilePickerFilter *)filter
                        delegate:(id<SFPFilePickerDelegate>)delegate;
@property (nonatomic, retain) SFPFilePickerFilter *filter;
@property (nonatomic, assign) BOOL showsHiddenFiles;
@property (nonatomic, assign) BOOL showsCancelButton;
@property (nonatomic, assign) BOOL allowsHTTPUpload;
@property (nonatomic, assign) uint16_t httpUploadStartPort;
- (void)reloadDirectory;
- (void)showFromViewController:(UIViewController *)host;
@end

#endif
