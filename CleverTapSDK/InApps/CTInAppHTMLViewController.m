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

// Gap between the top/right safe-area edge and the dismiss button on a
// full-screen in-app, so it never sits under the status bar / Dynamic Island.
#define kCTFullScreenDismissPadding 8.0f

// How far an element may reach into a safe-area inset and still count as clear
// of it. A creative positions its elements as percentages of the screen, so the
// same creative lands a point or two higher on a shorter screen; without this a
// rounding difference of that size would move its whole content down by the
// full inset on one device and not on another.
#define kCTSafeAreaIntrusionTolerance 4.0f
// A rotation changes the safe-area inset before WebKit has relaid the document
// out at the new size, so the page-side routine asks again on this cadence
// until the document reports the web view's size. It gives up after this many
// tries rather than keep scheduling work for a document that will never match
// it - a quirks mode page, say, whose documentElement reports its own content
// height rather than the viewport.
#define kCTSafeAreaSettleRetryDelayMs 32
#define kCTSafeAreaSettleMaxRetries 32

// id of the layer the in-app builder puts a creative's text, images and buttons
// in. It is a sibling of #backgroundImage and #backgroundColor inside #content,
// so moving it leaves the background running edge to edge.
#define kCTCreativeElementsContainerId @"elementsContainer"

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
    // Reuse the creative's own viewport meta if it has one. Appending a second
    // meta leaves the first one in charge, so viewport-fit=cover is ignored and
    // every env(safe-area-inset-*) in the page resolves to 0.
    NSString *js = @"var meta = document.querySelector('meta[name=viewport]');"
    "if (!meta) {"
    "  meta = document.createElement('meta');"
    "  meta.setAttribute('name', 'viewport');"
    "  document.getElementsByTagName('head')[0].appendChild(meta);"
    "}"
    "meta.setAttribute('content', 'width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no, viewport-fit=cover');";
    WKUserScript *wkScript = [[WKUserScript alloc] initWithSource:js injectionTime:WKUserScriptInjectionTimeAtDocumentEnd forMainFrameOnly:YES];
    WKUserContentController *wkController = [[WKUserContentController alloc] init];
    [wkController addUserScript:wkScript];

    [wkController addUserScript:_jsInterface.versionScript];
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

- (BOOL)accessibilityPerformEscape {
    // This is needed to dismiss the html web view with 2 finger Z gesture.
    // If html web view doesn't have any cta buttons to close or dismiss button,
    // using 2 finger Z gesture, this method is invoked.
    CTNotificationAction *action = [[CTNotificationAction alloc] initWithCloseAction];
    [self triggerInAppAction:action callToAction: CLTAP_CTA_SWIPE_DISMISS buttonId:nil];
    return YES;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    // Insets change on rotation and when a foldable changes screen, so the
    // page needs the new values.
    [self pushSafeAreaInsetsToWebView];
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
        // configureWebViewConstraints pins the advanced-builder web view to the
        // full screen, so the SDK dismiss button has to be placed itself -
        // updateWebView, which normally does it, does not run on this path.
        // A header or a footer keeps its close button on its own card, placed by
        // updateWebView, so only a full-bleed creative gets the screen-pinned one.
        if (self.notification.showClose && [self isFullBleedAdvancedBuilder]) {
            [self addFullScreenDismissButton];
        }
    } else {
        [self updateWebView];
    }
}

// Publishes the safe-area insets to the page as CSS custom properties:
//   --ct-safe-area-inset-top / -right / -bottom / -left
// so a creative can keep its content and its own close button clear of the
// status bar, Dynamic Island and home indicator while the in-app itself runs
// edge to edge. The values are the web view's real insets in CSS pixels.
//
// This does not use env(safe-area-inset-*): WebKit decides whether those
// resolve when it parses the viewport meta in the document head, and the SDK
// only gets to touch that meta at document end, so env() stays 0 no matter what
// viewport-fit says.
//
// It also moves the creative's own content clear of those overlays, so
// creatives authored before the custom properties existed are correct without
// being re-published. Two things are moved:
//
//   - #elementsContainer, the layer the builder puts a creative's text, images
//     and buttons in, and only when one of them would otherwise be covered.
//     Its top is pushed down to the safe-area inset and its height reduced to
//     match, so the content starts below the status bar and still ends at the
//     bottom edge. It is only this layer: #backgroundImage and #backgroundColor
//     are siblings of it, left untouched, so the background still runs from the
//     top edge to the bottom edge exactly as the payload draws it.
//
//   - #dismissButton, out from under the status bar, the Dynamic Island and
//     the landscape notch.
//
// The nudge is the smallest shift that clears the inset, plus the same padding
// the SDK's own full-screen dismiss button uses, so the two agree. It is a
// transform rather than a margin or an offset: the creative may anchor the
// button with top/left or with bottom/right, and only a transform moves the box
// whichever it is. Any transform the creative already had is kept and composed
// with, cached on the element the first time so repeated runs stay stable.
//
// The measuring runs in the page and re-runs on the page's own resize event. A
// rotation changes the insets before WebKit has relaid the document out at the
// new width, so measuring at push time alone would read the old layout.
// YES only for an in-app whose view is the whole screen. An in-app that asks
// for part of the screen - an advanced-builder card positioned at the top or
// the bottom, or any HTML in-app under 100% height - gets a window the size of
// that card, so its view is smaller and this is NO. A centred advanced-builder
// card does get a full-screen window, so this is YES for it and the page-side
// check is what rules it out.
- (BOOL)coversWholeScreen {
    CGSize container = [self inAppContainerBounds].size;
    CGSize mine = self.view.bounds.size;
    return fabs(container.width - mine.width) < 1.0 && fabs(container.height - mine.height) < 1.0;
}

// A top or bottom in-app: an advanced-builder header or footer, or a legacy
// custom-HTML banner. It asks for part of the screen, so it gets a window the
// size of its own card, which updateWebView and configureWebViewConstraints
// already place clear of the system UI. Nothing inside it needs the safe-area
// treatment, and applying it shifts the creative's own elements by an inset the
// card never had.
- (BOOL)isHeaderOrFooterInApp {
    char pos = self.notification.position;
    return pos == CLTAP_INAPP_POSITION_TOP || pos == CLTAP_INAPP_POSITION_BOTTOM;
}

// An advanced-builder in-app whose creative is meant to fill the screen behind
// its content. A header or a footer asks for part of the screen and is sized by
// its own branch in configureWebViewConstraints, which pins it to the safe area
// on the sides and to the status bar or the screen edge at top and bottom; it
// must not be given the full-bleed treatment below.
// A URL in-app is excluded as well. Its document is fetched from the network,
// so the navigation delegate is cleared in loadWebView and the page-side
// routine never gets installed in the document that ends up on screen; a remote
// page has no elements container for it to move either. Pinning that web view
// to the screen edges would drop the safe area without putting anything in its
// place, so it keeps the safe-area constraints it has always had.
// Whether the in-app is held inside the safe areas, which is what safeArea
// none asks for. It applies in portrait only. In landscape the system UI sits
// at the sides rather than above and below, so there is little to avoid at the
// top and bottom, and holding the in-app inside the safe area there leaves it
// floating in a band across the middle of the screen. Every mode therefore
// renders the same way in landscape: the creative keeps the whole window, as
// content and full already did.
- (BOOL)keepsInsideSafeArea {
    if (self.notification.safeArea != CTInAppSafeAreaModeNone) return NO;
    CGSize container = [self inAppContainerBounds].size;
    return container.height >= container.width;
}

// An in-app held inside the safe areas is excluded too: it keeps the safe-area
// constraints rather than being pinned to the screen edges.
- (BOOL)isFullBleedAdvancedBuilder {
    return [self isInAppAdvancedBuilder]
        && ![self isHeaderOrFooterInApp]
        && self.notification.url == nil
        && ![self keepsInsideSafeArea];
}

- (void)pushSafeAreaInsetsToWebView {
    if (!webView) return;
    // A header or a footer is already placed clear of the system UI by the SDK,
    // and the test below cannot tell a screen-filling creative from a card.
    // Leave the page untouched rather than let the page-side routine decide.
    if ([self isHeaderOrFooterInApp]) return;

    UIEdgeInsets insets = webView.safeAreaInsets;
    // A centred advanced-builder in-app of any aspect ratio gets a full-screen
    // window too, so this alone does not mean the creative is full-screen - the
    // page checks that its own box fills the view as well.
    BOOL ownsScreen = [self coversWholeScreen];

    // Only the top inset is handled, and only when something is actually under
    // it. The leading and trailing insets are left alone on purpose: in
    // landscape the top inset is zero, so the rule below resolves to a no-op
    // and the creative's box is never touched. Insetting the sides there would
    // narrow the layer, and the builder's own script - which derives every
    // element's pixel size from that layer - would redraw against a box that is
    // still settling and write a wrong size, which is what collapsed the
    // creative's close button into a flat bar.
    NSString *js = [NSString stringWithFormat:
                    @"(function(){try{"
                    "var s=document.documentElement.style;"
                    "s.setProperty('--ct-safe-area-inset-top','%.0fpx');"
                    // The other three are published for the creative to use,
                    // which is the whole of what the SDK does in full mode. No
                    // rule in this file reads them: only the top inset moves
                    // anything, and only in content mode.
                    "s.setProperty('--ct-safe-area-inset-right','%.0fpx');"
                    "s.setProperty('--ct-safe-area-inset-bottom','%.0fpx');"
                    "s.setProperty('--ct-safe-area-inset-left','%.0fpx');"
                    "s.setProperty('--ct-inapp-fullscreen','%d');"
                    // 0 content, 1 full, 2 none - see CTInAppSafeAreaMode.
                    "s.setProperty('--ct-safe-area-mode','%d');"
                    "s.setProperty('--ct-view-w','%.0f');"
                    "s.setProperty('--ct-view-h','%.0f');"
                    // Every push is a fresh chance to settle: drop a chain
                    // still waiting on the previous size and give the routine
                    // its full budget again.
                    "window.__ctSafeAreaTries=0;"
                    "if(window.__ctSafeAreaTimer){"
                    "clearTimeout(window.__ctSafeAreaTimer);"
                    "window.__ctSafeAreaTimer=0;}"
                    // The content layer is moved by a stylesheet rule rather
                    // than by setting its style here: the creative's own script
                    // writes width/height straight onto the element whenever the
                    // layout changes, and that inline write would replace an
                    // inline rule of ours. An !important rule in a stylesheet
                    // outranks an inline declaration that is not itself
                    // !important, so this one holds whatever the creative does.
                    //
                    // top and height move together: the layer starts at the
                    // inset and still ends at the bottom edge, so the content
                    // clears the status bar and nothing is pushed off the
                    // bottom. Moving the top without shortening the layer would
                    // carry the bottom of the creative past the screen edge.
                    //
                    // The layer is positioned rather than left in flow because
                    // #content centres its children: a layer made shorter by
                    // the inset would be centred in what is left and end up
                    // half the inset too low.
                    "if(!document.getElementById('ct-safe-area-style')){"
                    "var y=document.createElement('style');y.id='ct-safe-area-style';"
                    "y.textContent='html[data-ct-safe-area] #%@{"
                    "position:absolute!important;"
                    "top:var(--ct-safe-area-inset-top,0px)!important;"
                    "height:calc(100%% - var(--ct-safe-area-inset-top,0px))!important;}';"
                    "(document.head||document.documentElement).appendChild(y);}"
                    "if(!window.__ctApplySafeArea){"
                    "window.__ctApplySafeArea=function(){"
                    "if(window.__ctSafeAreaBusy)return;"
                    "window.__ctSafeAreaBusy=1;try{"
                    "var v=getComputedStyle(document.documentElement);"
                    "var g=function(n){return parseFloat(v.getPropertyValue(n))||0;};"
                    "var t=g('--ct-safe-area-inset-top');"
                    "var de=document.documentElement;"
                    "var ec=document.getElementById('%@');"
                    // Only a full-screen builder creative under a real top
                    // inset is ever moved. Everything else - a card, a creative
                    // with no elements container, and landscape, where the top
                    // inset is zero on every phone the SDK supports - is left
                    // exactly as the creative drew it. This is decided before
                    // the settle guard below, so a document that can never need
                    // the treatment never schedules any work at all.
                    //
                    // The mode is read here rather than natively so it sits
                    // beside the full-screen test it qualifies. Only content
                    // moves anything: full leaves the creative exactly as it is,
                    // and none never reaches the system UI to begin with, since
                    // the web view is sized to the safe area. Because this gate
                    // already requires the creative to fill the screen, the key
                    // changes nothing for a header, a footer or a card.
                    "if(!(t>0&&ec&&g('--ct-inapp-fullscreen')===1&&"
                    "g('--ct-safe-area-mode')===0)){"
                    "de.removeAttribute('data-ct-safe-area');return;}"
                    // A rotation changes the inset before WebKit has relaid the
                    // document out at the new width, so a run here can see the
                    // new inset against the old layout. Decide only once the
                    // document reports the size the web view actually has, and
                    // ask again shortly if it does not yet. One timer, replaced
                    // each time, and a capped number of tries: a document whose
                    // size will never match the view then costs a short burst
                    // rather than a chain that forks on every callback.
                    "var vw=g('--ct-view-w'),vh=g('--ct-view-h');"
                    "if(vw>0&&vh>0&&(Math.abs(de.clientWidth-vw)>1||"
                    "Math.abs(de.clientHeight-vh)>1)){"
                    "var n=window.__ctSafeAreaTries||0;"
                    "if(n<%d){window.__ctSafeAreaTries=n+1;"
                    "if(window.__ctSafeAreaTimer)"
                    "clearTimeout(window.__ctSafeAreaTimer);"
                    "window.__ctSafeAreaTimer=setTimeout(function(){"
                    "window.__ctSafeAreaTimer=0;window.__ctApplySafeArea();}"
                    ",%d);}"
                    "return;}"
                    "window.__ctSafeAreaTries=0;"
                    // The layer is moved only when something it holds would
                    // otherwise sit under the status bar. A creative whose
                    // elements already clear the inset is left exactly where it
                    // was drawn.
                    "de.removeAttribute('data-ct-safe-area');"
                    "void ec.offsetHeight;"
                    "var mt=1e9;"
                    "for(var i=0;i<ec.children.length;i++){"
                    "var k=ec.children[i],kr=k.getBoundingClientRect();"
                    "if(kr.width<1||kr.height<1)continue;"
                    "if(kr.top<mt)mt=kr.top;}"
                    "if(mt<t-%.0f){de.setAttribute('data-ct-safe-area','');}"
                    "}catch(e){}finally{window.__ctSafeAreaBusy=0;}};"
                    "window.addEventListener('resize',window.__ctApplySafeArea);"
                    "}"
                    // The creative sizes its own box after the page loads and
                    // again whenever its script decides the layout changed, and
                    // neither shows up as a window resize. Watching the two
                    // boxes catches it.
                    "if(!window.__ctSafeAreaObs&&window.ResizeObserver){"
                    "var oe=document.getElementById('%@');"
                    "if(oe){window.__ctSafeAreaObs=new ResizeObserver(function(){"
                    "if(!window.__ctSafeAreaBusy)window.__ctApplySafeArea();});"
                    "window.__ctSafeAreaObs.observe(oe);"
                    "if(oe.parentElement)window.__ctSafeAreaObs.observe(oe.parentElement);}}"
                    "window.__ctApplySafeArea();"
                    "}catch(e){}})()",
                    insets.top, insets.right, insets.bottom, insets.left,
                    ownsScreen ? 1 : 0,
                    (int)self.notification.safeArea,
                    webView.bounds.size.width, webView.bounds.size.height,
                    kCTCreativeElementsContainerId,
                    kCTCreativeElementsContainerId,
                    kCTSafeAreaSettleMaxRetries,
                    kCTSafeAreaSettleRetryDelayMs,
                    kCTSafeAreaIntrusionTolerance,
                    kCTCreativeElementsContainerId];
    [webView evaluateJavaScript:js completionHandler:nil];
}

// Dismiss button for an in-app that covers the whole screen: pinned to the top
// and trailing safe-area edges so it stays clear of the status bar, the Dynamic
// Island and, in landscape, the notch. Constraints rather than a frame, so a
// rotation or a foldable changing screen moves it without any further work.
- (void)addFullScreenDismissButton {
    _closeButton = [CTDismissButton new];
    [_closeButton addTarget:self action:@selector(tappedDismiss) forControlEvents:UIControlEventTouchUpInside];
    _closeButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_closeButton];

    UILayoutGuide *safeArea = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_closeButton.widthAnchor constraintEqualToConstant:CLTAP_INAPP_CLOSE_IV_WIDTH],
        [_closeButton.heightAnchor constraintEqualToConstant:CLTAP_INAPP_CLOSE_IV_WIDTH],
        [_closeButton.topAnchor constraintEqualToAnchor:safeArea.topAnchor
                                               constant:kCTFullScreenDismissPadding],
        [_closeButton.trailingAnchor constraintEqualToAnchor:safeArea.trailingAnchor
                                                   constant:-kCTFullScreenDismissPadding]
    ]];
}

- (void)configureWebViewConstraints {
    // A full-bleed advanced-builder in-app pins to the view's own edges rather
    // than the safe area, and stops WKWebView adding the inset straight back as
    // scroll content inset. Its background then runs from the top edge to the
    // bottom edge, exactly as the payload draws it; only the content layer
    // inside it is moved clear of the status bar, in the page - see
    // pushSafeAreaInsetsToWebView. A header or a footer falls through to its own
    // branch below, and other custom HTML keeps the safe area.
    if ([self isFullBleedAdvancedBuilder]) {
        [NSLayoutConstraint activateConstraints:@[
            [webView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
            [webView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
            [webView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
            [webView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
        ]];
        webView.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        return;
    }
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
        // An in-app held inside the safe areas is sent down the branch below
        // instead: it asks for the system bars to be left alone, so it is sized
        // to the safe area and neither its overlay nor its background reaches
        // into them.
        if (percent == 100.0 && [self inAppHasOverlay] &&
            ![self keepsInsideSafeArea]) {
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
    [self pushSafeAreaInsetsToWebView];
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
