#import <UIKit/UIKit.h>
#import "CTPiPPayloadModel.h"
#import "CTPiPMediaView.h"
#import "CTPiPControlsView.h"
#import "CTPiPCTAOverlayView.h"

NS_ASSUME_NONNULL_BEGIN

@protocol CTPiPContainerViewDelegate <NSObject>
- (void)pipContainerDidTapClose;
- (void)pipContainerDidTapCTA;
- (void)pipContainerDidTapMute;
- (void)pipContainerDidTapPlayPause;
- (void)pipContainerDidToggleExpand:(BOOL)isExpanded;
/// Called when media is ready to display. PiP should animate in now.
- (void)pipContainerIsReadyToShow;
/// Called when all media (video + fallback) fails to load. PiP should not be shown.
- (void)pipContainerDidFailToLoad;
@end

/// Draggable PiP floating container. Manages layout, border/radius, drag + 9-point snap,
/// media rendering, control buttons, and CTA overlay.
@interface CTPiPContainerView : UIView

- (instancetype)init NS_UNAVAILABLE;

/// Designated initialiser.
/// @param config     Parsed PiP configuration.
/// @param showClose  Whether the close button should be visible.
/// @param mediaView  The pre-constructed media view.
- (instancetype)initWithConfig:(CTPiPConfigModel *)config
                     showClose:(BOOL)showClose
                     mediaView:(CTPiPMediaView *)mediaView;

@property (nonatomic, weak, nullable) id<CTPiPContainerViewDelegate> delegate;

/// Lay out the container at its initial position within the given bounds (safe area aware).
- (void)placeInitialPositionInBounds:(CGRect)bounds safeAreaInsets:(UIEdgeInsets)insets;

/// Update stored bounds and safe area insets (e.g. on rotation) without repositioning.
- (void)updateBounds:(CGRect)bounds safeAreaInsets:(UIEdgeInsets)insets;

/// Returns the mediaView owned by this container.
@property (nonatomic, strong, readonly) CTPiPMediaView *mediaView;
/// Returns the controls overlay view.
@property (nonatomic, strong, readonly) CTPiPControlsView *controlsView;

/// Applies the launch-time control visibility for the configured `onTap` mode:
/// `controls` hides the auxiliary controls (tap reveals them); `redirect` / `expand`
/// show them persistently. The close button is always visible either way.
/// Call this once the container has been built, before the PiP animates in.
- (void)applyInitialControlVisibility;

/// Rotate and reposition the container to match the given device orientation.
/// Call this when UIDeviceOrientationDidChangeNotification fires.
/// @param orientation  The new device orientation.
/// @param windowBounds The portrait window bounds (always portrait since window doesn't auto-rotate).
/// @param insets       Safe area insets from the view (in portrait window space).
- (void)applyDeviceOrientation:(UIDeviceOrientation)orientation
                  windowBounds:(CGRect)windowBounds
               safeAreaInsets:(UIEdgeInsets)insets;

@end

NS_ASSUME_NONNULL_END
