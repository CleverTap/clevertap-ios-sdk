#import <UIKit/UIKit.h>
#import "CTConstants.h"

@interface CTInAppPassThroughWindow : UIWindow
@end

@protocol CTInAppPassThroughViewDelegate <NSObject>
@required
- (void)viewWillPassThroughTouch;
@end

@interface CTInAppPassThroughView : UIView
@property (nonatomic, weak) id<CTInAppPassThroughViewDelegate> delegate;
@end

@interface CTInAppDisplayViewController () <CTInAppPassThroughViewDelegate> {
}

@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong, readwrite) CTInAppNotification *notification;
@property (nonatomic, assign) BOOL shouldPassThroughTouches;
@property (nonatomic, assign) BOOL textScalingEnabled;

- (void)showFromWindow:(BOOL)animated;
- (void)handleNotificationDidShow;
- (void)hideFromWindow:(BOOL)animated;
- (void)hideFromWindow:(BOOL)animated withCompletion:(void (^)(void))completion;

- (void)tappedDismiss;
- (void)buttonTapped:(UIButton*)button;
- (void)triggerCloseActionWithCallToAction:(NSString *)callToAction elementId:(NSString *)elementId;
- (void)handleButtonClickFromIndex:(int)index;
- (void)handleImageTapGesture;
// Raises the Notification Clicked event for the given action, enriching the
// extras with the Split of Clicks descriptors (wzrk_action / wzrk_data) and
// deduping repeated triggers. Returns NO if an action was already triggered.
- (void)notifyDelegateActionTriggered:(CTNotificationAction *)action withExtras:(NSMutableDictionary *)extras;
- (UIButton*)setupViewForButton:(UIButton *)buttonView withData:(CTNotificationButton *)button withIndex:(NSInteger)index;

// Keeps room for at least one full line in the label, so text that runs out of space ends
// with "..." instead of being cut through the middle. The room follows text size changes.
- (void)keepFirstLineVisibleInLabel:(UILabel *)label;

- (void)applyTextScaleToLabel:(UILabel *)label forTextStyle:(UIFontTextStyle)textStyle;

- (void)announceInAppShown;

// Bounds of the area the in-app is presented in, taken from its window scene.
// Use this instead of [UIScreen mainScreen].bounds, which on devices with more
// than one display (for example a foldable) can describe a different display
// than the one the app's scene is on.
- (CGRect)inAppContainerBounds;

// Scene the in-app is (or will be) shown in. nil when no scene is active yet.
- (UIWindowScene *)presentationScene;

// Safe area insets of that same scene, so they match inAppContainerBounds.
- (UIEdgeInsets)inAppSafeAreaInsets;

// Called when a rotation or resize has finished. The layout done while it ran can have
// used the old safe area, so a subclass that sizes from inAppSafeAreaInsets checks again here.
- (void)transitionDidSettle;

// Keeps an aspect-ratio container, and the close button on its corner, inside the
// safe area on screens shorter or narrower than the xib expects.
- (void)keepContainerInsideSafeArea:(UIView *)containerView closeButton:(UIView *)closeButton;

// Returns the insets with left and right set to zero when the two are equal
// (landscape notch), so only an inset on one side (foldable) is avoided.
+ (UIEdgeInsets)insetsIgnoringEvenSides:(UIEdgeInsets)insets;

@end
