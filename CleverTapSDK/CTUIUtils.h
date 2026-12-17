
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface CTUIUtils : NSObject

+ (NSBundle *)bundle;
+ (NSBundle *)bundle:(Class)bundleClass;
+ (UIApplication * _Nullable)getSharedApplication;
+ (UIWindow * _Nullable)getKeyWindow;
#if !(TARGET_OS_TV)
+ (BOOL)isDeviceOrientationLandscape;
#endif
+ (BOOL)isUserInterfaceIdiomPad;
+ (CGFloat)getLeftMargin;

+ (UIImage *)getImageForName:(NSString *)name;

+ (UIColor *)ct_colorWithHexString:(NSString *)string;
+ (UIColor *)ct_colorWithHexString:(NSString *)string withAlpha:(CGFloat)alpha;

/// Scales `font` with the system text size, using the metrics of `textStyle`, and stops
/// at CLTAP_MAX_TEXT_SCALE times its size. Pass the font at its default (unscaled) size.
+ (UIFont *)ct_scaledFont:(UIFont *)font forTextStyle:(UIFontTextStyle)textStyle;
+ (UIFont *)ct_scaledFont:(UIFont *)font forTextStyle:(UIFontTextStyle)textStyle compatibleWithTraitCollection:(UITraitCollection * _Nullable)traitCollection;

/// Gives `label` a capped scaled font that also follows later text size changes.
/// `label.font` must still be at its default size, so call this once per label.
+ (void)ct_applyScaledFontToLabel:(UILabel * _Nullable)label forTextStyle:(UIFontTextStyle)textStyle;

/// How much the system text size scales body text: 1.0 at the default size, never more than
/// CLTAP_MAX_TEXT_SCALE. Pass nil for the app's current text size.
+ (CGFloat)ct_textScaleCompatibleWithTraitCollection:(UITraitCollection * _Nullable)traitCollection;

+ (BOOL)runningInsideAppExtension;
+ (void)openURL:(NSURL *)ctaURL forModule:(NSString *)ctModule;

@end

NS_ASSUME_NONNULL_END
