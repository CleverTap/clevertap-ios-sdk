#import "CTPiPWindowController.h"
#import "CTPiPPayloadModel.h"
#import <QuartzCore/QuartzCore.h>
#import "CTPiPContainerView.h"
#import "CTPiPMediaView.h"
#import "CTInAppDisplayViewControllerPrivate.h"
#import "CTNotificationAction.h"
#import "CTUIUtils.h"
#import "CTUtils.h"
#import "CTConstants.h"

// MARK: - CTPiPPassThroughWindow

/// A UIWindow subclass for the PiP overlay.
///
/// Problem: On iPad with UIWindowScene, when hitTest returns nil for a non-PiP point,
/// UIKit does NOT automatically forward the touch to the next window — it is silently
/// discarded. This means background views (table views, scroll views, buttons) never
/// receive the touch even though the PiP window has no content there.
///
/// Fix: when the touch is NOT over any PiP content (super returns nil), we explicitly
/// look up the correct view in the underlying app window and return it. UIKit then
/// dispatches the UITouch directly to that view, making scroll/tap/etc. work normally.
/// Both windows are full-screen at the same origin so coordinate space is identical —
/// no conversion error occurs.
@interface CTPiPPassThroughWindow : CTInAppPassThroughWindow
@end

@implementation CTPiPPassThroughWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *view = [super hitTest:point withEvent:event];
    // On iPad, UIKit adds internal system subviews to UIWindow (Slide Over /
    // Split View resize handles, etc.) that are full-screen and return non-nil
    // from hitTest even for touches in the transparent area around the PiP.
    // Checking view != nil is therefore not enough to know the touch is on PiP
    // content. We verify the hit view actually belongs to our own PiP hierarchy
    // (is a descendant of the root view controller's view). System views are not.
    if (view != nil && self.rootViewController != nil &&
        [view isDescendantOfView:self.rootViewController.view]) {
        return view; // Touch is genuinely on PiP content — handle normally.
    }
    // Touch is in the transparent area (or landed on a system-managed view).
    // Forward to the app's underlying window so background content stays fully
    // interactive on iPad, where UIWindowScene does not automatically route
    // nil-hitTest touches to other windows.
    for (UIWindow *window in [CTUIUtils getSharedApplication].windows) {
        if (window == self || window.isHidden || window.alpha <= 0) {
            continue;
        }
        CGPoint convertedPoint = [window convertPoint:point fromWindow:self];
        UIView *backgroundView = [window hitTest:convertedPoint withEvent:event];
        if (backgroundView) {
            return backgroundView;
        }
    }
    return nil;
}

@end

// MARK: -

@interface CTPiPWindowController () <CTPiPContainerViewDelegate>
@property (nonatomic, strong) CTPiPPayloadModel *pipPayload;
@property (nonatomic, strong) CTPiPContainerView *containerView;
@property (nonatomic, strong) NSTimer *ttlTimer;
@property (nonatomic, assign) BOOL isVideoPlaying;

@property (nonatomic, weak) UIViewController *sourceViewController;
/// The window the PiP's source screen lived in at launch. Page-switch checks resolve the
/// current top-most controller within THIS window, so another app window merely becoming
/// key does not trigger a false page-switch dismiss while the source screen is still shown.
@property (nonatomic, weak) UIWindow *sourceWindow;
/// Set as soon as hide: begins.
@property (nonatomic, assign) BOOL isHiding;
/// Low-frequency timer that watches for a page switch while the PiP is visible.
@property (nonatomic, strong, nullable) NSTimer *pageSwitchTimer;
/// Guards against running initial layout more than once.
@property (nonatomic, assign) BOOL hasPerformedInitialLayout;
/// Stores the animated flag from show: so viewSafeAreaInsetsDidChange can use it.
@property (nonatomic, assign) BOOL pendingAnimated;
/// Window size the PiP was last positioned for. Layout passes compare against it.
@property (nonatomic, assign) CGSize lastPlacedViewSize;
@end

@implementation CTPiPWindowController

// MARK: - Initialisation

- (instancetype)initWithNotification:(CTInAppNotification *)notification {
    self = [super initWithNotification:notification];
    if (self) {
        _pipPayload = [CTPiPPayloadModel modelFromJSON:notification.jsonDescription];
        _isVideoPlaying = YES;
        // Match CTBaseHeaderFooterViewController: opt into the pass-through mechanism
        // so that CTInAppPassThroughView is used as the root view. On iPad, this is
        // required for background touches to work — the view's delegate callback is
        // wired into the SDK's touch-routing path.
        self.shouldPassThroughTouches = YES;
    }
    return self;
}

// MARK: - View lifecycle

- (void)loadView {
    // Use CTInAppPassThroughView (same root view class as CTBaseHeaderFooterViewController)
    // so that the SDK's touch-routing path is identical to the working banner in-app on iPad.
    CTInAppPassThroughView *root = [[CTInAppPassThroughView alloc] initWithFrame:UIScreen.mainScreen.bounds];
    root.backgroundColor = UIColor.clearColor;
    root.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    root.delegate = self;
    self.view = root;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    if (!self.pipPayload || !self.pipPayload.config) {
        return;
    }
    [self buildContainerView];
}

- (void)buildContainerView {
    CTPiPConfigModel *config = self.pipPayload.config;
    CTPiPMediaModel *media = self.pipPayload.media;

    if (!media) {
        CleverTapLogStaticDebug(@"CTPiPWindowController: no valid media in PiP payload, aborting build.");
        return;
    }

    // Build media view
    CTPiPMediaView *mediaView = [[CTPiPMediaView alloc] initWithMedia:media];
    // Pass pre-loaded data from CTInAppNotification if available (images/GIFs)
    mediaView.preloadedImage = self.notification.inAppImage;
    mediaView.preloadedImageData = self.notification.imageData;

    // Build container
    CTPiPContainerView *container = [[CTPiPContainerView alloc]
                                     initWithConfig:config
                                          showClose:self.pipPayload.showClose
                                          mediaView:mediaView];
    container.delegate = self;
    // Apply the launch-time control visibility for the configured onTap mode before the
    // window becomes visible, so controls never flash in the wrong state during animate-in.
    [container applyInitialControlVisibility];
    [self.view addSubview:container];
    self.containerView = container;
}

// MARK: - Orientation

/// The PiP window turns with the app. layoutForAppOrientation turns the PiP by hand only
/// when the window has not.
/// Always return the full set of orientations the host app supports so the PiP
/// window never forces the background content to rotate to a different orientation.
#if !(TARGET_OS_TV)
- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    UIWindow *window = [CTUIUtils getKeyWindow];
    return [[CTUIUtils getSharedApplication] supportedInterfaceOrientationsForWindow:window];
}
#endif

// MARK: - CTInAppPassThroughViewDelegate

/// Override the base class behaviour: for PiP we want background touches to pass
/// through without dismissing. The base class calls [self hide:NO] here, which
/// is correct for banners but wrong for a persistent floating widget.
- (void)viewWillPassThroughTouch {
    // Intentionally empty — PiP stays visible; touch passes to the app behind it.
}

// MARK: - show / hide

- (void)show:(BOOL)animated {
    [self initializePiPWindow:animated];
}

- (void)initializePiPWindow:(BOOL)animated {
    self.pendingAnimated = animated;

    // Capture the screen the PiP is shown on BEFORE creating the PiP window, while the
    // app's key window is still unambiguous.
    if (self.pipPayload.config.closeOnPageSwitch) {
        self.sourceWindow = [self appKeyWindow];
        self.sourceViewController = [self topMostViewControllerFrom:self.sourceWindow.rootViewController];
    }

    if (@available(iOS 13, *)) {
        NSSet *scenes = [CTUIUtils getSharedApplication].connectedScenes;
        for (UIScene *scene in scenes) {
            if (scene.activationState == UISceneActivationStateForegroundActive
                && [scene isKindOfClass:[UIWindowScene class]]) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                // Use initWithFrame: + windowScene (not initWithWindowScene:).
                // On iPad, initWithWindowScene: creates a fully scene-managed window whose
                // touch routing bypasses hitTest nil returns — taps on the transparent area
                // never reach the underlying app window even when hitTest correctly returns nil.
                // initWithFrame: + .windowScene = attaches to the scene without giving the
                // scene full touch-routing control. This is exactly what
                // CTBaseHeaderFooterViewController does and it works on all devices.
                CTPiPPassThroughWindow *win = [[CTPiPPassThroughWindow alloc]
                                                 initWithFrame:ws.coordinateSpace.bounds];
                win.windowScene = ws;
                self.window = win;
                break;
            }
        }
    }

    if (!self.window) {
        self.window = [[CTPiPPassThroughWindow alloc]
                       initWithFrame:UIScreen.mainScreen.bounds];
    }

    // UIWindowLevelNormal matches CTBaseHeaderFooterViewController. At this level,
    // returning nil from hitTest properly forwards untouched areas to the app window.
    // UIWindowLevelAlert - 1 (1999) is high enough that on iPad the scene intercepts
    // touches before they can fall through to lower windows.
    self.window.windowLevel = UIWindowLevelNormal;
    self.window.backgroundColor = UIColor.clearColor;
    self.window.alpha = 0;
    self.window.rootViewController = self;
    // Showing the window triggers viewDidLoad → buildContainerView, then the system
    // calls viewSafeAreaInsetsDidChange once safe area insets are computed, where
    // we perform the initial placement and start the entry animation.
    [self.window setHidden:NO];
}

/// Override to prevent CTInAppDisplayViewController from calling loadView + viewDidLoad on
/// rotation (which would destroy the PiP container).
- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    // Do NOT call super — the parent class calls loadView + viewDidLoad there,
    // which would tear down and rebuild the entire container view.
    // Layout during the turn can still see the old interface orientation. Place again once it ends.
    __weak typeof(self) weakSelf = self;
    [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        [weakSelf layoutForAppOrientation];
    }];
}

/// Called by the system after safe area insets are established — the correct place
/// to read valid top/bottom insets (Dynamic Island, status bar, home indicator).
- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];

    if (!self.hasPerformedInitialLayout) {
        // On iPad 13" the system can fire this before the view has been laid out,
        // resulting in zero bounds. Skip here and let viewDidLayoutSubviews handle it.
        if (CGSizeEqualToSize(self.view.bounds.size, CGSizeZero)) { return; }
        [self performInitialLayoutAnimated:self.pendingAnimated];
        return;
    }

    // After a rotation or unfold the insets change, and a hand rotation may be left over.
    [self layoutForAppOrientation];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    // Fallback for iPad 13" where viewSafeAreaInsetsDidChange fires before the view
    // has proper bounds. Once layout completes with non-zero bounds, run initial setup.
    if (!self.hasPerformedInitialLayout && !CGSizeEqualToSize(self.view.bounds.size, CGSizeZero)) {
        [self performInitialLayoutAnimated:self.pendingAnimated];
        return;
    }
    // Folding or unfolding a foldable resizes the window without the rotation callbacks
    // the PiP relies on, so it kept the old screen's size, spot and drag limits.
    if (self.hasPerformedInitialLayout && self.containerView &&
        !CGSizeEqualToSize(self.view.bounds.size, CGSizeZero) &&
        !CGSizeEqualToSize(self.view.bounds.size, self.lastPlacedViewSize)) {
        [self layoutForAppOrientation];
    }
}

/// Places the PiP for the window's current size and the app's orientation.
- (void)layoutForAppOrientation {
    CGRect windowBounds = self.view.bounds;
    if (!self.hasPerformedInitialLayout || !self.containerView || CGRectIsEmpty(windowBounds)) {
        return;
    }
    self.lastPlacedViewSize = windowBounds.size;
    UIDeviceOrientation turn = [self handRotationForWindowBounds:windowBounds];
    if (turn != UIDeviceOrientationPortrait || !CGAffineTransformIsIdentity(self.containerView.transform)) {
        // Portrait clears a hand rotation left over from an earlier turn.
        [self.containerView applyDeviceOrientation:turn
                                      windowBounds:windowBounds
                                   safeAreaInsets:self.view.safeAreaInsets];
    } else {
        [self.containerView updateBounds:windowBounds safeAreaInsets:self.view.safeAreaInsets];
    }
}

/// The orientation the app is drawn in. UIDevice also reports turns the app ignores
/// (upside down on iPhone), and following those drew the PiP upside down or sideways.
- (UIInterfaceOrientation)appInterfaceOrientation {
    UIWindowScene *windowScene = self.view.window.windowScene ?: [self presentationScene];
    return windowScene ? windowScene.interfaceOrientation : UIInterfaceOrientationUnknown;
}

/// The hand rotation the PiP needs, as a device orientation, or portrait for none.
/// A window that turned with the app needs none. Only a window left in the other
/// shape is turned by hand to match the app.
- (UIDeviceOrientation)handRotationForWindowBounds:(CGRect)windowBounds {
    // iPad windows always turn with the app, and in Split View a landscape app can have a
    // tall window, which the shape check below would take for one that did not turn.
    if (![self deviceOrientationAppliesToWindow] || [CTUIUtils isUserInterfaceIdiomPad]) {
        return UIDeviceOrientationPortrait;
    }
    UIInterfaceOrientation appOrientation = [self appInterfaceOrientation];
    BOOL isWindowLandscape = windowBounds.size.width > windowBounds.size.height;
    if (!UIInterfaceOrientationIsLandscape(appOrientation) || isWindowLandscape) {
        return UIDeviceOrientationPortrait;
    }
    // Interface landscape left is the device turned to landscape right, and the reverse.
    return appOrientation == UIInterfaceOrientationLandscapeLeft
        ? UIDeviceOrientationLandscapeRight
        : UIDeviceOrientationLandscapeLeft;
}

- (void)performInitialLayoutAnimated:(BOOL)animated {
    self.hasPerformedInitialLayout = YES;

    if (!self.containerView) {
        CleverTapLogStaticDebug(@"CTPiPWindowController: containerView is nil, cannot show PiP.");
        [self hide:NO];
        return;
    }

    self.lastPlacedViewSize = self.view.bounds.size;
    [self.containerView placeInitialPositionInBounds:self.view.bounds
                                     safeAreaInsets:self.view.safeAreaInsets];

    // The window can open before it has turned to the app's orientation, and no
    // rotation callback follows if it never does. Turn the PiP by hand in that case.
    UIDeviceOrientation turn = [self handRotationForWindowBounds:self.view.bounds];
    if (turn != UIDeviceOrientationPortrait) {
        [self.containerView applyDeviceOrientation:turn
                                      windowBounds:self.view.bounds
                                   safeAreaInsets:self.view.safeAreaInsets];
    }

    // Do NOT call animateIn: here. The window stays hidden (alpha = 0) until
    // pipMediaIsReadyToShow fires, so a video that fails never becomes visible.
    [self.containerView.mediaView loadMedia];
}

// MARK: - Animation
- (void)animateIn:(BOOL)animated {
    CTPiPAnimationModel *anim = self.pipPayload.config.animation;
    CTPiPAnimationType type = anim ? anim.type : CTPiPAnimationTypeInstant;

    if (!animated || type == CTPiPAnimationTypeInstant) {
        self.window.alpha = 1.0;
        [self didFinishAnimatingIn];
        return;
    }

    if (type == CTPiPAnimationTypeDissolve) {
        [self applyTimingFunction:anim];
        [UIView animateWithDuration:anim.duration
                         animations:^{ self.window.alpha = 1.0; }
                         completion:^(BOOL f) { [self didFinishAnimatingIn]; }];

    } else if (type == CTPiPAnimationTypeMoveIn) {
        CGRect finalFrame = self.containerView.frame;
        CGRect startFrame = [self startFrameForMoveIn:finalFrame direction:anim.moveInDirection];
        self.containerView.frame = startFrame;
        self.window.alpha = 1.0;

        [self applyTimingFunction:anim];
        [UIView animateWithDuration:anim.duration
                              delay:0
                            options:[self animationOptionsForEasing:anim.easing]
                         animations:^{ self.containerView.frame = finalFrame; }
                         completion:^(BOOL f) { [self didFinishAnimatingIn]; }];
    }
}

/// Returns UIViewAnimationOptions curve flag for non-bezier easings.
- (UIViewAnimationOptions)animationOptionsForEasing:(CTPiPAnimationEasing)easing {
    switch (easing) {
        case CTPiPAnimationEasingLinear:     return UIViewAnimationOptionCurveLinear;
        case CTPiPAnimationEasingEaseIn:     return UIViewAnimationOptionCurveEaseIn;
        case CTPiPAnimationEasingEaseOut:    return UIViewAnimationOptionCurveEaseOut;
        case CTPiPAnimationEasingEaseInOut:
        case CTPiPAnimationEasingCubicBezier:
        default:                             return UIViewAnimationOptionCurveEaseInOut;
    }
}

/// For cubic-bezier easing, sets CATransaction timing function before the UIView animation block.
- (void)applyTimingFunction:(CTPiPAnimationModel *)anim {
    if (anim.easing != CTPiPAnimationEasingCubicBezier) { return; }
    CAMediaTimingFunction *tf = [CAMediaTimingFunction functionWithControlPoints:anim.bezierX1
                                                                                :anim.bezierY1
                                                                                :anim.bezierX2
                                                                                :anim.bezierY2];
    [CATransaction begin];
    [CATransaction setAnimationTimingFunction:tf];
    // CATransaction commit is called after the animation block is set up in animateIn:
    // Use dispatch_async to commit after UIView picks it up.
    dispatch_async(dispatch_get_main_queue(), ^{ [CATransaction commit]; });
}

/// Calculates the off-screen start frame for a move-in animation.
- (CGRect)startFrameForMoveIn:(CGRect)finalFrame direction:(CTPiPMoveInDirection)direction {
    CGFloat x = finalFrame.origin.x;
    CGFloat y = finalFrame.origin.y;
    switch (direction) {
        case CTPiPMoveInDirectionTop:    y = self.view.bounds.size.height; break;
        case CTPiPMoveInDirectionBottom: y = -finalFrame.size.height; break;
        case CTPiPMoveInDirectionLeft:   x = self.view.bounds.size.width; break;
        case CTPiPMoveInDirectionRight:  x = -finalFrame.size.width; break;
    }
    return CGRectMake(x, y, finalFrame.size.width, finalFrame.size.height);
}

- (void)didFinishAnimatingIn {
    if (self.delegate) {
        [self.delegate notificationDidShow:self.notification];
    }
    // The host may dismiss the PiP synchronously from its inAppNotificationDidShow:
    // callback. If so, hide: has already run its teardown — bail out instead of
    // re-adding lifecycle observers and starting the page-switch timer on a
    // dismissing PiP (which would resurrect them and leak the controller via the timer).
    if (self.isHiding) { return; }
    [self announceInAppShown];
    [self observeAppLifecycle];

    // Control visibility is applied at build time (applyInitialControlVisibility) so no
    // launch-time control toggling is needed here regardless of media type.

    // Start watching for a page switch
    if (self.pipPayload.config.closeOnPageSwitch) {
        [self startPageSwitchMonitoring];
    }
}

#pragma mark - Accessibility

// PiP is a persistent, non-modal floating widget (see viewWillPassThroughTouch above),
// so focus should land on the widget itself rather than the full-screen passthrough view.
- (UIView *)accessibilityFocusTarget {
    return self.containerView;
}

- (void)hide:(BOOL)animated {
    self.isHiding = YES;
    [self removeAppLifecycleObservers];
    [self stopPageSwitchMonitoring];
    [self.containerView.mediaView releaseMedia];

    __weak typeof(self) weakSelf = self;
    void (^completion)(void) = ^{
        if (weakSelf.window) {
            [weakSelf.window setHidden:YES];
            weakSelf.window = nil;
        }
        if (weakSelf.delegate && [weakSelf.delegate respondsToSelector:@selector(notificationDidDismiss:fromViewController:)]) {
            [weakSelf.delegate notificationDidDismiss:weakSelf.notification fromViewController:weakSelf];
        }
    };

    if (animated) {
        [UIView animateWithDuration:0.25 animations:^{
            weakSelf.window.alpha = 0;
        } completion:^(BOOL finished) {
            completion();
        }];
    } else {
        completion();
    }
}

// MARK: - App lifecycle (pause/resume video + rotation)

- (void)observeAppLifecycle {
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appDidEnterBackground)
                                                 name:UIApplicationDidEnterBackgroundNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appWillEnterForeground)
                                                 name:UIApplicationWillEnterForegroundNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(deviceOrientationDidChange)
                                                 name:UIDeviceOrientationDidChangeNotification
                                               object:nil];
}

- (void)removeAppLifecycleObservers {
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:UIApplicationDidEnterBackgroundNotification
                                                  object:nil];
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:UIApplicationWillEnterForegroundNotification
                                                  object:nil];
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:UIDeviceOrientationDidChangeNotification
                                                  object:nil];
}

// UIDevice orientation describes the main screen. A foldable's inner screen is a separate
// UIScreen that the system rotates on its own, so turning the PiP by hand there draws it sideways.
- (BOOL)deviceOrientationAppliesToWindow {
    UIScreen *screen = self.view.window.windowScene.screen;
    return screen == nil || screen == [UIScreen mainScreen];
}

- (void)deviceOrientationDidChange {
    UIDeviceOrientation orientation = [UIDevice currentDevice].orientation;
    if (!UIDeviceOrientationIsValidInterfaceOrientation(orientation)) { return; }
    if (!self.hasPerformedInitialLayout || !self.containerView) { return; }

    // Only a trigger: the PiP follows the app's orientation, not this one. The notification
    // fires before UIKit rotates the window, so wait a run-loop turn. A window that never
    // turns gets no rotation callback, so this is what updates its hand rotation.
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf layoutForAppOrientation];
    });
}

- (void)appDidEnterBackground {
    [self.containerView.mediaView pause];
}

- (void)appWillEnterForeground {
    if (self.isVideoPlaying) {
        [self.containerView.mediaView play];
    }
}

// MARK: - CTPiPContainerViewDelegate

- (void)pipContainerDidTapClose {
    [self triggerCloseActionWithCallToAction:CLTAP_CTA_DISMISS_BUTTON
                                   elementId:CLTAP_INAPP_ELEMENT_CLOSE_BUTTON];
    [self hide:YES];
}

- (void)pipContainerIsReadyToShow {
    if (self.pipPayload.config.closeOnPageSwitch &&
        (!self.sourceViewController || self.sourceViewController.viewIfLoaded.window == nil)) {
        [self hide:NO];
        return;
    }
    [self animateIn:self.pendingAnimated];
}

- (void)pipContainerDidFailToLoad {
    CleverTapLogStaticDebug(@"%@: Not showing PiP InApp %@ because media failed to load.", self, self.notification.campaignId);
    [self hide:NO];
}

- (void)pipContainerDidTapCTA {
    CTPiPOnClickModel *onClick = self.pipPayload.config.onClick;
    if (!onClick) {
        [self hide:YES];
        return;
    }
    [self executeCTAWithOnClick:onClick];
}

- (void)pipContainerDidTapMute {
    [self.containerView.mediaView toggleMute];
    BOOL isMuted = self.containerView.mediaView.isMuted;
    [self.containerView.controlsView updateMuteButtonMuted:isMuted];
}

- (void)pipContainerDidTapPlayPause {
    if (self.isVideoPlaying) {
        [self.containerView.mediaView pause];
        self.isVideoPlaying = NO;
    } else {
        [self.containerView.mediaView play];
        self.isVideoPlaying = YES;
    }
    [self.containerView.controlsView updatePlayPauseButtonPlaying:self.isVideoPlaying];
}

- (void)pipContainerDidToggleExpand:(BOOL)isExpanded {
    // Drag is disabled in expanded state (container handles internally)
}

// MARK: - CTA Execution

- (void)executeCTAWithOnClick:(CTPiPOnClickModel *)onClick {
    // Record clicked event via the shared choke point so the Split of Clicks
    CTNotificationAction *action = [self actionForOnClick:onClick];
    if (action) {
        NSMutableDictionary *extras = [NSMutableDictionary new];
        extras[CLTAP_NOTIFICATION_ID_TAG] = self.notification.campaignId ?: @"";
        extras[CLTAP_PROP_WZRK_ELEMENT_ID] = @"button-cta";
        if (action.actionURL) {
            extras[CLTAP_PROP_WZRK_DL] = action.actionURL.absoluteString;
        }
        if (onClick.c2a) {
            extras[CLTAP_PROP_WZRK_CTA] = onClick.c2a;
        }
        [self notifyDelegateActionTriggered:action withExtras:extras];
    }

    // Always close PiP after any CTA tap — do not rely on the close flag in the payload.
    [self hide:YES];
}

- (nullable CTNotificationAction *)actionForOnClick:(CTPiPOnClickModel *)onClick {
    switch (onClick.type) {
        case CTPiPOnClickActionTypeClose:
            return [[CTNotificationAction alloc] initWithCloseAction];
        case CTPiPOnClickActionTypeURL: {
            NSString *urlString = onClick.iosURL;
            if (urlString.length > 0) {
                NSURL *url = [NSURL URLWithString:urlString];
                if (url) return [[CTNotificationAction alloc] initWithOpenURL:url];
            }
            return [[CTNotificationAction alloc] initWithCloseAction];
        }
        case CTPiPOnClickActionTypeKV: {
            NSDictionary *json = @{@"type": @"kv", @"kv": onClick.kv ?: @{}};
            return [[CTNotificationAction alloc] initWithJSON:json];
        }
        case CTPiPOnClickActionTypeCustomCode: {
            // Pass the raw onClick JSON directly to CTNotificationAction. It already
            // contains "type": "custom-code" which satisfies CTCustomTemplateInAppData's
            // createWithJSON: check, plus "templateName" and "vars" for the template.
            if (onClick.rawJSON) {
                return [[CTNotificationAction alloc] initWithJSON:onClick.rawJSON];
            }
            return nil;
        }
        case CTPiPOnClickActionTypeUnknown:
            return nil;
    }
}

// MARK: - Page-switch monitoring (closeOnPageSwitch)

/// The app's foreground key window, resolved via the active UIWindowScene (not the
/// deprecated UIApplication.windows), and never the PiP's own window.
- (nullable UIWindow *)appKeyWindow {
    UIWindow *fallback = nil;
    for (UIScene *scene in [CTUIUtils getSharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) { continue; }
        if (scene.activationState != UISceneActivationStateForegroundActive) { continue; }
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
            if (w == self.window) { continue; }
            if (w.isKeyWindow) { return w; }
            if (!fallback && !w.isHidden && w.alpha > 0) { fallback = w; }
        }
    }
    return fallback;
}

- (nullable UIViewController *)topMostViewControllerFrom:(nullable UIViewController *)vc {
    if (!vc) { return nil; }
    if (vc.presentedViewController) {
        return [self topMostViewControllerFrom:vc.presentedViewController];
    }
    if ([vc isKindOfClass:[UINavigationController class]]) {
        UIViewController *top = [(UINavigationController *)vc topViewController];
        if (top) { return [self topMostViewControllerFrom:top]; }
    }
    if ([vc isKindOfClass:[UITabBarController class]]) {
        UIViewController *selected = [(UITabBarController *)vc selectedViewController];
        if (selected) { return [self topMostViewControllerFrom:selected]; }
    }
    return vc;
}

- (void)startPageSwitchMonitoring {
    [self stopPageSwitchMonitoring];
    // If the user navigated away before the PiP finished appearing (e.g. during a long
    // entry animation), the source screen is already gone. Close the PiP silently — no
    // page-switch click event — instead of leaving it unmonitored on every later screen.
    if (!self.sourceViewController || self.sourceViewController.viewIfLoaded.window == nil) {
        [self hide:NO];
        return;
    }
    __weak typeof(self) weakSelf = self;
    self.pageSwitchTimer = [NSTimer scheduledTimerWithTimeInterval:0.3
                                                           repeats:YES
                                                             block:^(NSTimer *timer) {
        [weakSelf checkForPageSwitch];
    }];
}

/// Dismiss the PiP when the user navigates away from the screen it was shown on:
///  - the source screen left the window hierarchy (push / tab switch / full-screen present), or
///  - a different screen is now on top of it — including a page presented modally (card /
///    sheet / full-screen) over the source.
- (void)checkForPageSwitch {
    UIViewController *source = self.sourceViewController;
    if (!source || source.viewIfLoaded.window == nil) {
        [self dismissForPageSwitch];
        return;
    }
    // Resolve the current top-most controller WITHIN the window the source lived in, not
    // whichever window is key now.
    UIViewController *top = [self topMostViewControllerFrom:self.sourceWindow.rootViewController];
    if (top && top != source) {
        [self dismissForPageSwitch];
    }
}

- (void)dismissForPageSwitch {
    [self stopPageSwitchMonitoring];
    // Distinct dismiss reason so reporting can tell this apart from a user-initiated close.
    [self triggerCloseActionWithCallToAction:CLTAP_CTA_DISMISS_PIP_PAGE_SWITCH
                                   elementId:CLTAP_INAPP_ELEMENT_PAGE_SWITCH];
    [self hide:YES];
}

- (void)stopPageSwitchMonitoring {
    [self.pageSwitchTimer invalidate];
    self.pageSwitchTimer = nil;
}

// MARK: - Dealloc

- (void)dealloc {
    [self removeAppLifecycleObservers];
    [self stopPageSwitchMonitoring];
}

@end
