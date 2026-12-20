#import "SFPUploadViewController.h"
#import "HTTP/SFHTTPServer.h"

@interface SFPUploadViewController () <SFHTTPServerDelegate>
- (void)_cancelTapped;
- (void)_appendLog:(NSString *)line;
- (void)_dismissSelfAnimated:(BOOL)animated;
- (void)_layoutProgressViews;
- (void)_setUploadProgress:(float)progress;
- (void)_setUploadProgressFromNumber:(NSNumber *)number;
@end

@implementation SFPUploadViewController

- (id)initWithDirectory:(NSString *)directory {
    return [self initWithDirectory:directory startPort:8080];
}

- (id)initWithDirectory:(NSString *)directory startPort:(uint16_t)startPort {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _directory = [directory copy];
        _startPort = startPort ? startPort : 8080;
        _server = [[SFHTTPServer alloc] init];
        self.title = @"HTTP Upload";
    }
    return self;
}

- (void)dealloc {
    [_server stop];
    [_server release];
    [_directory release];
    [_logLabel release];
    [_scrollView release];
    [_bottomBar release];
    [_progressContainer release];
    [_progressView release];
    [_percentLabel release];
    [super dealloc];
}

- (void)loadView {
    CGRect frame = [[UIScreen mainScreen] applicationFrame];

    UIView *root = [[UIView alloc] initWithFrame:frame];
    root.backgroundColor = [UIColor blackColor];
    self.view = root;
    [root release];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.view.backgroundColor = [UIColor blackColor];

    UIBarButtonItem *cancel =
        [[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                       target:self
                                                       action:@selector(_cancelTapped)] autorelease];
    self.navigationItem.leftBarButtonItem = cancel;

    CGRect bounds = self.view.bounds;
    CGFloat barH = 44.0f;

    _scrollView = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, bounds.size.width, bounds.size.height - barH)];
    _scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scrollView.backgroundColor = [UIColor blackColor];
    _scrollView.scrollEnabled = NO;
    _scrollView.showsHorizontalScrollIndicator = NO;
    _scrollView.showsVerticalScrollIndicator = YES;

    if ([_scrollView respondsToSelector:@selector(setAlwaysBounceHorizontal:)]) {
        [_scrollView setAlwaysBounceHorizontal:NO];
    }
    if ([_scrollView respondsToSelector:@selector(setAlwaysBounceVertical:)]) {
        [_scrollView setAlwaysBounceVertical:NO];
    }

    [self.view addSubview:_scrollView];

    _logLabel = [[UILabel alloc] initWithFrame:CGRectMake(8, 8, bounds.size.width - 16, 0)];
    _logLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _logLabel.backgroundColor = [UIColor clearColor];
    _logLabel.textColor = [UIColor whiteColor];
    _logLabel.font = [UIFont fontWithName:@"Courier" size:13.0f];
    if (!_logLabel.font) {
        _logLabel.font = [UIFont systemFontOfSize:13.0f];
    }
    _logLabel.numberOfLines = 0;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    _logLabel.lineBreakMode = (__typeof__(_logLabel.lineBreakMode))UILineBreakModeCharacterWrap;
#pragma clang diagnostic pop
    _logLabel.text = @"";
    [_scrollView addSubview:_logLabel];

    _bottomBar = [[UIToolbar alloc] initWithFrame:CGRectMake(0, bounds.size.height - barH, bounds.size.width, barH)];
    _bottomBar.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    [self.view addSubview:_bottomBar];

    _progressContainer = [[UIView alloc] initWithFrame:CGRectZero];
    _progressContainer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _progressContainer.backgroundColor = [UIColor clearColor];
    [_bottomBar addSubview:_progressContainer];

    _progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleBar];
    _progressView.frame = CGRectZero;
    _progressView.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _progressView.progress = 0.0f;
    [_progressContainer addSubview:_progressView];

    _percentLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _percentLabel.backgroundColor = [UIColor clearColor];
    _percentLabel.textColor = [UIColor whiteColor];
    _percentLabel.font = [UIFont boldSystemFontOfSize:13.0f];
    _percentLabel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    _percentLabel.textAlignment = (__typeof__(_percentLabel.textAlignment))UITextAlignmentRight;
#pragma clang diagnostic pop
    _percentLabel.text = @"0%";
    if ([[[UIDevice currentDevice] systemVersion] floatValue] < 7.0f) {
        _percentLabel.shadowColor = [UIColor colorWithWhite:0.0f alpha:0.5f];
        _percentLabel.shadowOffset = CGSizeMake(0.0f, -1.0f);
    }
    [_bottomBar addSubview:_percentLabel];

    [self _layoutProgressViews];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self _layoutProgressViews];

    if (_server.boundPort != 0) return;

    [self _setUploadProgress:0.0f];

    if ([_server startInDirectory:_directory startPort:_startPort delegate:self]) {
        NSString *ip = [SFHTTPServer localIPAddress];
        if (!ip) ip = @"0.0.0.0";

        NSString *url = [NSString stringWithFormat:@"http://%@:%u",
                         ip, (unsigned)_server.boundPort];
        [self _appendLog:url];
    } else {
        [self _appendLog:@"Failed to start server."];
    }
}

static BOOL SFP_UploadIsPad(void) {
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 30200
    UIDevice *device = [UIDevice currentDevice];
    if ([device respondsToSelector:@selector(userInterfaceIdiom)]) {
        return [device userInterfaceIdiom] == UIUserInterfaceIdiomPad;
    }
#endif
    return NO;
}

- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)orientation {
    return SFP_UploadIsPad() || orientation == UIInterfaceOrientationPortrait;
}

- (BOOL)shouldAutorotate {
    return YES;
}

- (NSUInteger)supportedInterfaceOrientations {
    if (!SFP_UploadIsPad()) return 1 << UIInterfaceOrientationPortrait;
    return (1 << UIInterfaceOrientationPortrait) | (1 << UIInterfaceOrientationPortraitUpsideDown) |
           (1 << UIInterfaceOrientationLandscapeLeft) | (1 << UIInterfaceOrientationLandscapeRight);
}

- (void)willAnimateRotationToInterfaceOrientation:(UIInterfaceOrientation)toInterfaceOrientation
                                         duration:(NSTimeInterval)duration {
    [super willAnimateRotationToInterfaceOrientation:toInterfaceOrientation duration:duration];
    [self _layoutProgressViews];
}

- (void)_cancelTapped {
    [_server stop];
    [self _dismissSelfAnimated:YES];
}

- (void)_dismissSelfAnimated:(BOOL)animated {
    UIViewController *presenter = nil;

    if ([self respondsToSelector:@selector(parentViewController)]) {
        presenter = [self parentViewController];
    }

    if ([self respondsToSelector:@selector(dismissViewControllerAnimated:completion:)]) {
        [self dismissViewControllerAnimated:animated completion:nil];
    } else if (presenter &&
               [presenter respondsToSelector:@selector(dismissModalViewControllerAnimated:)]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        [presenter dismissModalViewControllerAnimated:animated];
#pragma clang diagnostic pop
    } else if (self.navigationController &&
               [self.navigationController respondsToSelector:@selector(dismissModalViewControllerAnimated:)]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        [self.navigationController dismissModalViewControllerAnimated:animated];
#pragma clang diagnostic pop
    }
}

- (void)_layoutProgressViews {
    if (!_bottomBar || !_progressContainer || !_progressView || !_percentLabel) return;

    CGRect bounds = _bottomBar.bounds;
    CGFloat sideInset = 10.0f;
    CGFloat gap = 8.0f;
    CGFloat minimumBarWidth = 60.0f;
    CGFloat availableWidth = bounds.size.width - (sideInset * 2.0f);

    if (availableWidth < 0.0f) {
        availableWidth = 0.0f;
    }

    CGFloat percentWidth = 36.0f;
    CGFloat maxPercentWidth = availableWidth * 0.35f;

    if (maxPercentWidth > 0.0f && percentWidth > maxPercentWidth) {
        percentWidth = maxPercentWidth;
    }

    CGFloat progressWidth = availableWidth - percentWidth - gap;
    if (progressWidth < minimumBarWidth) {
        progressWidth = availableWidth;
        percentWidth = 0.0f;
        gap = 0.0f;
    }

    CGFloat labelHeight = 20.0f;
    CGFloat progressHeight = 9.0f;
    CGFloat labelY = floorf((bounds.size.height - labelHeight) * 0.5f);
    CGFloat progressY = floorf((bounds.size.height - progressHeight) * 0.5f);

    _progressContainer.frame = CGRectMake(sideInset, 0.0f, progressWidth, bounds.size.height);
    _progressView.frame = CGRectMake(0.0f, progressY, progressWidth, progressHeight);
    _percentLabel.frame = CGRectMake(CGRectGetMaxX(_progressContainer.frame) + gap,
                                     labelY,
                                     percentWidth,
                                     labelHeight);
    _percentLabel.hidden = (percentWidth <= 0.0f);
}

- (void)_setUploadProgress:(float)progress {
    if (progress < 0.0f) progress = 0.0f;
    if (progress > 1.0f) progress = 1.0f;

    _percentLabel.text = [NSString stringWithFormat:@"%d%%", (int)(progress * 100.0f + 0.5f)];
    [self _layoutProgressViews];
    [_progressView setProgress:progress];
}

- (void)_appendLog:(NSString *)line {
    if (!line) return;

    NSString *cur = _logLabel.text ? _logLabel.text : @"";
    NSString *next = (cur.length > 0)
                   ? [cur stringByAppendingFormat:@"\n%@", line]
                   : line;
    _logLabel.text = next;

    CGFloat width = _scrollView.bounds.size.width - 16.0f;
    if (width < 1.0f) width = 1.0f;

    CGSize maxSize = CGSizeMake(width, 99999.0f);
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    CGSize fit = [_logLabel.text sizeWithFont:_logLabel.font
                            constrainedToSize:maxSize
                                lineBreakMode:_logLabel.lineBreakMode];
#pragma clang diagnostic pop

    _logLabel.frame = CGRectMake(8, 8, width, fit.height);

    CGFloat contentH = fit.height + 16.0f;
    CGFloat visibleH = _scrollView.bounds.size.height;
    BOOL overflows = (contentH > visibleH);

    if (!overflows) {
        contentH = visibleH;
    }

    _scrollView.contentSize = CGSizeMake(_scrollView.bounds.size.width, contentH);
    _scrollView.scrollEnabled = overflows;

    if ([_scrollView respondsToSelector:@selector(setAlwaysBounceVertical:)]) {
        [_scrollView setAlwaysBounceVertical:NO];
    }
    if ([_scrollView respondsToSelector:@selector(setAlwaysBounceHorizontal:)]) {
        [_scrollView setAlwaysBounceHorizontal:NO];
    }

    if (overflows) {
        CGFloat y = contentH - visibleH;
        [_scrollView setContentOffset:CGPointMake(0, y) animated:NO];
    } else {
        [_scrollView setContentOffset:CGPointZero animated:NO];
    }
}

- (void)httpServer:(SFHTTPServer *)server didLog:(NSString *)message {
    if ([NSThread isMainThread]) {
        [self _appendLog:message];
    } else {
        [self performSelectorOnMainThread:@selector(_appendLog:)
                               withObject:message
                            waitUntilDone:NO];
    }
}

- (void)httpServer:(SFHTTPServer *)server didUpdateUploadProgress:(float)progress {
    if ([NSThread isMainThread]) {
        [self _setUploadProgress:progress];
    } else {
        NSNumber *num = [NSNumber numberWithFloat:progress];
        [self performSelectorOnMainThread:@selector(_setUploadProgressFromNumber:)
                               withObject:num
                            waitUntilDone:NO];
    }
}

- (void)_setUploadProgressFromNumber:(NSNumber *)number {
    [self _setUploadProgress:[number floatValue]];
}

@end
