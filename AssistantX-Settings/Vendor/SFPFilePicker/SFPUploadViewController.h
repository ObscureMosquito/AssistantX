#import <UIKit/UIKit.h>

@class SFHTTPServer;

@interface SFPUploadViewController : UIViewController {
    SFHTTPServer *_server;
    NSString *_directory;
    uint16_t _startPort;
    UIScrollView *_scrollView;
    UILabel *_logLabel;
    UIToolbar *_bottomBar;
    UIView *_progressContainer;
    UIProgressView *_progressView;
    UILabel *_percentLabel;
}
- (id)initWithDirectory:(NSString *)directory;
@end
