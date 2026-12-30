//
//  CTInAppDisplayViewControllerTests.m
//  CleverTapSDKTests
//
//  Created by Nishant Kumar on 18/11/24.
//  Copyright © 2024 CleverTap. All rights reserved.
//

#import <XCTest/XCTest.h>
#import <WebKit/WebKit.h>
#import "CTConstants.h"
#import "CTInAppDisplayViewControllerMock.h"
#import "CTInAppNotificationDisplayDelegateMock.h"
#import <OCMock/OCMock.h>
#import "CTUIUtils.h"
#import "CTPiPContainerView.h"
#import "CTPiPWindowController.h"
#import "CTInAppHTMLViewController.h"
#import "CTInAppUtils.h"
#import "CTCoverViewController.h"
#import "CTInterstitialViewController.h"
#import "CTHalfInterstitialViewController.h"
#import "CTHeaderViewController.h"
#import "CTFooterViewController.h"

// Implemented in CTPiPPayloadModel.m, not declared in its header.
@interface CTPiPConfigModel (PiPTests)
+ (instancetype)modelFromJSON:(NSDictionary *)json;
@end

@interface CTPiPMediaModel (PiPTests)
+ (instancetype)modelFromJSON:(NSDictionary *)json;
@end

// Declared in CTInAppDisplayViewControllerPrivate.h, which the test target does not import.
@interface CTInAppDisplayViewController (SafeAreaTests)
- (void)keepContainerInsideSafeArea:(UIView *)containerView closeButton:(UIView *)closeButton;
- (UIWindowScene *)presentationScene;
- (CGRect)windowSceneFrame:(UIWindowScene *)windowScene;
- (CGRect)inAppContainerBounds;
- (UIEdgeInsets)inAppSafeAreaInsets;
- (void)showFromWindow:(BOOL)animated;
- (UIWindow *)window;
+ (UIEdgeInsets)insetsIgnoringEvenSides:(UIEdgeInsets)insets;
@end

@interface CTInAppHTMLViewController (CloseButtonTests)
+ (CGFloat)closeButtonX:(CGFloat)x width:(CGFloat)width containerWidth:(CGFloat)containerWidth leadingInset:(CGFloat)leadingInset trailingInset:(CGFloat)trailingInset;
+ (CGFloat)fixedWidth:(CGFloat)width cappedToAvailableWidth:(CGFloat)availableWidth;
+ (BOOL)topSafeAreaIsMostlyOutsideStatusBar:(CGFloat)topInset statusBarHeight:(CGFloat)statusBarHeight;
@end

@interface CTInAppDisplayViewController (TextScalingTests)
- (UIButton *)setupViewForButton:(UIButton *)buttonView withData:(CTNotificationButton *)button withIndex:(NSInteger)index;
- (void)keepFirstLineVisibleInLabel:(UILabel *)label;
- (void)applyTextScaleToLabel:(UILabel *)label forTextStyle:(UIFontTextStyle)textStyle;
@property (nonatomic, assign) BOOL textScalingEnabled;
@end

// These load the iPhone landscape xib whatever the simulator's orientation is.
@interface CTCoverViewControllerPhoneLandscape : CTCoverViewController
@end

@implementation CTCoverViewControllerPhoneLandscape
- (void)loadView {
    [[CTInAppUtils bundle] loadNibNamed:@"CTCoverViewController~iphoneland" owner:self options:nil];
}
- (BOOL)deviceOrientationIsLandscape {
    return YES;
}
@end

@interface CTInterstitialViewControllerPhoneLandscape : CTInterstitialViewController
@end

@implementation CTInterstitialViewControllerPhoneLandscape
- (void)loadView {
    [[CTInAppUtils bundle] loadNibNamed:@"CTInterstitialViewController~iphoneland" owner:self options:nil];
}
- (BOOL)deviceOrientationIsLandscape {
    return YES;
}
@end

@interface CTHalfInterstitialViewControllerPhoneLandscape : CTHalfInterstitialViewController
@end

@implementation CTHalfInterstitialViewControllerPhoneLandscape
- (void)loadView {
    [[CTInAppUtils bundle] loadNibNamed:@"CTHalfInterstitialViewController~iphoneland" owner:self options:nil];
}
- (BOOL)deviceOrientationIsLandscape {
    return YES;
}
@end

@interface CTInAppHTMLViewController (TransitionTests)
- (void)transitionDidSettle;
@end

// An HTML in-app in a fixed container (951 x 669 unless set), with a safe area the test can change.
@interface CTInAppHTMLViewControllerFixedSafeArea : CTInAppHTMLViewController
@property (nonatomic, assign) UIEdgeInsets testSafeAreaInsets;
@property (nonatomic, assign) CGSize testContainerSize;
@property (nonatomic, assign) CGFloat testStatusBarHeight;
@end

@implementation CTInAppHTMLViewControllerFixedSafeArea
- (CGRect)inAppContainerBounds {
    if (self.testContainerSize.width > 0) {
        return CGRectMake(0, 0, self.testContainerSize.width, self.testContainerSize.height);
    }
    return CGRectMake(0, 0, 951, 669);
}
- (UIEdgeInsets)inAppSafeAreaInsets {
    return self.testSafeAreaInsets;
}
- (CGFloat)inAppStatusBarHeight {
    return self.testStatusBarHeight;
}
@end

// Stands in for a PiP window on a screen the system rotates itself (a foldable's inner screen).
@interface CTPiPWindowControllerOffMainScreen : CTPiPWindowController
@end

@implementation CTPiPWindowControllerOffMainScreen
- (BOOL)deviceOrientationAppliesToWindow {
    return NO;
}
@end

@interface CTPiPWindowController (OrientationTests)
- (void)layoutForAppOrientation;
@end

// Private page-switch helper, exercised by the parsing/navigation tests below.
@interface CTPiPWindowController (PageSwitchTests)
- (UIViewController *)topMostViewControllerFrom:(UIViewController *)vc;
@end

// A PiP on the main screen in an app drawn in a fixed orientation.
@interface CTPiPWindowControllerFixedAppOrientation : CTPiPWindowController
@property (nonatomic, assign) UIInterfaceOrientation testAppOrientation;
@end

@implementation CTPiPWindowControllerFixedAppOrientation
- (BOOL)deviceOrientationAppliesToWindow {
    return YES;
}
- (UIInterfaceOrientation)appInterfaceOrientation {
    return self.testAppOrientation;
}
@end

@interface CTInAppDisplayViewControllerTests : XCTestCase

@property (nonatomic, strong) CTInAppDisplayViewControllerMock *viewController;
@property (nonatomic, strong) CTInAppNotification *inAppNotification;

@end

@implementation CTInAppDisplayViewControllerTests

- (void)setUp {
    [super setUp];
    
    NSDictionary *inApp = @{
        @"ti": @1
    };
    self.inAppNotification = [[CTInAppNotification alloc] initWithJSON:inApp];
    self.viewController = [[CTInAppDisplayViewControllerMock alloc] initWithNotification:self.inAppNotification];
}

- (void)tearDown {
    self.viewController = nil;

    [super tearDown];
}

#pragma mark Button text scaling Tests

- (void)testFontScaleFlagOffKeepsLabelAndButtonFontsFixed {
    self.viewController.textScalingEnabled = NO;
    UILabel *label = [[UILabel alloc] init];
    label.font = [UIFont systemFontOfSize:20];
    [self.viewController applyTextScaleToLabel:label forTextStyle:UIFontTextStyleBody];
    XCTAssertEqual(label.font.pointSize, 20);
    XCTAssertFalse(label.adjustsFontForContentSizeCategory);

    CTNotificationButton *data = [[CTNotificationButton alloc] initWithJSON:@{ @"text": @"Shop" }];
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.titleLabel.font = [UIFont systemFontOfSize:22];
    [self.viewController setupViewForButton:button withData:data withIndex:0];
    XCTAssertEqual(button.titleLabel.font.pointSize, 22);
    XCTAssertFalse(button.titleLabel.adjustsFontForContentSizeCategory);
    XCTAssertEqual(button.titleLabel.lineBreakMode, NSLineBreakByTruncatingTail);
}

- (void)testFontScaleFlagOnScalesLabelFontsUpToTwice {
    XCTAssertTrue(self.viewController.textScalingEnabled);
    UILabel *label = [[UILabel alloc] init];
    label.font = [UIFont systemFontOfSize:20];
    [self.viewController applyTextScaleToLabel:label forTextStyle:UIFontTextStyleBody];
    XCTAssertTrue(label.adjustsFontForContentSizeCategory);
    XCTAssertEqualWithAccuracy(label.font.pointSize, 20 * [CTUIUtils ct_textScaleCompatibleWithTraitCollection:nil], 0.6);
    XCTAssertLessThanOrEqual(label.font.pointSize, 40.01);
}

- (void)testFontScaleFlagAppliesToEveryNativeTemplate {
    NSDictionary *cases = @{ @"cover": [CTCoverViewControllerPhoneLandscape class],
                             @"interstitial": [CTInterstitialViewControllerPhoneLandscape class],
                             @"half-interstitial": [CTHalfInterstitialViewControllerPhoneLandscape class],
                             @"header-template": [CTHeaderViewController class],
                             @"footer-template": [CTFooterViewController class] };
    for (NSNumber *enabled in @[ @NO, @YES ]) {
        for (NSString *type in cases) {
            CTInAppDisplayViewController *controller = [self laidOutController:cases[type]
                                                                          json:[self inAppOfType:type title:@"Title" buttonTexts:@[ @"Shop" ]]
                                                                          size:CGSizeMake(874, 402)
                                                            textScalingEnabled:enabled.boolValue];
            for (NSString *key in @[ @"titleLabel", @"bodyLabel" ]) {
                UILabel *label = [controller valueForKey:key];
                XCTAssertEqual(label.adjustsFontForContentSizeCategory, enabled.boolValue, @"%@ %@ %@", type, key, enabled);
            }
            UIButton *button = [controller valueForKey:@"firstButton"];
            XCTAssertEqual(button.titleLabel.adjustsFontForContentSizeCategory, enabled.boolValue, @"%@ button %@", type, enabled);
        }
    }
}

- (void)testSetupViewForButtonTruncatesWithoutShrinking {
    CTNotificationButton *data = [[CTNotificationButton alloc] initWithJSON:@{ @"text": @"A very long button title that will not fit" }];
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.titleLabel.font = [UIFont systemFontOfSize:22];

    [self.viewController setupViewForButton:button withData:data withIndex:0];

    XCTAssertFalse(button.titleLabel.adjustsFontSizeToFitWidth);
    XCTAssertEqual(button.titleLabel.lineBreakMode, NSLineBreakByTruncatingTail);
    XCTAssertTrue(button.titleLabel.adjustsFontForContentSizeCategory);
    XCTAssertLessThanOrEqual(button.titleLabel.font.pointSize, 44.01);
}

- (NSDictionary *)inAppOfType:(NSString *)type title:(NSString *)title buttonTexts:(NSArray<NSString *> *)buttonTexts {
    NSMutableArray *buttons = [NSMutableArray array];
    for (NSString *text in buttonTexts) {
        [buttons addObject:@{ @"text": text, @"color": @"#FFFFFF", @"bg": @"#1E88E5" }];
    }
    return @{ @"ti": @1, @"type": type, @"bg": @"#FFFFFF",
              @"title": @{ @"text": title, @"color": @"#000000" },
              @"message": @{ @"text": @"Get up to 60% off on jackets, boots and sweaters. The sale runs all week.", @"color": @"#333333" },
              @"buttons": buttons };
}

- (CTInAppDisplayViewController *)laidOutController:(Class)cls json:(NSDictionary *)json size:(CGSize)size {
    return [self laidOutController:cls json:json size:size textScalingEnabled:YES];
}

- (CTInAppDisplayViewController *)laidOutController:(Class)cls json:(NSDictionary *)json size:(CGSize)size textScalingEnabled:(BOOL)textScalingEnabled {
    CTInAppNotification *notification = [[CTInAppNotification alloc] initWithJSON:json];
    CTInAppDisplayViewController *controller = [[cls alloc] initWithNotification:notification];
    controller.textScalingEnabled = textScalingEnabled;
    controller.view.frame = CGRectMake(0, 0, size.width, size.height);
    [controller.view layoutIfNeeded];
    return controller;
}

- (void)testLandscapeButtonsKeepAGapWhenTitlesAreTooWide {
    // Text wider than half the row used to push the second button over the first.
    NSString *wide = @"Shop the whole winter collection before it is gone";
    NSDictionary *cases = @{ @"interstitial": [CTInterstitialViewControllerPhoneLandscape class],
                             @"half-interstitial": [CTHalfInterstitialViewControllerPhoneLandscape class] };
    for (NSString *type in cases) {
        CTInAppDisplayViewController *controller = [self laidOutController:cases[type]
                                                                      json:[self inAppOfType:type title:@"Title" buttonTexts:@[ wide, wide ]]
                                                                      size:CGSizeMake(874, 402)];
        UIButton *first = [controller valueForKey:@"firstButton"];
        UIButton *second = [controller valueForKey:@"secondButton"];
        CGRect firstFrame = [first convertRect:first.bounds toView:controller.view];
        CGRect secondFrame = [second convertRect:second.bounds toView:controller.view];
        XCTAssertGreaterThanOrEqual(CGRectGetMinX(secondFrame) - CGRectGetMaxX(firstFrame), 9.5, @"%@", type);
    }
}

- (void)testLandscapeSingleButtonStillFillsTheRow {
    NSDictionary *cases = @{ @"interstitial": [CTInterstitialViewControllerPhoneLandscape class],
                             @"half-interstitial": [CTHalfInterstitialViewControllerPhoneLandscape class] };
    for (NSString *type in cases) {
        CTInAppDisplayViewController *controller = [self laidOutController:cases[type]
                                                                      json:[self inAppOfType:type title:@"Title" buttonTexts:@[ @"Shop the sale" ]]
                                                                      size:CGSizeMake(874, 402)];
        UIButton *first = [controller valueForKey:@"firstButton"];
        UIView *row = [controller valueForKey:@"buttonsContainer"];
        XCTAssertGreaterThan(row.bounds.size.width, 0, @"%@", type);
        XCTAssertEqualWithAccuracy(first.frame.size.width, row.bounds.size.width, 0.5, @"%@", type);
    }
}

- (void)testCoverLandscapeKeepsOneMessageLineUnderALongTitle {
    // On a short landscape screen a 2 line title used to leave the message a sliver
    // cut through the middle of its first line.
    NSString *longTitle = @"Your winter sale is now live in every single store near you, all week long";
    CTInAppDisplayViewController *controller = [self laidOutController:[CTCoverViewControllerPhoneLandscape class]
                                                                  json:[self inAppOfType:@"cover" title:longTitle buttonTexts:@[ @"Shop", @"Later" ]]
                                                                  size:CGSizeMake(874, 300)];
    for (NSString *key in @[ @"titleLabel", @"bodyLabel" ]) {
        UILabel *label = [controller valueForKey:key];
        XCTAssertGreaterThanOrEqual(label.frame.size.height, ceil(label.font.lineHeight) - 0.01, @"%@", key);
    }
}

- (void)testCoverLandscapeKeepsItsGapsWhenThereIsRoom {
    CTInAppDisplayViewController *controller = [self laidOutController:[CTCoverViewControllerPhoneLandscape class]
                                                                  json:[self inAppOfType:@"cover" title:@"Sale" buttonTexts:@[ @"Shop" ]]
                                                                  size:CGSizeMake(874, 402)];
    UILabel *title = [controller valueForKey:@"titleLabel"];
    UILabel *body = [controller valueForKey:@"bodyLabel"];
    UIView *buttons = ((UIButton *)[controller valueForKey:@"firstButton"]).superview;
    XCTAssertEqual(body.superview, title.superview);
    XCTAssertEqual(buttons.superview, title.superview);
    XCTAssertEqualWithAccuracy(CGRectGetMinY(body.frame) - CGRectGetMaxY(title.frame), 30, 0.5);
    XCTAssertEqualWithAccuracy(CGRectGetHeight(title.superview.bounds) - CGRectGetMaxY(buttons.frame), 60, 0.5);
}

- (UILabel *)labelInViewController:(NSString *)text {
    UIView *root = self.viewController.view;
    UILabel *label = [[UILabel alloc] init];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.font = [UIFont systemFontOfSize:20];
    label.text = text;
    [root addSubview:label];
    [NSLayoutConstraint activateConstraints:@[ [label.topAnchor constraintEqualToAnchor:root.topAnchor],
                                               [label.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
                                               [label.trailingAnchor constraintEqualToAnchor:root.trailingAnchor] ]];
    return label;
}

- (NSLayoutConstraint *)firstLineConstraintOfLabel:(UILabel *)label {
    for (NSLayoutConstraint *constraint in label.constraints) {
        if (constraint.firstItem == label && constraint.firstAttribute == NSLayoutAttributeHeight &&
            constraint.relation == NSLayoutRelationGreaterThanOrEqual) {
            return constraint;
        }
    }
    return nil;
}

- (void)testKeepFirstLineVisibleFollowsTextSizeAndIgnoresEmptyLabels {
    UILabel *label = [self labelInViewController:@"Message"];
    [self.viewController keepFirstLineVisibleInLabel:label];
    NSLayoutConstraint *minimum = [self firstLineConstraintOfLabel:label];
    XCTAssertNotNil(minimum);
    XCTAssertEqual(minimum.priority, UILayoutPriorityRequired - 1);
    XCTAssertEqualWithAccuracy(minimum.constant, ceil(label.font.lineHeight), 0.01);

    // The text size changed while the in-app is on screen.
    label.font = [UIFont systemFontOfSize:40];
    [self.viewController.view setNeedsLayout];
    [self.viewController.view layoutIfNeeded];
    XCTAssertEqualWithAccuracy(minimum.constant, ceil(label.font.lineHeight), 0.01);

    label.text = @"";
    [self.viewController.view setNeedsLayout];
    [self.viewController.view layoutIfNeeded];
    XCTAssertEqual(minimum.constant, 0);
}

- (NSString *)resultOfJS:(NSString *)js inWebView:(WKWebView *)webView until:(BOOL (^)(NSString *value))done {
    __block NSString *last = nil;
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
    while ([deadline timeIntervalSinceNow] > 0) {
        __block BOOL returned = NO;
        [webView evaluateJavaScript:js completionHandler:^(id value, NSError *error) {
            last = [value isKindOfClass:[NSString class]] ? value : nil;
            returned = YES;
        }];
        while (!returned && [deadline timeIntervalSinceNow] > 0) {
            [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        }
        if (last && done(last)) {
            return last;
        }
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }
    return last;
}

- (void)testHTMLInAppRemTextFollowsTheSystemTextSize {
    NSString *html = @"<html><head><style>p{font-size:1rem}</style></head><body><p id='p'>Text</p></body></html>";
    NSDictionary *inApp = @{ @"ti": @1, @"format": @"custom-html", @"d": @{ @"html": html },
                             @"w": @{ @"pos": @"c", @"xp": @90, @"yp": @85, @"dk": @NO, @"sc": @YES } };
    CTInAppNotification *notification = [[CTInAppNotification alloc] initWithJSON:inApp];
    XCTAssertNil(notification.error);
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount" accountToken:@"testToken"];
    CTInAppHTMLViewController *controller = [[CTInAppHTMLViewController alloc] initWithNotification:notification config:config];
    [controller loadViewIfNeeded];
    WKWebView *webView = (WKWebView *)[controller.view viewWithTag:188293];
    XCTAssertTrue([webView isKindOfClass:[WKWebView class]]);

    long percent = lround(MIN([CTUIUtils ct_textScaleCompatibleWithTraitCollection:nil], CLTAP_MAX_TEXT_SCALE) * 100.0);
    NSString *js = @"document.getElementById('p') ? parseFloat(getComputedStyle(document.getElementById('p')).fontSize) + '|' + "
                   @"getComputedStyle(document.documentElement).getPropertyValue('--ct-font-scale').trim() : ''";
    NSString *result = [self resultOfJS:js inWebView:webView until:^BOOL(NSString *value) { return value.length > 0; }];
    NSArray<NSString *> *parts = [result componentsSeparatedByString:@"|"];
    XCTAssertEqual(parts.count, 2u, @"%@", result);
    if (percent > 100) {
        XCTAssertEqualWithAccuracy(parts.firstObject.doubleValue, 16.0 * percent / 100.0, 0.01, @"%@", result);
        XCTAssertEqualWithAccuracy(parts.lastObject.doubleValue, percent / 100.0, 0.001, @"%@", result);
    } else {
        XCTAssertEqualWithAccuracy(parts.firstObject.doubleValue, 16.0, 0.01, @"%@", result);
        XCTAssertEqualObjects(parts.lastObject, @"", @"%@", result);
    }
}

- (CTInAppHTMLViewController *)textSizeControllerWithHTML:(NSString *)html {
    return [self textSizeControllerWithHTML:html textScalingEnabled:YES];
}

- (CTInAppHTMLViewController *)textSizeControllerWithHTML:(NSString *)html textScalingEnabled:(BOOL)textScalingEnabled {
    NSDictionary *inApp = @{ @"ti": @1, @"format": @"custom-html", @"d": @{ @"html": html },
                             @"w": @{ @"pos": @"c", @"xp": @90, @"yp": @85, @"dk": @NO, @"sc": @YES } };
    CTInAppNotification *notification = [[CTInAppNotification alloc] initWithJSON:inApp];
    XCTAssertNil(notification.error);
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount" accountToken:@"testToken"];
    CTInAppHTMLViewController *controller = [[CTInAppHTMLViewController alloc] initWithNotification:notification config:config];
    controller.textScalingEnabled = textScalingEnabled;
    [controller loadViewIfNeeded];
    return controller;
}

- (BOOL)canOverrideTraits {
    if (@available(iOS 17.0, *)) {
        return YES;
    }
    return NO;
}

- (void)changeTextSizeOf:(CTInAppHTMLViewController *)controller to:(UIContentSizeCategory)category {
    if (@available(iOS 17.0, *)) {
        controller.traitOverrides.preferredContentSizeCategory = category;
        [controller updateTraitsIfNeeded];
    }
}

- (double)rootSizeForCategory:(UIContentSizeCategory)category {
    UITraitCollection *traits = category ? [UITraitCollection traitCollectionWithPreferredContentSizeCategory:category] : nil;
    long percent = lround(MIN([CTUIUtils ct_textScaleCompatibleWithTraitCollection:traits], CLTAP_MAX_TEXT_SCALE) * 100.0);
    return percent > 100 ? 16.0 * percent / 100.0 : 16.0;
}

- (NSArray<NSString *> *)textSizeInWebView:(WKWebView *)webView until:(BOOL (^)(double size))done {
    NSString *js = @"document.getElementById('p') ? parseFloat(getComputedStyle(document.getElementById('p')).fontSize) + '|' + "
                   @"getComputedStyle(document.documentElement).getPropertyValue('--ct-font-scale').trim() + '|' + "
                   @"document.querySelectorAll('style[data-ct-font-scale]').length : ''";
    NSString *result = [self resultOfJS:js inWebView:webView until:^BOOL(NSString *value) {
        NSArray<NSString *> *parts = [value componentsSeparatedByString:@"|"];
        return parts.count == 3 && done(parts.firstObject.doubleValue);
    }];
    return [result componentsSeparatedByString:@"|"];
}

- (void)testHTMLInAppTextFollowsATextSizeChangeWhileOpen {
    XCTSkipUnless([self canOverrideTraits]);
    NSString *html = @"<html><head><style>p{font-size:1rem}</style></head><body><p id='p'>Text</p></body></html>";
    CTInAppHTMLViewController *controller = [self textSizeControllerWithHTML:html];
    WKWebView *webView = (WKWebView *)[controller.view viewWithTag:188293];
    XCTAssertTrue([webView isKindOfClass:[WKWebView class]]);
    NSArray<NSString *> *loaded = [self textSizeInWebView:webView until:^BOOL(double size) { return size > 0; }];
    XCTAssertEqual(loaded.count, 3u, @"%@", loaded);

    NSArray<UIContentSizeCategory> *steps = @[ UIContentSizeCategoryAccessibilityExtraExtraExtraLarge,
                                               UIContentSizeCategoryAccessibilityLarge,
                                               UIContentSizeCategoryLarge,
                                               UIContentSizeCategoryAccessibilityExtraLarge ];
    for (UIContentSizeCategory category in steps) {
        [self changeTextSizeOf:controller to:category];
        double expected = [self rootSizeForCategory:category];
        NSArray<NSString *> *parts = [self textSizeInWebView:webView until:^BOOL(double size) { return fabs(size - expected) < 0.01; }];
        XCTAssertEqual(parts.count, 3u, @"%@ %@", category, parts);
        XCTAssertEqualWithAccuracy(parts[0].doubleValue, expected, 0.01, @"%@ %@", category, parts);
        if (expected > 16.0) {
            XCTAssertEqualWithAccuracy(parts[1].doubleValue, expected / 16.0, 0.001, @"%@ %@", category, parts);
            XCTAssertEqualObjects(parts[2], @"1", @"%@ %@", category, parts);
        } else {
            XCTAssertEqualObjects(parts[1], @"", @"%@ %@", category, parts);
            XCTAssertEqualObjects(parts[2], @"0", @"%@ %@", category, parts);
        }
    }
}

- (void)testHTMLInAppTextSizeChangeKeepsThePageRootSizeRule {
    NSString *html = @"<html><head><style>html{font-size:10px}p{font-size:1rem;margin:calc(1px * var(--ct-font-scale, 1))}</style></head>"
                     @"<body><p id='p'>Text</p></body></html>";
    XCTSkipUnless([self canOverrideTraits]);
    CTInAppHTMLViewController *controller = [self textSizeControllerWithHTML:html];
    WKWebView *webView = (WKWebView *)[controller.view viewWithTag:188293];
    [self textSizeInWebView:webView until:^BOOL(double size) { return size > 0; }];

    [self changeTextSizeOf:controller to:UIContentSizeCategoryLarge];
    [self changeTextSizeOf:controller to:UIContentSizeCategoryAccessibilityExtraExtraExtraLarge];
    NSString *margin = [self resultOfJS:@"getComputedStyle(document.getElementById('p')).marginTop" inWebView:webView
                                  until:^BOOL(NSString *value) { return [value isEqualToString:@"2px"]; }];
    XCTAssertEqualObjects(margin, @"2px");
    NSArray<NSString *> *parts = [self textSizeInWebView:webView until:^BOOL(double size) { return size > 0; }];
    XCTAssertEqualWithAccuracy(parts[0].doubleValue, 10.0, 0.01, @"%@", parts);
    XCTAssertEqualObjects(parts[1], @"2", @"%@", parts);
}

- (void)testHTMLInAppFontScaleFlagOffAddsNoTagAndIgnoresTextSizeChanges {
    XCTSkipUnless([self canOverrideTraits]);
    NSString *html = @"<html><head><style>p{font-size:1rem}</style></head><body><p id='p'>Text</p></body></html>";
    CTInAppHTMLViewController *controller = [self textSizeControllerWithHTML:html textScalingEnabled:NO];
    WKWebView *webView = (WKWebView *)[controller.view viewWithTag:188293];
    NSArray<NSString *> *loaded = [self textSizeInWebView:webView until:^BOOL(double size) { return size > 0; }];
    XCTAssertEqualObjects(loaded, (@[ @"16", @"", @"0" ]));

    for (UIContentSizeCategory category in @[ UIContentSizeCategoryAccessibilityLarge, UIContentSizeCategoryAccessibilityExtraExtraExtraLarge ]) {
        [self changeTextSizeOf:controller to:category];
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
        NSArray<NSString *> *parts = [self textSizeInWebView:webView until:^BOOL(double size) { return size > 0; }];
        XCTAssertEqualObjects(parts, (@[ @"16", @"", @"0" ]), @"%@", category);
    }
}

- (void)testHTMLInAppTextSizeChangeLeavesThePageStyleTagsAlone {
    XCTSkipUnless([self canOverrideTraits]);
    NSString *html = @"<html><head><style id='own'>:root{--ct-font-scale:1}p{font-size:1rem;color:rgb(1, 2, 3)}</style></head>"
                     @"<body><p id='p'>Text</p></body></html>";
    CTInAppHTMLViewController *controller = [self textSizeControllerWithHTML:html];
    WKWebView *webView = (WKWebView *)[controller.view viewWithTag:188293];
    [self textSizeInWebView:webView until:^BOOL(double size) { return size > 0; }];
    NSString *own = @"(document.getElementById('own') ? document.getElementById('own').textContent : 'gone') + '|' + "
                    @"getComputedStyle(document.getElementById('p')).color";
    NSString *expected = @":root{--ct-font-scale:1}p{font-size:1rem;color:rgb(1, 2, 3)}|rgb(1, 2, 3)";

    for (UIContentSizeCategory category in @[ UIContentSizeCategoryLarge, UIContentSizeCategoryAccessibilityExtraExtraExtraLarge,
                                              UIContentSizeCategoryLarge ]) {
        [self changeTextSizeOf:controller to:category];
        double root = [self rootSizeForCategory:category];
        NSArray<NSString *> *parts = [self textSizeInWebView:webView until:^BOOL(double size) { return fabs(size - root) < 0.01; }];
        XCTAssertEqualWithAccuracy(parts[0].doubleValue, root, 0.01, @"%@ %@", category, parts);
        XCTAssertEqualObjects(parts[2], root > 16.0 ? @"1" : @"0", @"%@ %@", category, parts);
        NSString *result = [self resultOfJS:own inWebView:webView until:^BOOL(NSString *value) { return value.length > 0; }];
        XCTAssertEqualObjects(result, expected, @"%@", category);
    }
}

- (void)testHTMLInAppIgnoresATraitChangeWithTheSameTextSize {
    NSString *html = @"<html><head><style>p{font-size:1rem}</style></head><body><p id='p'>Text</p></body></html>";
    CTInAppHTMLViewController *controller = [self textSizeControllerWithHTML:html];
    WKWebView *webView = (WKWebView *)[controller.view viewWithTag:188293];
    [self textSizeInWebView:webView until:^BOOL(double size) { return size > 0; }];
    [webView evaluateJavaScript:@"var t = document.querySelector('style[data-ct-font-scale]');"
                                @"if (!t) { t = document.createElement('style'); t.setAttribute('data-ct-font-scale', '');"
                                @" document.head.insertBefore(t, document.head.firstChild); }"
                                @"t.textContent = ':root{--ct-font-scale:3}html{font-size:300%}';"
              completionHandler:nil];
    [self textSizeInWebView:webView until:^BOOL(double size) { return fabs(size - 48.0) < 0.01; }];

    [controller traitCollectionDidChange:controller.traitCollection];
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
    NSArray<NSString *> *parts = [self textSizeInWebView:webView until:^BOOL(double size) { return size > 0; }];
    XCTAssertEqualWithAccuracy(parts[0].doubleValue, 48.0, 0.01, @"%@", parts);
}

- (void)testKeepFirstLineVisibleForgetsLabelsFromAnOldLayout {
    UILabel *oldLabel = [self labelInViewController:@"Old"];
    [self.viewController keepFirstLineVisibleInLabel:oldLabel];
    // A rotation loads the xib again and the old labels leave the view.
    [oldLabel removeFromSuperview];
    UILabel *newLabel = [self labelInViewController:@"New"];
    [self.viewController keepFirstLineVisibleInLabel:newLabel];
    NSArray<NSLayoutConstraint *> *tracked = [self.viewController valueForKey:@"firstLineConstraints"];
    XCTAssertEqual(tracked.count, 1);
    XCTAssertEqual(tracked.firstObject.firstItem, newLabel);
}

#pragma mark triggerInAppAction Tests

- (void)testAddURLParamsOnly {
    // triggerAction should add url parameters only in extras dictionary
    // if callToAction and buttonId is not present.
    NSURL *url = [NSURL URLWithString:@"https://clevertap.com?param1=value1&param2=value2"];
    NSDictionary *expectedExtras = @{
        @"wzrk_id": @"",
        @"param1": @"value1",
        @"param2": @"value2",
        @"wzrk_action": @"url",
        @"wzrk_data": @"https://clevertap.com?param1=value1&param2=value2",
        @"wzrk_dl": @"https://clevertap.com?param1=value1&param2=value2"
    };
    
    CTNotificationAction *action = [[CTNotificationAction alloc] initWithOpenURL:url];
    
    CTInAppNotificationDisplayDelegateMock *delegate = [[CTInAppNotificationDisplayDelegateMock alloc] init];
    [delegate setHandleNotificationAction:^(CTNotificationAction *action, CTInAppNotification *notification, NSDictionary *extras) {
        XCTAssertEqualObjects(url, action.actionURL);
        XCTAssertEqualObjects(expectedExtras, extras);
    }];
    self.viewController.delegate = delegate;
    // Trigger the action
    [self.viewController triggerInAppAction:action callToAction:nil buttonId:nil];
}

- (void)testAddURLParamsAndC2A {
    // triggerAction should add url parameters along with callToAction and buttonId
    // in extras dictionary.
    NSURL *url = [NSURL URLWithString:@"https://clevertap.com?param1=value1&param2=value2"];
    NSString *callToAction = @"Test CTA";
    NSString *buttonId = @"button1";
    NSDictionary *expectedExtras = @{
        @"wzrk_id": @"",
        @"wzrk_c2a": callToAction,
        @"wzrk_element_id": buttonId,
        @"param1": @"value1",
        @"param2": @"value2",
        @"wzrk_action": @"url",
        @"wzrk_data": @"https://clevertap.com?param1=value1&param2=value2",
        @"wzrk_dl": @"https://clevertap.com?param1=value1&param2=value2"
    };
    
    CTNotificationAction *action = [[CTNotificationAction alloc] initWithOpenURL:url];
    
    CTInAppNotificationDisplayDelegateMock *delegate = [[CTInAppNotificationDisplayDelegateMock alloc] init];
    [delegate setHandleNotificationAction:^(CTNotificationAction *action, CTInAppNotification *notification, NSDictionary *extras) {
        XCTAssertEqualObjects(url, action.actionURL);
        XCTAssertEqualObjects(expectedExtras, extras);
    }];
    self.viewController.delegate = delegate;
    // Trigger the action
    [self.viewController triggerInAppAction:action callToAction:callToAction buttonId:buttonId];
}

- (void)testC2AParamsParseFromDL {
    // triggerAction should parse c2a url params with __dl__ data
    // when callToAction is not provided.
    NSURL *url = [NSURL URLWithString:@"https://clevertap.com?wzrk_c2a=c2aParam__dl__https%3A%2F%2Fdeeplink.com%3Fparam1%3Dasd%26param2%3Dvalue2&asd=value"];

    NSString *buttonId = @"button1";
    // wzrk_dl is set from action.actionURL which is updated to the extracted deeplink.
    NSDictionary *expectedExtras = @{
        @"wzrk_id": @"",
        @"wzrk_c2a": @"c2aParam",
        @"wzrk_element_id": buttonId,
        @"asd": @"value",
        @"wzrk_action": @"url",
        @"wzrk_data": @"https://deeplink.com?param1=asd&param2=value2",
        @"wzrk_dl": @"https://deeplink.com?param1=asd&param2=value2"
    };
    NSURL *expectedURL = [NSURL URLWithString:@"https://deeplink.com?param1=asd&param2=value2"];

    CTNotificationAction *action = [[CTNotificationAction alloc] initWithOpenURL:url];

    CTInAppNotificationDisplayDelegateMock *delegate = [[CTInAppNotificationDisplayDelegateMock alloc] init];
    [delegate setHandleNotificationAction:^(CTNotificationAction *action, CTInAppNotification *notification, NSDictionary *extras) {
        XCTAssertEqualObjects(expectedURL, action.actionURL);
        XCTAssertEqualObjects(expectedExtras, extras);
    }];
    self.viewController.delegate = delegate;
    // Trigger the action
    [self.viewController triggerInAppAction:action callToAction:nil buttonId:buttonId];
}

- (void)testC2AParamsDoesNotParseFromDL {
    // triggerAction does not parse c2a url params with __dl__ data when callToAction
    // is provided, wzrk_c2a should have callToAction value only if provided.
    NSURL *url = [NSURL URLWithString:@"https://clevertap.com?wzrk_c2a=c2aParam__dl__https%3A%2F%2Fdeeplink.com%3Fparam1%3Dasd%26param2%3Dvalue2&asd=value"];
    NSString *callToAction = @"Test CTA";
    NSString *buttonId = @"button1";
    // wzrk_dl is set from action.actionURL which is updated to the extracted deeplink.
    NSDictionary *expectedExtras = @{
        @"wzrk_id": @"",
        @"wzrk_c2a": callToAction,
        @"wzrk_element_id": buttonId,
        @"asd": @"value",
        @"wzrk_action": @"url",
        @"wzrk_data": @"https://deeplink.com?param1=asd&param2=value2",
        @"wzrk_dl": @"https://deeplink.com?param1=asd&param2=value2"
    };
    NSURL *expectedURL = [NSURL URLWithString:@"https://deeplink.com?param1=asd&param2=value2"];
    
    CTNotificationAction *action = [[CTNotificationAction alloc] initWithOpenURL:url];
    
    CTInAppNotificationDisplayDelegateMock *delegate = [[CTInAppNotificationDisplayDelegateMock alloc] init];
    [delegate setHandleNotificationAction:^(CTNotificationAction *action, CTInAppNotification *notification, NSDictionary *extras) {
        XCTAssertEqualObjects(expectedURL, action.actionURL);
        XCTAssertEqualObjects(expectedExtras, extras);
    }];
    self.viewController.delegate = delegate;
    // Trigger the action
    [self.viewController triggerInAppAction:action callToAction:callToAction buttonId:buttonId];
}

#pragma mark keepContainerInsideSafeArea Tests

// Builds the same layout as the portrait interstitial xib: a container pinned 30pt from the
// sides, centered vertically, 1:1.78 wide to tall, with a 30pt close button that overhangs
// its top trailing corner by 15pt.
- (NSDictionary<NSString *, UIView *> *)interstitialLayoutInViewOfSize:(CGSize)size {
    UIView *root = [[UIView alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height)];
    UIView *container = [UIView new];
    UIView *closeButton = [UIView new];
    container.translatesAutoresizingMaskIntoConstraints = NO;
    closeButton.translatesAutoresizingMaskIntoConstraints = NO;
    [root addSubview:container];
    [root addSubview:closeButton];
    [NSLayoutConstraint activateConstraints:@[
        [container.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:30],
        [root.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:30],
        [container.centerYAnchor constraintEqualToAnchor:root.centerYAnchor],
        [container.heightAnchor constraintEqualToAnchor:container.widthAnchor multiplier:1.78],
        [closeButton.widthAnchor constraintEqualToConstant:30],
        [closeButton.heightAnchor constraintEqualToConstant:30],
        [closeButton.leadingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-15],
        [container.topAnchor constraintEqualToAnchor:closeButton.bottomAnchor constant:-15]
    ]];
    return @{ @"root": root, @"container": container, @"closeButton": closeButton };
}

- (void)testKeepContainerInsideSafeAreaShrinksContainerOnSquareScreen {
    XCTSkipIf([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad,
              @"The helper only applies to the phone layouts.");
    NSDictionary<NSString *, UIView *> *views = [self interstitialLayoutInViewOfSize:CGSizeMake(400, 400)];
    UIView *root = views[@"root"];
    UIView *container = views[@"container"];
    UIView *closeButton = views[@"closeButton"];
    self.viewController.view = root;

    // Without the helper the container is 340 x 605 and runs off a 400pt tall view.
    [root layoutIfNeeded];
    XCTAssertFalse(CGRectContainsRect(root.bounds, container.frame));

    [self.viewController keepContainerInsideSafeArea:container closeButton:closeButton];
    [root setNeedsLayout];
    [root layoutIfNeeded];

    XCTAssertTrue(CGRectContainsRect(root.bounds, container.frame), @"container %@", NSStringFromCGRect(container.frame));
    XCTAssertTrue(CGRectContainsRect(root.bounds, closeButton.frame), @"close button %@", NSStringFromCGRect(closeButton.frame));
    XCTAssertGreaterThan(container.frame.size.width, 0);
    XCTAssertEqualWithAccuracy(container.frame.size.height, container.frame.size.width * 1.78, 0.5);
    XCTAssertEqualWithAccuracy(CGRectGetMidX(container.frame), CGRectGetMidX(root.bounds), 0.5);
    XCTAssertEqualWithAccuracy(CGRectGetMidY(container.frame), CGRectGetMidY(root.bounds), 0.5);
}

- (void)testKeepContainerInsideSafeAreaLeavesFittingLayoutUnchanged {
    XCTSkipIf([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad,
              @"The helper only applies to the phone layouts.");
    NSDictionary<NSString *, UIView *> *views = [self interstitialLayoutInViewOfSize:CGSizeMake(400, 900)];
    UIView *root = views[@"root"];
    UIView *container = views[@"container"];
    UIView *closeButton = views[@"closeButton"];
    self.viewController.view = root;

    [root layoutIfNeeded];
    CGRect containerFrameBefore = container.frame;
    CGRect closeButtonFrameBefore = closeButton.frame;
    XCTAssertTrue(CGRectContainsRect(root.bounds, containerFrameBefore));

    [self.viewController keepContainerInsideSafeArea:container closeButton:closeButton];
    [root setNeedsLayout];
    [root layoutIfNeeded];

    XCTAssertTrue(CGRectEqualToRect(container.frame, containerFrameBefore), @"container %@", NSStringFromCGRect(container.frame));
    XCTAssertTrue(CGRectEqualToRect(closeButton.frame, closeButtonFrameBefore), @"close button %@", NSStringFromCGRect(closeButton.frame));
}

- (void)testKeepContainerInsideSafeAreaIgnoresViewsOutsideTheHierarchy {
    self.viewController.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 400, 400)];
    UIView *detached = [UIView new];
    XCTAssertNoThrow([self.viewController keepContainerInsideSafeArea:detached closeButton:nil]);
    XCTAssertNoThrow([self.viewController keepContainerInsideSafeArea:nil closeButton:nil]);
    XCTAssertEqual(self.viewController.view.constraints.count, 0);
}

#pragma mark No active scene tests

// An in-app can be asked to show while no scene is active. The scene lookup must come back
// empty without sticking, sizes must fall back, and the in-app must show once a scene activates.
- (void)testNoActiveSceneFallsBackThenShowsWhenASceneActivates {
    UIWindowScene *realScene = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive && [scene isKindOfClass:[UIWindowScene class]]) {
            realScene = (UIWindowScene *)scene;
        }
    }
    XCTSkipIf(realScene == nil, @"The test host has no active scene to come back to.");

    id utils = OCMClassMock([CTUIUtils class]);
    id app = OCMClassMock([UIApplication class]);
    OCMStub([app connectedScenes]).andReturn([NSSet set]);
    OCMStub([utils getSharedApplication]).andReturn(app);
    OCMStub([utils getKeyWindow]).andReturn(nil);

    XCTAssertNil([self.viewController presentationScene]);
    XCTAssertTrue(CGRectEqualToRect([self.viewController inAppContainerBounds], [UIScreen mainScreen].bounds));
    XCTAssertTrue(UIEdgeInsetsEqualToEdgeInsets([self.viewController inAppSafeAreaInsets], UIEdgeInsetsZero));
    [self.viewController showFromWindow:NO];
    XCTAssertNil([self.viewController window], @"no window can be made without a scene");

    [utils stopMocking];
    [app stopMocking];

    // The empty result was not remembered: the next lookup finds the scene.
    XCTAssertEqual([self.viewController presentationScene], realScene);
    [[NSNotificationCenter defaultCenter] postNotificationName:UISceneDidActivateNotification object:realScene];
    XCTAssertNotNil([self.viewController window]);
    XCTAssertEqual([self.viewController window].windowScene, realScene);
    XCTAssertTrue(CGRectEqualToRect([self.viewController inAppContainerBounds], realScene.coordinateSpace.bounds));
    [self.viewController window].hidden = YES;
}

#pragma mark Side safe area tests

// Shows the view controller in a window with the given extra side insets and returns a
// container pinned to both sides of the root view, the way the cover, header and footer xibs do.
- (UIView *)edgePinnedContainerWithLeftInset:(CGFloat)left rightInset:(CGFloat)right window:(UIWindow **)windowOut {
    UIView *root = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 400, 400)];
    UIView *container = [UIView new];
    container.translatesAutoresizingMaskIntoConstraints = NO;
    [root addSubview:container];
    [NSLayoutConstraint activateConstraints:@[
        [container.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [root.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [container.topAnchor constraintEqualToAnchor:root.topAnchor],
        [container.heightAnchor constraintEqualToConstant:100]
    ]];
    self.viewController.view = root;
    self.viewController.additionalSafeAreaInsets = UIEdgeInsetsMake(0, left, 0, right);

    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 400, 400)];
    window.rootViewController = self.viewController;
    window.hidden = NO;
    [root setNeedsLayout];
    [root layoutIfNeeded];
    *windowOut = window;
    return container;
}

// A notched iPhone in landscape has the same inset on both sides. In-apps have always
// run edge to edge there, so the side pins must stay on the view's edges.
- (void)testEvenSideInsetsKeepContentEdgeToEdge {
    UIWindow *window = nil;
    UIView *container = [self edgePinnedContainerWithLeftInset:62 rightInset:62 window:&window];
    UIView *root = self.viewController.view;

    XCTAssertEqualWithAccuracy(root.safeAreaInsets.left, 62, 0.5, @"the test window did not apply the insets");
    XCTAssertEqualWithAccuracy(root.safeAreaInsets.right, 62, 0.5);
    XCTAssertEqualWithAccuracy(CGRectGetMinX(container.frame), 0, 0.5);
    XCTAssertEqualWithAccuracy(CGRectGetMaxX(container.frame), CGRectGetMaxX(root.bounds), 0.5);
    window.hidden = YES;
}

// A foldable has an inset on one side only (the strip beside the closed screen).
// Content must stop at it.
- (void)testUnevenSideInsetsKeepContentInsideSafeArea {
    UIWindow *window = nil;
    UIView *container = [self edgePinnedContainerWithLeftInset:0 rightInset:84 window:&window];
    UIView *root = self.viewController.view;

    XCTAssertEqualWithAccuracy(root.safeAreaInsets.right, 84, 0.5, @"the test window did not apply the insets");
    XCTAssertEqualWithAccuracy(CGRectGetMinX(container.frame), 0, 0.5);
    XCTAssertEqualWithAccuracy(CGRectGetMaxX(container.frame), CGRectGetMaxX(root.bounds) - 84, 0.5);
    window.hidden = YES;
}

- (void)testInsetsIgnoringEvenSides {
    UIEdgeInsets even = [CTInAppDisplayViewController insetsIgnoringEvenSides:UIEdgeInsetsMake(20, 62, 21, 62)];
    XCTAssertTrue(UIEdgeInsetsEqualToEdgeInsets(even, UIEdgeInsetsMake(20, 0, 21, 0)), @"%@", NSStringFromUIEdgeInsets(even));

    UIEdgeInsets uneven = [CTInAppDisplayViewController insetsIgnoringEvenSides:UIEdgeInsetsMake(0, 0, 21, 84)];
    XCTAssertTrue(UIEdgeInsetsEqualToEdgeInsets(uneven, UIEdgeInsetsMake(0, 0, 21, 84)), @"%@", NSStringFromUIEdgeInsets(uneven));

    UIEdgeInsets none = [CTInAppDisplayViewController insetsIgnoringEvenSides:UIEdgeInsetsMake(62, 0, 34, 0)];
    XCTAssertTrue(UIEdgeInsetsEqualToEdgeInsets(none, UIEdgeInsetsMake(62, 0, 34, 0)), @"%@", NSStringFromUIEdgeInsets(none));
}

// A full-width HTML in-app ends at the strip on a closed foldable, and its close button
// overhangs that edge by half its width. The whole button has to stay out of the strip.
- (void)testHTMLCloseButtonStaysOutOfTrailingInset {
    // 678 wide, 84 strip: web view ends at 594, button would start at 594 - 20 = 574.
    CGFloat x = [CTInAppHTMLViewController closeButtonX:574 width:40 containerWidth:678 leadingInset:0 trailingInset:84];
    XCTAssertEqualWithAccuracy(x, 554, 0.01);

    // Already clear of the strip: unchanged.
    x = [CTInAppHTMLViewController closeButtonX:500 width:40 containerWidth:678 leadingInset:0 trailingInset:84];
    XCTAssertEqualWithAccuracy(x, 500, 0.01);

    // No inset on that side (a regular iPhone): unchanged, as before.
    x = [CTInAppHTMLViewController closeButtonX:854 width:40 containerWidth:874 leadingInset:0 trailingInset:0];
    XCTAssertEqualWithAccuracy(x, 854, 0.01);
}

// With the strip on the left the web view ends at the screen edge, so the overhanging
// close button would be half off screen. The whole button has to stay on screen.
- (void)testHTMLCloseButtonStaysOnScreenWithLeadingInset {
    // 678 wide, 84 strip on the left: web view ends at 678, button would start at 658.
    CGFloat x = [CTInAppHTMLViewController closeButtonX:658 width:40 containerWidth:678 leadingInset:84 trailingInset:0];
    XCTAssertEqualWithAccuracy(x, 638, 0.01);

    // Already on screen: unchanged.
    x = [CTInAppHTMLViewController closeButtonX:500 width:40 containerWidth:678 leadingInset:84 trailingInset:0];
    XCTAssertEqualWithAccuracy(x, 500, 0.01);
}

// A fixed width wider than the space beside the strip must be cut to fit. Uncapped, a strip
// on the left pushes the web view and its close button past the right screen edge.
- (void)testHTMLFixedWidthIsCappedToAvailableWidth {
    // Closed foldable in landscape: 678 wide, 84 strip on the left, 594 left.
    CGFloat width = [CTInAppHTMLViewController fixedWidth:650 cappedToAvailableWidth:594];
    XCTAssertEqualWithAccuracy(width, 594, 0.01);
    // The web view then ends at the screen edge, not past it.
    XCTAssertLessThanOrEqual(84 + width, 678);
    // Already fits: unchanged.
    XCTAssertEqualWithAccuracy([CTInAppHTMLViewController fixedWidth:300 cappedToAvailableWidth:594], 300, 0.01);
    XCTAssertEqualWithAccuracy([CTInAppHTMLViewController fixedWidth:300 cappedToAvailableWidth:0], 300, 0.01);
}

#pragma mark PiP tests

- (CTPiPContainerView *)pipContainerAtPosition:(NSString *)position {
    CTPiPConfigModel *config = [CTPiPConfigModel modelFromJSON:@{ @"position": position, @"width": @40 }];
    CTPiPMediaModel *media = [CTPiPMediaModel modelFromJSON:@{ @"url": @"https://example.com/a.png" }];
    CTPiPMediaView *mediaView = [[CTPiPMediaView alloc] initWithMedia:media];
    return [[CTPiPContainerView alloc] initWithConfig:config showClose:NO mediaView:mediaView];
}

// A foldable's outer screen has a wide strip on one side. Centre must be the middle of what is left.
- (void)testPiPCenterPositionIsCentredBetweenUnevenSideInsets {
    CGRect bounds = CGRectMake(0, 0, 466, 678);
    UIEdgeInsets insets = UIEdgeInsetsMake(0, 0, 0, 84);

    CTPiPContainerView *center = [self pipContainerAtPosition:@"center"];
    [center placeInitialPositionInBounds:bounds safeAreaInsets:insets];
    CTPiPContainerView *left = [self pipContainerAtPosition:@"center-left"];
    [left placeInitialPositionInBounds:bounds safeAreaInsets:insets];
    CTPiPContainerView *right = [self pipContainerAtPosition:@"center-right"];
    [right placeInitialPositionInBounds:bounds safeAreaInsets:insets];

    XCTAssertEqualWithAccuracy(CGRectGetMidX(center.frame), (466.0 - 84.0) / 2.0, 0.5);
    XCTAssertEqualWithAccuracy(CGRectGetMinX(center.frame) - CGRectGetMinX(left.frame),
                               CGRectGetMinX(right.frame) - CGRectGetMinX(center.frame), 0.5);
}

// Upside down the PiP is laid out in a frame turned half a turn and then mirrored back,
// so the strip must still be avoided on the side of the window it is really on.
- (void)testPiPUpsideDownKeepsClearOfUnevenSideInset {
    CGRect bounds = CGRectMake(0, 0, 466, 678);
    UIEdgeInsets insets = UIEdgeInsetsMake(0, 0, 0, 84);

    for (NSString *position in @[@"center", @"center-left", @"center-right"]) {
        CTPiPContainerView *pip = [self pipContainerAtPosition:position];
        [pip placeInitialPositionInBounds:bounds safeAreaInsets:insets];
        [pip applyDeviceOrientation:UIDeviceOrientationPortraitUpsideDown windowBounds:bounds safeAreaInsets:insets];

        XCTAssertGreaterThanOrEqual(CGRectGetMinX(pip.frame), -0.5, @"%@ %@", position, NSStringFromCGRect(pip.frame));
        XCTAssertLessThanOrEqual(CGRectGetMaxX(pip.frame), 466.0 - 84.0 + 0.5, @"%@ %@", position, NSStringFromCGRect(pip.frame));
        if ([position isEqualToString:@"center"]) {
            XCTAssertEqualWithAccuracy(pip.center.x, (466.0 - 84.0) / 2.0, 0.5);
        }
    }
}

// Equal side insets: upside down is the plain mirror of portrait, as before.
- (void)testPiPUpsideDownIsUnchangedWithEvenSideInsets {
    CGRect bounds = CGRectMake(0, 0, 402, 874);
    UIEdgeInsets insets = UIEdgeInsetsMake(62, 0, 34, 0);
    CTPiPContainerView *portrait = [self pipContainerAtPosition:@"center-left"];
    [portrait placeInitialPositionInBounds:bounds safeAreaInsets:insets];
    CTPiPContainerView *flipped = [self pipContainerAtPosition:@"center-left"];
    [flipped placeInitialPositionInBounds:bounds safeAreaInsets:insets];
    [flipped applyDeviceOrientation:UIDeviceOrientationPortraitUpsideDown windowBounds:bounds safeAreaInsets:insets];

    XCTAssertEqualWithAccuracy(flipped.center.x, 402.0 - portrait.center.x, 0.5);
    XCTAssertEqualWithAccuracy(flipped.center.y, 874.0 - portrait.center.y, 0.5);
}

// Closed foldable held in landscape: the PiP is turned by hand. After unfolding, the safe
// area callback can run before layout. It must clear that turn, not just record the new size.
- (void)testPiPSafeAreaChangeClearsStaleTransformOffMainScreen {
    CTInAppNotification *notification = [[CTInAppNotification alloc] initWithJSON:@{ @"ti": @1 }];
    CTPiPWindowControllerOffMainScreen *controller = [[CTPiPWindowControllerOffMainScreen alloc] initWithNotification:notification];
    CGRect closed = CGRectMake(0, 0, 466, 678);
    CGRect open = CGRectMake(0, 0, 951, 669);
    controller.view = [[UIView alloc] initWithFrame:closed];

    CTPiPContainerView *pip = [self pipContainerAtPosition:@"center"];
    [controller.view addSubview:pip];
    [controller setValue:pip forKey:@"containerView"];
    [controller setValue:@YES forKey:@"hasPerformedInitialLayout"];
    [pip placeInitialPositionInBounds:closed safeAreaInsets:UIEdgeInsetsZero];
    [pip applyDeviceOrientation:UIDeviceOrientationLandscapeLeft windowBounds:closed safeAreaInsets:UIEdgeInsetsZero];
    XCTAssertFalse(CGAffineTransformIsIdentity(pip.transform));

    controller.view.frame = open;
    [controller viewSafeAreaInsetsDidChange];

    XCTAssertTrue(CGAffineTransformIsIdentity(pip.transform));
    XCTAssertTrue(CGRectContainsRect(open, pip.frame), @"%@", NSStringFromCGRect(pip.frame));
}

- (CTPiPContainerView *)pipInController:(CTPiPWindowControllerFixedAppOrientation *)controller
                           windowBounds:(CGRect)bounds {
    controller.view = [[UIView alloc] initWithFrame:bounds];
    CTPiPContainerView *pip = [self pipContainerAtPosition:@"bottom-right"];
    [controller.view addSubview:pip];
    [controller setValue:pip forKey:@"containerView"];
    [controller setValue:@YES forKey:@"hasPerformedInitialLayout"];
    [pip placeInitialPositionInBounds:bounds safeAreaInsets:UIEdgeInsetsZero];
    return pip;
}

// ROT-3: the app stays in landscape when the iPhone is turned upside down, but the PiP
// followed the device and was turned by hand inside a window that had already turned.
- (void)testPiPClearsHandRotationWhenWindowTurnedWithApp {
    CTInAppNotification *notification = [[CTInAppNotification alloc] initWithJSON:@{ @"ti": @1 }];
    CTPiPWindowControllerFixedAppOrientation *controller = [[CTPiPWindowControllerFixedAppOrientation alloc] initWithNotification:notification];
    controller.testAppOrientation = UIInterfaceOrientationLandscapeRight;
    CGRect landscape = CGRectMake(0, 0, 874, 402);
    CTPiPContainerView *pip = [self pipInController:controller windowBounds:landscape];
    [pip applyDeviceOrientation:UIDeviceOrientationPortraitUpsideDown windowBounds:landscape safeAreaInsets:UIEdgeInsetsZero];

    [controller layoutForAppOrientation];

    // Same size and corner as a PiP placed fresh in that landscape window.
    CTPiPContainerView *expected = [self pipContainerAtPosition:@"bottom-right"];
    [expected placeInitialPositionInBounds:landscape safeAreaInsets:UIEdgeInsetsZero];
    XCTAssertTrue(CGAffineTransformIsIdentity(pip.transform));
    XCTAssertTrue(CGRectEqualToRect(CGRectIntegral(pip.frame), CGRectIntegral(expected.frame)),
                  @"%@ vs %@", NSStringFromCGRect(pip.frame), NSStringFromCGRect(expected.frame));
}

// A window still portrait while the app is in landscape is turned by hand to the app's side.
- (void)testPiPTurnsByHandWhenWindowStayedPortrait {
    CTInAppNotification *notification = [[CTInAppNotification alloc] initWithJSON:@{ @"ti": @1 }];
    CGRect portrait = CGRectMake(0, 0, 402, 874);

    CTPiPWindowControllerFixedAppOrientation *left = [[CTPiPWindowControllerFixedAppOrientation alloc] initWithNotification:notification];
    left.testAppOrientation = UIInterfaceOrientationLandscapeLeft;
    CTPiPContainerView *leftPip = [self pipInController:left windowBounds:portrait];
    [left layoutForAppOrientation];
    // Interface landscape left is the device turned to landscape right: a -90 degree turn.
    XCTAssertEqualWithAccuracy(leftPip.transform.b, -1.0, 0.001);

    CTPiPWindowControllerFixedAppOrientation *right = [[CTPiPWindowControllerFixedAppOrientation alloc] initWithNotification:notification];
    right.testAppOrientation = UIInterfaceOrientationLandscapeRight;
    CTPiPContainerView *rightPip = [self pipInController:right windowBounds:portrait];
    [right layoutForAppOrientation];
    XCTAssertEqualWithAccuracy(rightPip.transform.b, 1.0, 0.001);
}

// A portrait app keeps the PiP upright with it, however the device is held.
- (void)testPiPStaysUnturnedInPortraitApp {
    CTInAppNotification *notification = [[CTInAppNotification alloc] initWithJSON:@{ @"ti": @1 }];
    CTPiPWindowControllerFixedAppOrientation *controller = [[CTPiPWindowControllerFixedAppOrientation alloc] initWithNotification:notification];
    controller.testAppOrientation = UIInterfaceOrientationPortrait;
    CTPiPContainerView *pip = [self pipInController:controller windowBounds:CGRectMake(0, 0, 402, 874)];

    [controller layoutForAppOrientation];

    XCTAssertTrue(CGAffineTransformIsIdentity(pip.transform));
}

- (void)testPiPCenterPositionIsUnchangedWithEvenSideInsets {
    CGRect bounds = CGRectMake(0, 0, 874, 402);
    CTPiPContainerView *center = [self pipContainerAtPosition:@"center"];
    [center placeInitialPositionInBounds:bounds safeAreaInsets:UIEdgeInsetsMake(0, 62, 21, 62)];

    XCTAssertEqualWithAccuracy(CGRectGetMidX(center.frame), 437.0, 0.5);
    XCTAssertEqualWithAccuracy(CGRectGetMidY(center.frame), 201.0, 0.5);
}

// Rotating an unfolded foldable with a full screen HTML in-app showing: the web view is
// first sized with the portrait safe area, then has to move out of the side strip.
- (void)testHTMLWebViewIsSizedAgainWhenSafeAreaChangesAfterTransition {
    NSDictionary *inApp = @{ @"ti": @1, @"format": @"custom-html", @"d": @{ @"html": @"<p>full</p>" },
                             @"w": @{ @"pos": @"c", @"xp": @100, @"yp": @100, @"dk": @NO, @"sc": @YES } };
    CTInAppNotification *notification = [[CTInAppNotification alloc] initWithJSON:inApp];
    XCTAssertNil(notification.error);
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount" accountToken:@"testToken"];
    CTInAppHTMLViewControllerFixedSafeArea *controller = [[CTInAppHTMLViewControllerFixedSafeArea alloc] initWithNotification:notification config:config];
    controller.testSafeAreaInsets = UIEdgeInsetsMake(82, 0, 34, 0);
    [controller loadViewIfNeeded];

    UIView *webView = [controller.view viewWithTag:188293];
    XCTAssertNotNil(webView);
    XCTAssertTrue(CGRectEqualToRect(webView.frame, CGRectMake(0, 82, 951, 553)), @"%@", NSStringFromCGRect(webView.frame));

    // Same safe area: nothing moves and no second close button is added.
    [controller transitionDidSettle];
    XCTAssertTrue(CGRectEqualToRect(webView.frame, CGRectMake(0, 82, 951, 553)), @"%@", NSStringFromCGRect(webView.frame));

    controller.testSafeAreaInsets = UIEdgeInsetsMake(0, 0, 34, 84);
    [controller transitionDidSettle];
    XCTAssertTrue(CGRectEqualToRect(webView.frame, CGRectMake(0, 0, 867, 635)), @"%@", NSStringFromCGRect(webView.frame));

    NSUInteger closeButtons = 0;
    for (UIView *subview in controller.view.subviews) {
        if ([subview isKindOfClass:[UIControl class]]) {
            closeButtons++;
            XCTAssertLessThanOrEqual(CGRectGetMaxX(subview.frame), 867.0, @"%@", NSStringFromCGRect(subview.frame));
        }
    }
    XCTAssertEqual(closeButtons, 1);
}

// On a regular notched iPhone a top HTML banner keeps its close button on the web view's
// corner. Moving it below the top safe area is only for full height in-apps.
- (void)testHTMLTopBannerCloseButtonStaysOnWebViewCornerOnNotchedIPhone {
    NSDictionary *inApp = @{ @"ti": @1, @"d": @{ @"html": @"<p>banner</p>" },
                             @"w": @{ @"pos": @"t", @"xp": @90, @"yp": @30, @"dk": @NO, @"sc": @YES } };
    CTInAppNotification *notification = [[CTInAppNotification alloc] initWithJSON:inApp];
    XCTAssertNil(notification.error);
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount" accountToken:@"testToken"];
    CTInAppHTMLViewControllerFixedSafeArea *controller = [[CTInAppHTMLViewControllerFixedSafeArea alloc] initWithNotification:notification config:config];
    // iPhone 17 Pro in portrait.
    controller.testContainerSize = CGSizeMake(402, 874);
    controller.testSafeAreaInsets = UIEdgeInsetsMake(62, 0, 34, 0);
    controller.testStatusBarHeight = 54;
    [controller loadViewIfNeeded];

    UIView *webView = [controller.view viewWithTag:188293];
    XCTAssertNotNil(webView);
    XCTAssertEqualWithAccuracy(webView.frame.origin.y, 40.0, 0.01, @"%@", NSStringFromCGRect(webView.frame));

    UIView *closeButton = nil;
    for (UIView *subview in controller.view.subviews) {
        if ([subview isKindOfClass:[UIControl class]]) {
            closeButton = subview;
        }
    }
    XCTAssertNotNil(closeButton);
    // Half the button above the web view's top edge, as on master: 40 - 20.
    XCTAssertEqualWithAccuracy(closeButton.frame.origin.y, 20.0, 0.01, @"%@", NSStringFromCGRect(closeButton.frame));
}

// On an unfolded iPhone Duo the clock pill covers the top right corner below a 2 pt status
// bar, so a centred HTML in-app's close button has to move below the top safe area.
- (void)testHTMLCloseButtonMovesBelowClockPillOnUnfoldedFoldable {
    NSDictionary *inApp = @{ @"ti": @1, @"d": @{ @"html": @"<p>centred</p>" },
                             @"w": @{ @"pos": @"c", @"xp": @90, @"yp": @95, @"dk": @NO, @"sc": @YES } };
    CTInAppNotification *notification = [[CTInAppNotification alloc] initWithJSON:inApp];
    XCTAssertNil(notification.error);
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount" accountToken:@"testToken"];
    CTInAppHTMLViewControllerFixedSafeArea *controller = [[CTInAppHTMLViewControllerFixedSafeArea alloc] initWithNotification:notification config:config];
    // iPhone Duo unfolded, portrait.
    controller.testContainerSize = CGSizeMake(669, 951);
    controller.testSafeAreaInsets = UIEdgeInsetsMake(82, 0, 34, 0);
    controller.testStatusBarHeight = 2;
    [controller loadViewIfNeeded];

    UIView *closeButton = nil;
    for (UIView *subview in controller.view.subviews) {
        if ([subview isKindOfClass:[UIControl class]]) {
            closeButton = subview;
        }
    }
    XCTAssertNotNil(closeButton);
    XCTAssertGreaterThanOrEqual(closeButton.frame.origin.y, 82.0, @"%@", NSStringFromCGRect(closeButton.frame));
}

// Unfolding with the in-app showing: the first layout can read the new safe area with a stale
// status bar height, which puts the close button under the clock pill. Once the transition
// settles with the real status bar height, the button has to move below the pill.
- (void)testHTMLCloseButtonMovesBelowClockPillWhenStatusBarSettlesAfterTransition {
    NSDictionary *inApp = @{ @"ti": @1, @"d": @{ @"html": @"<p>centred</p>" },
                             @"w": @{ @"pos": @"c", @"xp": @90, @"yp": @95, @"dk": @NO, @"sc": @YES } };
    CTInAppNotification *notification = [[CTInAppNotification alloc] initWithJSON:inApp];
    XCTAssertNil(notification.error);
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount" accountToken:@"testToken"];
    CTInAppHTMLViewControllerFixedSafeArea *controller = [[CTInAppHTMLViewControllerFixedSafeArea alloc] initWithNotification:notification config:config];
    controller.testContainerSize = CGSizeMake(669, 951);
    controller.testSafeAreaInsets = UIEdgeInsetsMake(82, 0, 34, 0);
    controller.testStatusBarHeight = 54;
    [controller loadViewIfNeeded];

    UIView *closeButton = nil;
    for (UIView *subview in controller.view.subviews) {
        if ([subview isKindOfClass:[UIControl class]]) {
            closeButton = subview;
        }
    }
    XCTAssertLessThan(closeButton.frame.origin.y, 82.0, @"%@", NSStringFromCGRect(closeButton.frame));

    // Same safe area, real status bar height.
    controller.testStatusBarHeight = 2;
    [controller transitionDidSettle];

    NSUInteger closeButtons = 0;
    for (UIView *subview in controller.view.subviews) {
        if ([subview isKindOfClass:[UIControl class]]) {
            closeButtons++;
            closeButton = subview;
        }
    }
    XCTAssertEqual(closeButtons, 1);
    XCTAssertGreaterThanOrEqual(closeButton.frame.origin.y, 82.0, @"%@", NSStringFromCGRect(closeButton.frame));
}

- (void)testTopSafeAreaIsMostlyOutsideStatusBar {
    // Unfolded iPhone Duo, portrait.
    XCTAssertTrue([CTInAppHTMLViewController topSafeAreaIsMostlyOutsideStatusBar:82 statusBarHeight:2]);
    // iPhone 17 Pro, portrait.
    XCTAssertFalse([CTInAppHTMLViewController topSafeAreaIsMostlyOutsideStatusBar:62 statusBarHeight:54]);
    // Phone without a notch, and any phone in landscape.
    XCTAssertFalse([CTInAppHTMLViewController topSafeAreaIsMostlyOutsideStatusBar:20 statusBarHeight:20]);
    XCTAssertFalse([CTInAppHTMLViewController topSafeAreaIsMostlyOutsideStatusBar:0 statusBarHeight:0]);
}

// With two app windows side by side, the AIB window must be sized for the scene it is in,
// not for the first active scene in connectedScenes.
- (void)testAIBWindowFrameUsesTheSceneItIsGiven {
    id coordinateSpace = OCMProtocolMock(@protocol(UICoordinateSpace));
    OCMStub([coordinateSpace bounds]).andReturn(CGRectMake(0, 0, 500, 800));
    id scene = OCMClassMock([UIWindowScene class]);
    OCMStub([scene coordinateSpace]).andReturn(coordinateSpace);
    OCMStub([scene windows]).andReturn(@[]);

    NSDictionary *inApp = @{ @"ti": @1, @"d": @{ @"html": @"<p>banner</p>" },
                             @"w": @{ @"pos": @"t", @"xp": @100, @"yp": @30, @"dk": @NO, @"sc": @NO, @"aspectRatio": @5 } };
    CTInAppNotification *notification = [[CTInAppNotification alloc] initWithJSON:inApp];
    XCTAssertNil(notification.error);
    CTInAppDisplayViewControllerMock *controller = [[CTInAppDisplayViewControllerMock alloc] initWithNotification:notification];
    // The insets come from the app's window, not the scene passed in, so pin them.
    id partial = OCMPartialMock(controller);
    OCMStub([partial inAppSafeAreaInsets]).andReturn(UIEdgeInsetsMake(20, 0, 34, 0));

    CGRect frame = [controller windowSceneFrame:scene];
    // A header adds the top inset to its 500 / 5 content height.
    XCTAssertTrue(CGRectEqualToRect(frame, CGRectMake(0, 0, 500, 120)), @"frame %@", NSStringFromCGRect(frame));
    [partial stopMocking];
}

// An AIB header window adds the top safe area to its content height. An AIB footer window
// is only its content height and sits on the bottom edge, with no room for the home indicator.
- (void)testAIBFooterWindowSitsOnTheBottomEdge {
    id coordinateSpace = OCMProtocolMock(@protocol(UICoordinateSpace));
    OCMStub([coordinateSpace bounds]).andReturn(CGRectMake(0, 0, 500, 800));
    id scene = OCMClassMock([UIWindowScene class]);
    OCMStub([scene coordinateSpace]).andReturn(coordinateSpace);
    OCMStub([scene windows]).andReturn(@[]);

    for (NSString *pos in @[@"t", @"b"]) {
        NSDictionary *inApp = @{ @"ti": @1, @"d": @{ @"html": @"<p>banner</p>" },
                                 @"w": @{ @"pos": pos, @"xp": @100, @"yp": @30, @"dk": @NO, @"sc": @NO, @"aspectRatio": @5 } };
        CTInAppNotification *notification = [[CTInAppNotification alloc] initWithJSON:inApp];
        XCTAssertNil(notification.error);
        CTInAppDisplayViewControllerMock *controller = [[CTInAppDisplayViewControllerMock alloc] initWithNotification:notification];
        id partial = OCMPartialMock(controller);
        OCMStub([partial inAppSafeAreaInsets]).andReturn(UIEdgeInsetsMake(62, 0, 34, 0));

        CGRect frame = [controller windowSceneFrame:scene];
        CGRect expected = [pos isEqualToString:@"t"] ? CGRectMake(0, 0, 500, 162) : CGRectMake(0, 700, 500, 100);
        XCTAssertTrue(CGRectEqualToRect(frame, expected), @"pos %@ frame %@", pos, NSStringFromCGRect(frame));
        [partial stopMocking];
    }
}

// The AIB footer web view fills its window down to the bottom edge. The header web view
// still starts below the top safe area.
- (void)testAIBFooterWebViewRunsToTheBottomEdge {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount" accountToken:@"testToken"];
    for (NSString *pos in @[@"t", @"b"]) {
        NSDictionary *inApp = @{ @"ti": @1, @"d": @{ @"html": @"<p>banner</p>" },
                                 @"w": @{ @"pos": pos, @"xp": @100, @"yp": @30, @"dk": @NO, @"sc": @NO, @"aspectRatio": @4 } };
        CTInAppNotification *notification = [[CTInAppNotification alloc] initWithJSON:inApp];
        XCTAssertNil(notification.error);
        CTInAppHTMLViewControllerFixedSafeArea *controller = [[CTInAppHTMLViewControllerFixedSafeArea alloc] initWithNotification:notification config:config];
        controller.testContainerSize = CGSizeMake(400, 874);
        controller.testSafeAreaInsets = UIEdgeInsetsMake(62, 0, 34, 0);
        [controller loadViewIfNeeded];

        BOOL isFooter = [pos isEqualToString:@"b"];
        // Window heights from windowSceneFrame: content alone for a footer, content plus the top inset for a header.
        controller.view.frame = CGRectMake(0, 0, 400, isFooter ? 100 : 162);
        [controller.view layoutIfNeeded];

        UIView *webView = [controller.view viewWithTag:188293];
        XCTAssertNotNil(webView);
        CGRect expected = isFooter ? CGRectMake(0, 0, 400, 100) : CGRectMake(0, 62, 400, 100);
        XCTAssertTrue(CGRectEqualToRect(webView.frame, expected), @"pos %@ web view %@", pos, NSStringFromCGRect(webView.frame));
    }
}

// A centered full screen Advanced Builder in-app covers the whole screen, top edge to bottom
// edge. Full screen custom HTML sends format "custom-html" and stays inside the safe area,
// even when its HTML has its own id="overlay".
- (void)testAIBInterstitialWebViewCoversTheWholeScreen {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount" accountToken:@"testToken"];
    NSString *overlayHTML = @"<body> <div id=\"overlay\"> <div id=\"content\"></div> </div> </body>";
    NSDictionary *deviceSettings = @{ @"deviceSettings": @{ @"size": @{ @"width": @428, @"height": @926 }, @"orientation": @"portrait" } };
    // Keys a custom HTML editor campaign sends, as in the "wptest" cover campaign.
    NSDictionary *customHTMLKeys = @{ @"format": @"custom-html", @"layout_type": @"cover", @"inlineHtml": @YES };
    NSArray *cases = @[
        // Advanced Builder interstitial.
        @{ @"html": overlayHTML, @"keys": deviceSettings, @"isAIB": @YES },
        // Custom HTML cover.
        @{ @"html": @"<p>full</p>", @"keys": customHTMLKeys, @"isAIB": @NO },
        // Custom HTML cover that uses id="overlay" itself.
        @{ @"html": overlayHTML, @"keys": customHTMLKeys, @"isAIB": @NO },
        // No format: treated as Advanced Builder, the HTML is not looked at.
        @{ @"html": @"<p>full</p>", @"keys": @{}, @"isAIB": @YES },
    ];
    for (NSDictionary *testCase in cases) {
        NSNumber *isAIB = testCase[@"isAIB"];
        NSMutableDictionary *inApp = [@{ @"ti": @1, @"type": @"custom-html", @"d": @{ @"html": testCase[@"html"] },
                                         @"w": @{ @"pos": @"c", @"xp": @100, @"yp": @100, @"dk": @NO, @"sc": @NO } } mutableCopy];
        [inApp addEntriesFromDictionary:testCase[@"keys"]];
        CTInAppNotification *notification = [[CTInAppNotification alloc] initWithJSON:inApp];
        XCTAssertNil(notification.error);
        CTInAppHTMLViewControllerFixedSafeArea *controller = [[CTInAppHTMLViewControllerFixedSafeArea alloc] initWithNotification:notification config:config];
        controller.testContainerSize = CGSizeMake(402, 874);
        controller.testSafeAreaInsets = UIEdgeInsetsMake(62, 0, 34, 0);
        controller.testStatusBarHeight = 54;
        [controller loadViewIfNeeded];

        UIView *webView = [controller.view viewWithTag:188293];
        XCTAssertNotNil(webView);
        CGRect expected = isAIB.boolValue ? CGRectMake(0, 0, 402, 874) : CGRectMake(0, 62, 402, 778);
        XCTAssertTrue(CGRectEqualToRect(webView.frame, expected), @"case %@ web view %@", testCase, NSStringFromCGRect(webView.frame));
    }
}

#pragma mark PiP onTap / closeOnPageSwitch tests

- (CTPiPContainerView *)pipContainerWithOnTap:(NSString *)onTap onClick:(NSDictionary *)onClick {
    NSMutableDictionary *pip = [@{ @"width": @40, @"onTap": onTap } mutableCopy];
    if (onClick) { pip[@"onClick"] = onClick; }
    CTPiPConfigModel *config = [CTPiPConfigModel modelFromJSON:pip];
    CTPiPMediaModel *media = [CTPiPMediaModel modelFromJSON:@{ @"url": @"https://example.com/a.png" }];
    CTPiPMediaView *mediaView = [[CTPiPMediaView alloc] initWithMedia:media];
    return [[CTPiPContainerView alloc] initWithConfig:config showClose:YES mediaView:mediaView];
}

- (CTPiPControlsView *)pipControlsWithOnTap:(NSString *)onTap onClick:(NSDictionary *)onClick {
    CTPiPConfigModel *config = [CTPiPConfigModel modelFromJSON:@{ @"onTap": onTap, @"onClick": onClick }];
    return [[CTPiPControlsView alloc] initWithConfig:config isVideoType:NO];
}

// onTap parses the three known values; anything else — missing, unknown, wrong type or an
// explicit JSON null — falls back to the controls default without raising.
- (void)testPiPOnTapParsing {
    XCTAssertEqual([CTPiPConfigModel modelFromJSON:@{ @"onTap": @"controls" }].onTap, CTPiPOnTapActionControls);
    XCTAssertEqual([CTPiPConfigModel modelFromJSON:@{ @"onTap": @"redirect" }].onTap, CTPiPOnTapActionRedirect);
    XCTAssertEqual([CTPiPConfigModel modelFromJSON:@{ @"onTap": @"expand" }].onTap, CTPiPOnTapActionExpand);
    XCTAssertEqual([CTPiPConfigModel modelFromJSON:@{}].onTap, CTPiPOnTapActionControls);
    XCTAssertEqual([CTPiPConfigModel modelFromJSON:@{ @"onTap": @"bogus" }].onTap, CTPiPOnTapActionControls);
    XCTAssertEqual([CTPiPConfigModel modelFromJSON:@{ @"onTap": @42 }].onTap, CTPiPOnTapActionControls);
    XCTAssertEqual([CTPiPConfigModel modelFromJSON:@{ @"onTap": [NSNull null] }].onTap, CTPiPOnTapActionControls);
}

// closeOnPageSwitch accepts only a real boolean; missing, null or a non-number defaults to NO
// without raising (NSNull / NSString do not respond to boolValue safely here).
- (void)testPiPCloseOnPageSwitchParsing {
    XCTAssertTrue([CTPiPConfigModel modelFromJSON:@{ @"closeOnPageSwitch": @YES }].closeOnPageSwitch);
    XCTAssertFalse([CTPiPConfigModel modelFromJSON:@{ @"closeOnPageSwitch": @NO }].closeOnPageSwitch);
    XCTAssertFalse([CTPiPConfigModel modelFromJSON:@{}].closeOnPageSwitch);
    XCTAssertFalse([CTPiPConfigModel modelFromJSON:@{ @"closeOnPageSwitch": [NSNull null] }].closeOnPageSwitch);
    XCTAssertFalse([CTPiPConfigModel modelFromJSON:@{ @"closeOnPageSwitch": @"true" }].closeOnPageSwitch);
}

// controls mode hides the auxiliary controls at launch (tap reveals them); redirect and expand
// keep them visible for the life of the PiP.
- (void)testPiPInitialControlVisibilityPerMode {
    CTPiPContainerView *controls = [self pipContainerWithOnTap:@"controls" onClick:nil];
    [controls applyInitialControlVisibility];
    XCTAssertFalse([[controls valueForKey:@"controlsVisible"] boolValue]);

    CTPiPContainerView *redirect = [self pipContainerWithOnTap:@"redirect"
                                                        onClick:@{ @"type": @"url", @"ios": @"https://x.com" }];
    [redirect applyInitialControlVisibility];
    XCTAssertTrue([[redirect valueForKey:@"controlsVisible"] boolValue]);

    CTPiPContainerView *expand = [self pipContainerWithOnTap:@"expand" onClick:nil];
    [expand applyInitialControlVisibility];
    XCTAssertTrue([[expand valueForKey:@"controlsVisible"] boolValue]);
}

// The small link button shows for an actionable onClick in controls / expand mode, but is
// hidden in redirect mode (the whole surface is the link) and absent with no actionable onClick.
- (void)testPiPLinkButtonVisibilityPerMode {
    NSDictionary *urlClick = @{ @"type": @"url", @"ios": @"https://x.com" };
    XCTAssertNotNil([[self pipControlsWithOnTap:@"controls" onClick:urlClick] valueForKey:@"deeplinkButton"]);
    XCTAssertNotNil([[self pipControlsWithOnTap:@"expand" onClick:urlClick] valueForKey:@"deeplinkButton"]);
    XCTAssertNil([[self pipControlsWithOnTap:@"redirect" onClick:urlClick] valueForKey:@"deeplinkButton"]);
    XCTAssertNil([[self pipControlsWithOnTap:@"controls" onClick:@{ @"type": @"close" }] valueForKey:@"deeplinkButton"]);
}

- (CTPiPControlsView *)pipControlsWithOnTap:(NSString *)onTap controls:(NSDictionary *)controls {
    CTPiPConfigModel *config = [CTPiPConfigModel modelFromJSON:@{ @"onTap": onTap, @"controls": controls }];
    return [[CTPiPControlsView alloc] initWithConfig:config isVideoType:NO];
}

// The expand/collapse button shows when controls.expandCollapse is ticked in controls / redirect
// mode, but is hidden in expand mode — a tap anywhere on the PiP already expands/collapses it.
// The dashboard still sends expandCollapse: true in expand mode so SDKs that predate onTap keep
// the expand button as their only way to expand.
- (void)testPiPExpandButtonHiddenInExpandMode {
    NSDictionary *ticked = @{ @"expandCollapse": @YES };
    XCTAssertNotNil([[self pipControlsWithOnTap:@"controls" controls:ticked] valueForKey:@"expandCollapseButton"]);
    XCTAssertNotNil([[self pipControlsWithOnTap:@"redirect" controls:ticked] valueForKey:@"expandCollapseButton"]);
    XCTAssertNil([[self pipControlsWithOnTap:@"expand" controls:ticked] valueForKey:@"expandCollapseButton"]);
    // Not ticked: no expand button in any mode, as before.
    for (NSString *mode in @[@"controls", @"redirect", @"expand"]) {
        XCTAssertNil([[self pipControlsWithOnTap:mode controls:@{}] valueForKey:@"expandCollapseButton"], @"%@", mode);
    }
}

// In redirect mode with an actionable onClick the whole CTA overlay is exposed to VoiceOver as
// a button carrying the c2a. A non-actionable redirect, and controls mode, leave it silent.
- (void)testPiPRedirectOverlayIsAccessibilityButton {
    CTPiPContainerView *redirect = [self pipContainerWithOnTap:@"redirect"
                                                        onClick:@{ @"type": @"url", @"ios": @"https://x.com", @"c2a": @"Shop now" }];
    CTPiPCTAOverlayView *overlay = [redirect valueForKey:@"ctaOverlay"];
    XCTAssertTrue(overlay.isAccessibilityElement);
    XCTAssertTrue((overlay.accessibilityTraits & UIAccessibilityTraitButton) != 0);
    XCTAssertEqualObjects(overlay.accessibilityLabel, @"Shop now");

    CTPiPContainerView *noAction = [self pipContainerWithOnTap:@"redirect" onClick:@{ @"type": @"close" }];
    XCTAssertFalse(((CTPiPCTAOverlayView *)[noAction valueForKey:@"ctaOverlay"]).isAccessibilityElement);

    CTPiPContainerView *controls = [self pipContainerWithOnTap:@"controls"
                                                        onClick:@{ @"type": @"url", @"ios": @"https://x.com" }];
    XCTAssertFalse(((CTPiPCTAOverlayView *)[controls valueForKey:@"ctaOverlay"]).isAccessibilityElement);
}

// In expand mode the expand/collapse button is hidden, so the CTA overlay itself must be the
// VoiceOver-operable expand/collapse control, labelled for the collapsed starting state.
- (void)testPiPExpandOverlayIsAccessibilityButton {
    CTPiPContainerView *expand = [self pipContainerWithOnTap:@"expand" onClick:nil];
    CTPiPCTAOverlayView *overlay = [expand valueForKey:@"ctaOverlay"];
    XCTAssertTrue(overlay.isAccessibilityElement);
    XCTAssertTrue((overlay.accessibilityTraits & UIAccessibilityTraitButton) != 0);
    XCTAssertEqualObjects(overlay.accessibilityLabel, @"Expand");

    // Activating the overlay as VoiceOver would flips the state and re-labels the button
    // to the next action, so the label always names what a double-tap will do.
    [overlay accessibilityActivate];
    XCTAssertEqualObjects(overlay.accessibilityLabel, @"Collapse");
    [overlay accessibilityActivate];
    XCTAssertEqualObjects(overlay.accessibilityLabel, @"Expand");
}

// A missing c2a falls back to a generic label so VoiceOver still announces the button.
- (void)testPiPRedirectOverlayLabelFallsBackWhenNoC2A {
    CTPiPContainerView *redirect = [self pipContainerWithOnTap:@"redirect"
                                                        onClick:@{ @"type": @"url", @"ios": @"https://x.com" }];
    CTPiPCTAOverlayView *overlay = [redirect valueForKey:@"ctaOverlay"];
    XCTAssertTrue(overlay.isAccessibilityElement);
    XCTAssertEqualObjects(overlay.accessibilityLabel, @"Open");
}

// The page-switch monitor compares the source screen against the current top-most controller,
// so the walk must follow navigation pushes, tab selection and modal presentation.
- (void)testPiPTopMostViewControllerWalk {
    CTInAppNotification *notification = [[CTInAppNotification alloc] initWithJSON:@{ @"ti": @1 }];
    CTPiPWindowController *controller = [[CTPiPWindowController alloc] initWithNotification:notification];

    XCTAssertNil([controller topMostViewControllerFrom:nil]);

    UIViewController *plain = [UIViewController new];
    XCTAssertEqualObjects([controller topMostViewControllerFrom:plain], plain);

    UIViewController *root = [UIViewController new];
    UIViewController *pushed = [UIViewController new];
    UINavigationController *nav = [UINavigationController new];
    nav.viewControllers = @[root, pushed];
    XCTAssertEqualObjects([controller topMostViewControllerFrom:nav], pushed);

    UIViewController *tabA = [UIViewController new];
    UIViewController *tabB = [UIViewController new];
    UITabBarController *tab = [UITabBarController new];
    tab.viewControllers = @[tabA, tabB];
    tab.selectedIndex = 1;
    XCTAssertEqualObjects([controller topMostViewControllerFrom:tab], tabB);

    // A modally presented controller is the top-most, even over a tab base.
    id baseMock = OCMPartialMock(tabA);
    OCMStub([baseMock presentedViewController]).andReturn(plain);
    tab.selectedIndex = 0;
    XCTAssertEqualObjects([controller topMostViewControllerFrom:tab], plain);
    [baseMock stopMocking];
}

@end
