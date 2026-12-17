#import <Foundation/Foundation.h>

@interface CleverTapJSInterface () {}
- (instancetype)initWithConfigForInApps:(CleverTapInstanceConfig *)config fromController:(CTInAppDisplayViewController *)controller;

// SET ONLY WHEN THE USER INITIALISES A WEBVIEW WITH CT JS INTERFACE
@property (nonatomic, assign) BOOL wv_init;

- (WKUserScript *)versionScript;

// Sets window.cleverTapTextScale before the page's own scripts run, from the app's
// current text size.
- (WKUserScript *)textScaleScript;

// JavaScript that sets window.cleverTapTextScale: how much the system text size scales
// text, 1 at the default size and at most 2. HTML in-apps opt in by reading it.
+ (NSString *)textScaleJS:(CGFloat)scale;

@end
