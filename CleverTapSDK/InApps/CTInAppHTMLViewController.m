#import <WebKit/WebKit.h>
#import "CTInAppHTMLViewController.h"
#import "CTInAppDisplayViewControllerPrivate.h"
#import "CleverTapJSInterfacePrivate.h"
#import "CTUIUtils.h"
#import "CTDismissButton.h"

typedef enum {
    kWRSlideStatusNormal = 0,
    kWRSlideStatusLeftExpanded,
    kWRSlideStatusLeftExpanding,
    kWRSlideStatusRightExpanded,
    kWRSlideStatusRightExpanding,
} kWRSlideStatus;

typedef enum {
    WRSlideCellDirectionRight,
    WRSlideCellDirectionLeft,
} WRSlideCellDirection;

#define kMinimumVelocity  webView.frame.size.width*1.5
#define kMinimumPan       60.0
#define kBOUNCE_DISTANCE  0.0

@interface CTInAppHTMLViewController () <WKNavigationDelegate,  UIGestureRecognizerDelegate> {
    WKWebView *webView;
    CTDismissButton *_closeButton;
    UIEdgeInsets _layoutSafeAreaInsets;
    CGFloat _layoutStatusBarHeight;
    kWRSlideStatus _currentStatus;
    CleverTapJSInterface *_jsInterface;
    BOOL _webViewLoaded;
    BOOL _showRequested;
    BOOL _showAnimated;
}

@property(nonatomic, strong, readwrite) NSMutableDictionary *notif;
@property(nonatomic, retain) UIPanGestureRecognizer *panGesture;
@property(nonatomic, assign) CGFloat initialHorizontalCenter;
@property(nonatomic, assign) CGFloat initialTouchPositionX;

@property(nonatomic, assign) WRSlideCellDirection lastDirection;
@property(nonatomic, assign) CGFloat originalCenter;

@property(nonatomic, assign) BOOL revealing;

@end

@implementation CTInAppHTMLViewController

- (instancetype)initWithNotification:(CTInAppNotification *)notification config:(CleverTapInstanceConfig *)config {
    self = [super initWithNotification:notification];
    if (self) {
        _jsInterface = [[CleverTapJSInterface alloc] initWithConfigForInApps:config fromController:self];
        self.shouldPassThroughTouches = (self.notification.position == CLTAP_INAPP_POSITION_TOP || self.notification.position == CLTAP_INAPP_POSITION_BOTTOM);
    }
    return self;
}

- (void)loadView {
    if (self.shouldPassThroughTouches) {
        self.view = [[CTInAppPassThroughView alloc] initWithFrame:[self inAppContainerBounds]];
        CTInAppPassThroughView *view = (CTInAppPassThroughView*)self.view;
        view.delegate = self;
    } else {
        [super loadView];
        // The default view takes the main screen's size, which on multi-display devices
        // (for example a foldable) can differ from the scene the in-app is shown in.
        // Match the container so the web view frame is not stretched by autoresizing later.
        self.view.frame = [self inAppContainerBounds];
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    [self layoutNotification];
}

- (void)layoutNotification {
    if (_jsInterface == nil) {
        // When device is rotated and inapp is closed at same time, cleanupWebViewResources can be called
        // first which makes _jsInterface nil and then layoutNotification is again called.
        // Added this safety check to avoid crash in this race condition as inapp is already dismissed.
        return;
    }
    _currentStatus = kWRSlideStatusNormal;
    
    // control the initial scale of the WKWebView
    NSString *js = @"var meta = document.createElement('meta'); meta.setAttribute('name', 'viewport'); meta.setAttribute('content', 'width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no'); document.getElementsByTagName('head')[0].appendChild(meta);";
    WKUserScript *wkScript = [[WKUserScript alloc] initWithSource:js injectionTime:WKUserScriptInjectionTimeAtDocumentEnd forMainFrameOnly:YES];
    WKUserContentController *wkController = [[WKUserContentController alloc] init];
    [wkController addUserScript:wkScript];
    [wkController addUserScript:_jsInterface.versionScript];
    // HTML ignores the system text size, so the page gets the capped scale to apply itself.
    [wkController addUserScript:_jsInterface.textScaleScript];
    [wkController addScriptMessageHandler:_jsInterface name:@"clevertap"];
    WKWebViewConfiguration *wkConfig = [[WKWebViewConfiguration alloc] init];
    wkConfig.userContentController = wkController;
    wkConfig.allowsInlineMediaPlayback = YES;
    if (@available(iOS 10.0, *)) {
        [wkConfig setMediaTypesRequiringUserActionForPlayback:WKAudiovisualMediaTypeNone];
    } else {
        // Fallback on earlier versions
    }
    webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:wkConfig];
    webView.scrollView.showsHorizontalScrollIndicator = NO;
    webView.scrollView.showsVerticalScrollIndicator = NO;
    // Set translatesAutoresizingMaskIntoConstraints to NO to use Auto Layout
    if ([self isInAppAdvancedBuilder]) {
        webView.translatesAutoresizingMaskIntoConstraints = NO;
    }
    webView.scrollView.scrollEnabled = NO;
    webView.backgroundColor = [UIColor clearColor];
    webView.opaque = NO;
    webView.tag = 188293;
    webView.navigationDelegate = self;
    webView.accessibilityViewIsModal = YES;
    [self.view addSubview:webView];
    
    [self loadWebView];
    if (!self.notification.showClose && self.notification.swipeToDismiss) {
        _panGesture = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(panGestureHandle:)];
        _panGesture.delegate = self;
        [webView addGestureRecognizer:_panGesture];
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    UIContentSizeCategory previous = previousTraitCollection.preferredContentSizeCategory;
    UIContentSizeCategory current = self.traitCollection.preferredContentSizeCategory;
    if (!webView || !previous || [previous isEqualToString:UIContentSizeCategoryUnspecified] || [previous isEqualToString:current]) {
        return;
    }
    // The text size changed while the in-app is on screen. A page that scales its text
    // listens for this event and reads window.cleverTapTextScale again.
    CGFloat scale = [CTUIUtils ct_textScaleCompatibleWithTraitCollection:self.traitCollection];
    NSString *js = [NSString stringWithFormat:@"%@ window.dispatchEvent(new Event('cleverTapTextScaleChange'));",
                    [CleverTapJSInterface textScaleJS:scale]];
    [webView evaluateJavaScript:js completionHandler:nil];
}

- (BOOL)accessibilityPerformEscape {
    // This is needed to dismiss the html web view with 2 finger Z gesture.
    // If html web view doesn't have any cta buttons to close or dismiss button,
    // using 2 finger Z gesture, this method is invoked.
    CTNotificationAction *action = [[CTNotificationAction alloc] initWithCloseAction];
    [self triggerInAppAction:action callToAction: CLTAP_CTA_SWIPE_DISMISS buttonId:nil];
    return YES;
}

- (void)loadWebView {
    CleverTapLogStaticInternal(@"%@: Loading the web view", [self class]);
    
    [self configureWebViewConstraints];
    
    if (self.notification.url) {
        [webView loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:self.notification.url]]];
        webView.navigationDelegate = nil;
    } else{
        [webView loadHTMLString:self.notification.html baseURL:nil];
    }
    
    if (self.notification.darkenScreen) {
        self.view.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.75f];
    }
    
    if ([self isInAppAdvancedBuilder]) {
        [self configureViewAutoresizing];
    } else {
        [self updateWebView];
    }
}

- (void)configureWebViewConstraints {
    if (@available(iOS 11.0, *)) {
        UILayoutGuide *safeArea = self.view.safeAreaLayoutGuide;
        char pos = self.notification.position;
        if ([self isInAppAdvancedBuilder] && (pos == CLTAP_INAPP_POSITION_TOP || pos == CLTAP_INAPP_POSITION_BOTTOM)) {
            
            UIEdgeInsets hostInsets = [self inAppSafeAreaInsets];
            
            webView.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
            
            for (NSString *edge in @[@"topEdgeEffect", @"bottomEdgeEffect"]) {
                if ([webView.scrollView respondsToSelector:NSSelectorFromString(edge)]) {
                    [[webView.scrollView valueForKey:edge] setValue:@YES forKey:@"hidden"];
                }
            }
            CGFloat topInset = (pos == CLTAP_INAPP_POSITION_TOP) ? hostInsets.top : 0;
            // A footer runs to the bottom edge of its window, which sits on the screen edge.
            [NSLayoutConstraint activateConstraints:@[
                [webView.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:topInset],
                [webView.leadingAnchor constraintEqualToAnchor:safeArea.leadingAnchor],
                [webView.trailingAnchor constraintEqualToAnchor:safeArea.trailingAnchor],
                [webView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
            ]];
            return;
        }
        [NSLayoutConstraint activateConstraints:@[
            // Use the safe area layout guide to position the view
            [webView.topAnchor constraintEqualToAnchor: safeArea.topAnchor],
            [webView.leadingAnchor constraintEqualToAnchor: safeArea.leadingAnchor],
            [webView.trailingAnchor constraintEqualToAnchor: safeArea.trailingAnchor],
            [webView.bottomAnchor constraintEqualToAnchor: safeArea.bottomAnchor]
        ]];
    } else {
        // Fallback on earlier versions
        [NSLayoutConstraint activateConstraints:@[
            [webView.topAnchor constraintEqualToAnchor:self.topLayoutGuide.topAnchor],
            [webView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
            [webView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
            [webView.bottomAnchor constraintEqualToAnchor:self.bottomLayoutGuide.bottomAnchor]
        ]];
    }
}

// Added to handle webview for Advanced Builder InApps
- (void)configureViewAutoresizing {
    webView.autoresizingMask = UIViewAutoresizingFlexibleBottomMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleHeight;
    
    self.view.autoresizingMask = UIViewAutoresizingFlexibleBottomMargin |
    UIViewAutoresizingFlexibleHeight | UIViewAutoresizingFlexibleLeftMargin
    | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleWidth;
}

// The close button overhangs the web view's trailing edge. With a strip on either side
// (a closed foldable) keep the whole button on screen and out of the strip. With no side
// inset (a regular iPhone) it does not move.
+ (CGFloat)closeButtonX:(CGFloat)x width:(CGFloat)width containerWidth:(CGFloat)containerWidth leadingInset:(CGFloat)leadingInset trailingInset:(CGFloat)trailingInset {
    if (leadingInset <= 0 && trailingInset <= 0) {
        return x;
    }
    return MIN(x, containerWidth - MAX(trailingInset, 0) - width);
}

// A fixed width wider than the space left beside a side inset would run off the screen
// and take the close button with it. A width that already fits is not changed.
+ (CGFloat)fixedWidth:(CGFloat)width cappedToAvailableWidth:(CGFloat)availableWidth {
    return availableWidth > 0 ? MIN(width, availableWidth) : width;
}

// YES when most of the top safe area is not the status bar. On an unfolded iPhone Duo the
// clock sits in a pill the status bar does not cover (status bar 2, safe area 82), and a
// close button under the pill gets no taps. A notched iPhone's status bar fills most of its
// safe area (54 of 62), so its close button keeps its old place.
+ (BOOL)topSafeAreaIsMostlyOutsideStatusBar:(CGFloat)topInset statusBarHeight:(CGFloat)statusBarHeight {
    return topInset > 0 && statusBarHeight < topInset / 2.0;
}

// The Advanced Builder template paints its overlay on #overlay, which fills the whole
// web view, so a centered Advanced Builder in-app is given the whole screen. Campaigns
// written in the custom HTML editor send format "custom-html" and Advanced Builder ones
// send no format, so custom HTML stays inside the safe area.
- (BOOL)inAppHasOverlay {
    if ([self.notification.jsonDescription[CLTAP_INAPP_FORMAT] isEqual:CLTAP_INAPP_HTML_TYPE]) {
        return NO;
    }
    // only centered AIB has overlay
    return self.notification.position == CLTAP_INAPP_POSITION_CENTER;
}

- (CGFloat)inAppStatusBarHeight {
    UIWindowScene *windowScene = [self presentationScene] ?: [CTUIUtils getKeyWindow].windowScene;
    return windowScene.statusBarManager.statusBarFrame.size.height;
}

- (void)updateWebView {
    CGSize containerSize = [self inAppContainerBounds].size;
    // Keep the web view and close button clear of an inset on one side (the status strip
    // on a closed foldable). Equal side insets (landscape notch) are ignored, as before.
    UIEdgeInsets safeAreaInsets = UIEdgeInsetsZero;
    _layoutSafeAreaInsets = [self inAppSafeAreaInsets];
    safeAreaInsets = [CTInAppDisplayViewController insetsIgnoringEvenSides:_layoutSafeAreaInsets];
    // This runs again from transitionDidSettle, so drop the button from the last run.
    [_closeButton removeFromSuperview];
    _closeButton = nil;
    CGFloat availableWidth = containerSize.width - safeAreaInsets.left - safeAreaInsets.right;
    boolean_t fixedWidth = false, fixedHeight = false;
    BOOL usesSafeAreaHeight = NO;
    CGFloat safeAreaTopInset = 0.0f;

    CGSize size = CGSizeZero;
    if (self.notification.width > 0) {
        // Ignore Constants.INAPP_X_PERCENT
        size.width = [CTInAppHTMLViewController fixedWidth:self.notification.width cappedToAvailableWidth:availableWidth];
        fixedWidth = true;
    } else {
        float percent = self.notification.widthPercent;
        size.width = (CGFloat) ceil(availableWidth * (percent / 100.0f));
    }
    
    if (self.notification.height > 0) {
        // Ignore Constants.INAPP_X_PERCENT
        size.height = self.notification.height;
        fixedHeight = true;
    } else {
        float percent = self.notification.heightPercent;
        if (percent == 100.0 && [self inAppHasOverlay]) {
            // The overlay fills the web view, so the web view covers the whole screen,
            // including the status bar and home indicator areas.
            // The container is the in-app's own scene, which on a foldable can differ from
            // the main screen.
            size.height = (CGFloat) ceil(containerSize.height);
        }
        else if (percent == 100.0) {
            // Get the safe area insets
            UIEdgeInsets safeInsets = UIEdgeInsetsZero;
            if (@available(iOS 11.0, *)) {
                safeInsets = _layoutSafeAreaInsets;
            }
            else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
                safeInsets.top = [CTUIUtils getSharedApplication].statusBarFrame.size.height;
#pragma clang diagnostic pop
            }

            // Calculate safe area height
            CGFloat safeAreaHeight = containerSize.height - safeInsets.top - safeInsets.bottom;

            // Calculate percentage-based height
            size.height = (CGFloat) ceil(safeAreaHeight);
            safeAreaTopInset = safeInsets.top;
            usesSafeAreaHeight = YES;
        }
        else {
            size.height = (CGFloat) ceil(containerSize.height * (percent / 100.0f));
        }
    }
    
    // prevent webview content insets for Cover
    if (@available(iOS 11.0, *)) {
        if (self.notification.heightPercent == 100.0) {
            webView.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        }
    }
    
    CleverTapLogStaticInternal(@"%@: In-app notification size: %f x %f", [self class], size.width, size.height);
    
    CGRect frame = webView.frame;
    frame.size = size;
    webView.autoresizingMask = UIViewAutoresizingNone;
    
    CGSize screenSize = containerSize;
    char pos = self.notification.position;
    CGFloat statusBarFrameHeight = [self inAppStatusBarHeight];
    _layoutStatusBarHeight = statusBarFrameHeight;
    CGFloat statusBarHeight = self.notification.heightPercent == 100.0 ? statusBarFrameHeight : 0.0;
    
    int extra = (int) (self.notification.showClose ? (self.notification.heightPercent == 100.0 ? (CLTAP_INAPP_CLOSE_IV_WIDTH) :  CLTAP_INAPP_CLOSE_IV_WIDTH / 2.0f) : 0.0f);
    switch (pos) {
        case CLTAP_INAPP_POSITION_TOP:
            frame.origin.x = safeAreaInsets.left + (availableWidth - size.width) / 2.0f;//-extra;
            frame.origin.y = 0.0f + extra + 20.0f;
            webView.autoresizingMask = webView.autoresizingMask | UIViewAutoresizingFlexibleBottomMargin;
            break;
        case CLTAP_INAPP_POSITION_LEFT:
            frame.origin.x = safeAreaInsets.left;
            frame.origin.y = (screenSize.height - size.height) / 2.0f;//+extra;
            webView.autoresizingMask = webView.autoresizingMask | UIViewAutoresizingFlexibleRightMargin;
            break;
        case CLTAP_INAPP_POSITION_BOTTOM:
            frame.origin.x = safeAreaInsets.left + (availableWidth - size.width) / 2.0f;//-extra;
            frame.origin.y = screenSize.height - size.height;
            webView.autoresizingMask = webView.autoresizingMask | UIViewAutoresizingFlexibleTopMargin;
            break;
        case CLTAP_INAPP_POSITION_RIGHT:
            frame.origin.x = safeAreaInsets.left + availableWidth - size.width - extra;
            frame.origin.y = (screenSize.height - size.height) / 2.0f;//+extra;
            webView.autoresizingMask = webView.autoresizingMask | UIViewAutoresizingFlexibleLeftMargin;
            break;
        case CLTAP_INAPP_POSITION_CENTER:
            frame.origin.x = safeAreaInsets.left + (availableWidth - size.width) / 2.0f;//-extra;
            // The height already excludes both safe area insets, so centering would
            // split them evenly and push the web view up under the status bar.
            frame.origin.y = usesSafeAreaHeight
                ? safeAreaTopInset
                : (screenSize.height - size.height) / 2.0f;//+extra;
            break;
        default:
            CleverTapLogStaticInternal(@"Unknown position %c", pos);
            return;
    }
    frame.origin.x = frame.origin.x < safeAreaInsets.left ? safeAreaInsets.left : frame.origin.x;
    frame.origin.y = frame.origin.y < 0.0f ? 0.0f : frame.origin.y;
    webView.frame = frame;
    _originalCenter = frame.origin.x + frame.size.width / 2.0f;
    
    self.view.autoresizingMask = UIViewAutoresizingFlexibleBottomMargin |
    UIViewAutoresizingFlexibleHeight | UIViewAutoresizingFlexibleLeftMargin
    | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleWidth;
    
    if (self.notification.showClose) {
        _closeButton = [CTDismissButton new];
        [_closeButton addTarget:self action:@selector(tappedDismiss) forControlEvents:UIControlEventTouchUpInside];
        CGFloat closeButtonY = self.notification.heightPercent == 100.0 ? statusBarHeight : (frame.origin.y - extra);
        // Keep the close button below the top safe area when system UI there would cover it:
        // a full height in-app puts it at the status bar height, and on an unfolded foldable
        // the clock pill sits below the status bar. Otherwise it stays on the web view's corner.
        if (self.notification.heightPercent == 100.0 ||
            [CTInAppHTMLViewController topSafeAreaIsMostlyOutsideStatusBar:safeAreaInsets.top statusBarHeight:statusBarFrameHeight]) {
            closeButtonY = MAX(closeButtonY, safeAreaInsets.top);
        }
        CGFloat closeButtonX = [CTInAppHTMLViewController closeButtonX:frame.origin.x + frame.size.width - extra
                                                                 width:CLTAP_INAPP_CLOSE_IV_WIDTH
                                                        containerWidth:containerSize.width
                                                          leadingInset:safeAreaInsets.left
                                                         trailingInset:safeAreaInsets.right];
        _closeButton.frame = CGRectMake(closeButtonX, closeButtonY, CLTAP_INAPP_CLOSE_IV_WIDTH, CLTAP_INAPP_CLOSE_IV_WIDTH);
        _closeButton.autoresizingMask = UIViewAutoresizingFlexibleBottomMargin | UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin;
        [self.view addSubview:_closeButton];
    }
    if (!fixedWidth) {
        webView.autoresizingMask = webView.autoresizingMask | UIViewAutoresizingFlexibleWidth;
    }
    if (!fixedHeight) {
        webView.autoresizingMask = webView.autoresizingMask | UIViewAutoresizingFlexibleHeight;
    }
}

// Rotating or unfolding a foldable moves the system strip and clock pill, and during the
// transition the app window can still report the old safe area or status bar height.
// Size again if either changed, or the web view and close button end up under them.
- (void)transitionDidSettle {
    if (!webView || [self isInAppAdvancedBuilder]) {
        return;
    }
    if (!UIEdgeInsetsEqualToEdgeInsets(_layoutSafeAreaInsets, [self inAppSafeAreaInsets]) ||
        _layoutStatusBarHeight != [self inAppStatusBarHeight]) {
        [self updateWebView];
    }
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return YES;
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    CleverTapLogStaticInternal(@"%@: Navigation request: %@", [self class], navigationAction.request.URL);
    
    if (navigationAction.request.URL == nil || [[navigationAction.request.URL absoluteString] isEqualToString:@"about:blank"] || [self isInlineMedia:navigationAction.request.URL]) {
        decisionHandler(WKNavigationActionPolicyAllow);
        return;
    }
    
    NSString *urlString = [navigationAction.request.URL absoluteString];
    NSURL *dl = [NSURL URLWithString:urlString];
    NSMutableDictionary *mutableParams = [CTInAppUtils getParametersFromURL:urlString];
    
    // Use the url from the callToAction param to update action
    if (mutableParams[@"deeplink"]) {
        dl = mutableParams[@"deeplink"];
    }
    
    CTNotificationAction *action = [[CTNotificationAction alloc] initWithOpenURL:dl];
    id params = mutableParams[@"params"];
    NSMutableDictionary *extras = [params isKindOfClass:[NSDictionary class]]
        ? [params mutableCopy]
        : [NSMutableDictionary new];
    extras[CLTAP_NOTIFICATION_ID_TAG] = self.notification.campaignId ?: @"";
    extras[CLTAP_PROP_WZRK_CTA] = extras[CLTAP_PROP_WZRK_CTA] ?: @"";
    NSString *deepLink = dl.absoluteString;
    if (deepLink.length > 0) {
        extras[CLTAP_PROP_WZRK_DL] = deepLink;
    }
    [self notifyDelegateActionTriggered:action withExtras:extras];
    [self hide:YES];
    decisionHandler(WKNavigationActionPolicyCancel);
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    _webViewLoaded = YES;
    if (_showRequested) {
        _showRequested = NO;
        [self showFromWindow:_showAnimated];
    }
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if (!_webViewLoaded) {
        [self hide:NO];
    }
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if (!_webViewLoaded) {
        [self hide:NO];
    }
}

- (BOOL)isInlineMedia:(NSURL *)url {
    NSURLComponents *urlComponents = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    NSPredicate *predicate = [NSPredicate predicateWithFormat:@"name=%@", @"playsinline"];
    NSArray *queryItems = urlComponents.queryItems;
    if ([queryItems count] == 0) return NO;
    NSURLQueryItem *queryItem = [[queryItems filteredArrayUsingPredicate:predicate] firstObject];
    NSString *value = queryItem.value;
    return value.boolValue;
    return NO;
}

- (void)panGestureHandle:(UIPanGestureRecognizer *)recognizer {
    //begin pan...
    if (recognizer.state == UIGestureRecognizerStateBegan) {
        self.initialTouchPositionX = [recognizer locationInView:self.view].x;
        self.initialHorizontalCenter = webView.center.x;
    } else if (recognizer.state == UIGestureRecognizerStateChanged) { //status change
        
        CGFloat panAmount = _initialTouchPositionX - [recognizer locationInView:self.view].x;
        CGFloat newCenterPosition = _initialHorizontalCenter - panAmount;
        CGFloat centerX = webView.center.x;
        
        if (centerX > _originalCenter && _currentStatus != kWRSlideStatusLeftExpanding) {
            _currentStatus = kWRSlideStatusLeftExpanding;
        }
        else if (centerX < _originalCenter && _currentStatus != kWRSlideStatusRightExpanding) {
            _currentStatus = kWRSlideStatusRightExpanding;
        }
        
        if (panAmount > 0) {
            _lastDirection = WRSlideCellDirectionLeft;
        }
        else {
            _lastDirection = WRSlideCellDirectionRight;
        }
        
        if (newCenterPosition > self.view.bounds.size.width + webView.bounds.size.width) {
            newCenterPosition = self.view.bounds.size.width + webView.bounds.size.width;
        }
        else if (newCenterPosition < -webView.bounds.size.width) {
            newCenterPosition = -webView.bounds.size.width;
        }
        CGPoint center = webView.center;
        center.x = newCenterPosition;
        webView.layer.position = center;
    }
    else if (recognizer.state == UIGestureRecognizerStateEnded ||
             recognizer.state == UIGestureRecognizerStateCancelled) {
        
        CGPoint translation = [recognizer translationInView:self.view];
        CGFloat velocityX = [recognizer velocityInView:self.view].x;
        
        BOOL isNeedPush = (fabs(velocityX) > kMinimumVelocity);
        
        isNeedPush |= ((_lastDirection == WRSlideCellDirectionLeft && translation.x < -kMinimumPan) ||
                       (_lastDirection == WRSlideCellDirectionRight && translation.x > kMinimumPan));
        
        if (velocityX > 0 && _lastDirection == WRSlideCellDirectionLeft) {
            isNeedPush = NO;
        }
        
        else if (velocityX < 0 && _lastDirection == WRSlideCellDirectionRight) {
            isNeedPush = NO;
        }
        
        if (isNeedPush && !self.revealing) {
            
            if (_lastDirection == WRSlideCellDirectionRight) {
                _currentStatus = kWRSlideStatusLeftExpanding;
            }
            else {
                _currentStatus = kWRSlideStatusRightExpanding;
            }
            [self _slideOutContentViewInDirection:_lastDirection];
            [self _setRevealing:YES];
        }
        else if (self.revealing && translation.x != 0) {
            WRSlideCellDirection direct = _currentStatus == kWRSlideStatusRightExpanding ? WRSlideCellDirectionLeft : WRSlideCellDirectionRight;
            
            [self _slideInContentViewFromDirection:direct];
            [self _setRevealing:NO];
        }
        else if (translation.x != 0) {
            // Figure out which side we've dragged on.
            WRSlideCellDirection finalDir = WRSlideCellDirectionRight;
            if (translation.x < 0)
                finalDir = WRSlideCellDirectionLeft;
            [self _slideInContentViewFromDirection:finalDir];
            [self _setRevealing:NO];
        }
    }
}

- (void)cleanupWebViewResources {
    if (webView) {
        webView.navigationDelegate = nil;
        [webView.configuration.userContentController removeScriptMessageHandlerForName:@"clevertap"];
        
        if (_panGesture) {
            [webView removeGestureRecognizer:_panGesture];
            _panGesture.delegate = nil;
            _panGesture = nil;
        }
        
        [webView removeFromSuperview];
        webView = nil;
    }
    _jsInterface = nil;
}

- (void)dealloc {
    [self cleanupWebViewResources];
}

#pragma mark - Revealing Setter

- (void)setRevealing:(BOOL)revealing {
    if (_revealing == revealing) {
        return;
    }
    [self _setRevealing:revealing];
    
    if (self.revealing) {
        [self _slideOutContentViewInDirection:_lastDirection];
    } else {
        [self _slideInContentViewFromDirection:_lastDirection];
    }
}

- (void)_setRevealing:(BOOL)revealing {
    _revealing = revealing;
}


#pragma mark - ContentView Sliding

- (void)_slideInContentViewFromDirection:(WRSlideCellDirection)direction {
    CGFloat bounceDistance;
    
    if (webView.center.x == _originalCenter)
        return;
    
    switch (direction) {
        case WRSlideCellDirectionRight:
            bounceDistance = kBOUNCE_DISTANCE;
            break;
        case WRSlideCellDirectionLeft:
            bounceDistance = (CGFloat) -kBOUNCE_DISTANCE;
            break;
        default:
            break;
    }
    
    [UIView animateWithDuration:0.1
                          delay:0
                        options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        self->webView.center = CGPointMake(self->_originalCenter, self->webView.center.y);
    }
                     completion:^(BOOL f) {
        [UIView animateWithDuration:0.1 delay:0
                            options:UIViewAnimationOptionCurveEaseOut
                         animations:^{
            self->webView.frame = CGRectOffset(self->webView.frame, bounceDistance, 0);
        }
                         completion:^(BOOL f2) {
            [UIView animateWithDuration:0.1 delay:0
                                options:UIViewAnimationOptionCurveEaseIn
                             animations:^{
                self->webView.frame = CGRectOffset(self->webView.frame, -bounceDistance, 0);
            }
                             completion:^(BOOL f1) {
                self->_currentStatus = kWRSlideStatusNormal;
            }];
        }];
    }];
}

- (void)_slideOutContentViewInDirection:(WRSlideCellDirection)direction; {
    CGFloat newCenterX;
    CGFloat bounceDistance;
    switch (direction) {
        case WRSlideCellDirectionLeft: {
            newCenterX = -webView.bounds.size.width;
            bounceDistance = (CGFloat) -kBOUNCE_DISTANCE;
            _currentStatus = kWRSlideStatusLeftExpanded;
        }
            break;
        case WRSlideCellDirectionRight: {
            newCenterX = self.view.bounds.size.width + webView.bounds.size.width;
            bounceDistance = kBOUNCE_DISTANCE;
            _currentStatus = kWRSlideStatusRightExpanded;
        }
            break;
        default:
            break;
    }
    
    [UIView animateWithDuration:0.1
                          delay:0
                        options:UIViewAnimationOptionCurveEaseOut
                     animations:^{
        self->webView.center = CGPointMake(newCenterX, self->webView.center.y);
    }
                     completion:^(BOOL f) {
        [UIView animateWithDuration:0.1 delay:0
                            options:UIViewAnimationOptionCurveEaseIn
                         animations:^{
            self->webView.frame = CGRectOffset(self->webView.frame, -bounceDistance, 0);
        }
                         completion:^(BOOL f1) {
            [UIView animateWithDuration:0.1 delay:0
                                options:UIViewAnimationOptionCurveEaseIn
                             animations:^{
                self->webView.frame = CGRectOffset(self->webView.frame, bounceDistance, 0);
            }
                             completion:^(BOOL finished) {
                CTNotificationAction *action = [[CTNotificationAction alloc] initWithCloseAction];
                [self triggerInAppAction:action callToAction: CLTAP_CTA_SWIPE_DISMISS buttonId:nil];
            }];
        }];
    }];
}


#pragma mark - UIGestureRecognizerDelegate

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if (gestureRecognizer == _panGesture) {
        UIScrollView *superview = (UIScrollView *) self.view.superview;
        CGPoint translation = [(UIPanGestureRecognizer *) gestureRecognizer translationInView:superview];
        // Make it scrolling horizontally
        return fabs(translation.x) / fabs(translation.y) > 1;
    }
    return YES;
}

- (void)showFromWindow:(BOOL)animated {
    if (!self.notification) return;
    Class windowClass = self.shouldPassThroughTouches ? CTInAppPassThroughWindow.class : UIWindow.class;
    [self initializeWindowOfClass:windowClass animated:animated];
    if (!self.window) {
        return;
    }
    
    self.window.alpha = 0;
    self.window.backgroundColor = [UIColor clearColor];
    self.window.windowLevel = UIWindowLevelNormal;
    self.window.rootViewController = self;
    [self.window setHidden:NO];
    
    void (^completionBlock)(void) = ^ {
        [self handleNotificationDidShow];
    };
    if (animated) {
        [UIView animateWithDuration:0.25 animations:^{
            self.window.alpha = 1.0;
        } completion:^(BOOL finished) {
            completionBlock();
        }];
    } else {
        self.window.alpha = 1.0;
        completionBlock();
    }
}

#pragma mark - Public

- (void)show:(BOOL)animated {
    if (!self.notification.html) return;
    if (!self.notification.url) {
        _showRequested = YES;
        _showAnimated = animated;
        if (_webViewLoaded) {
            _showRequested = NO;
            [self showFromWindow:animated];
        }
    } else {
        [self showFromWindow:animated];
    }
}

- (void)hide:(BOOL)animated {
    [self cleanupWebViewResources];
    [super hideFromWindow:animated];
}

@end
