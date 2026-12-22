#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "CTInAppUtils.h"
#import "CTNotificationButton.h"
#if !CLEVERTAP_NO_INAPP_SUPPORT
#import "CTCustomTemplateInAppData.h"
#endif

@interface CTInAppNotification : NSObject

@property (nonatomic, readonly) NSString *Id;
@property (nonatomic, readonly) NSString *campaignId;
@property (nonatomic, readonly) CTInAppType inAppType;

@property (nonatomic, copy, readonly) NSString *html;
@property (nonatomic, copy, readonly) NSString *url;
@property (nonatomic, readonly) BOOL excludeFromCaps;
@property (nonatomic, readonly) BOOL showClose;
@property (nonatomic, readonly) BOOL darkenScreen;
@property (nonatomic, readonly) BOOL tapOutsideDismiss;
@property (nonatomic, readonly) BOOL swipeToDismiss;
/*!
 @abstract Whether the creative lays itself out across the safe areas.

 @discussion Sent at the root of the payload as `includeSafeAreas`. NO, the
 default when the key is absent, means the creative's elements must be kept
 clear of the system UI: a creative that fills the screen has its content layer
 moved below the top inset when something would otherwise sit under the status
 bar. YES means the creative is already drawn for the whole screen, system UI
 included, and is rendered exactly as it is.

 Only a creative that fills the screen and carries an advanced-builder content
 layer acts on this. A header, a footer and a card are sized and placed by the
 SDK, never reach into the system UI, and ignore the key.
 */
@property (nonatomic, readonly) BOOL includeSafeAreas;
@property (nonatomic, readonly) int maxPerSession;
@property (nonatomic, readonly) int totalLifetimeCount;
@property (nonatomic, readonly) int totalDailyCount;
@property (nonatomic, readonly) NSTimeInterval timeToLive;
@property (nonatomic, assign, readonly) char position;
@property (nonatomic, assign, readonly) float height;
@property (nonatomic, assign, readonly) float heightPercent;
@property (nonatomic, assign, readonly) float width;
@property (nonatomic, assign, readonly) float widthPercent;
@property (nonatomic, assign, readonly) float aspectRatio;

@property (nonatomic, copy, readonly) NSString *landscapeContentType;
@property (nonatomic, readonly) UIImage *inAppImage;
@property (nonatomic, readonly) UIImage *inAppImageLandscape;
@property (nonatomic, readonly) NSData *imageData;
@property (nonatomic, strong, readonly) NSURL *imageURL;
@property (nonatomic, readonly) NSData *imageLandscapeData;
@property (nonatomic, strong, readonly) NSURL *imageUrlLandscape;
@property (nonatomic, copy, readonly) NSString *contentType;
@property (nonatomic, copy, readonly) NSString *mediaUrl;
@property (nonatomic, copy, readonly) NSString *mediaUrlLandscape;
@property (nonatomic, readonly, assign) BOOL mediaIsVideo;
@property (nonatomic, readonly, assign) BOOL mediaIsAudio;
@property (nonatomic, readonly, assign) BOOL mediaIsImage;
@property (nonatomic, readonly, assign) BOOL mediaIsGif;

@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, readonly) NSString *titleColor;
@property (nonatomic, copy, readonly) NSString *message;
@property (nonatomic, copy, readonly) NSString *messageColor;
@property (nonatomic, copy, readonly) NSString *backgroundColor;

@property (nonatomic, readonly, assign) BOOL showCloseButton;
@property (nonatomic, readonly, assign) BOOL tablet;
@property (nonatomic, readonly, assign) BOOL hasLandscape;
@property (nonatomic, readonly, assign) BOOL hasPortrait;

@property (nonatomic, readonly) NSArray<CTNotificationButton *> *buttons;

@property (nonatomic, copy, readonly) NSDictionary *jsonDescription;
@property (nonatomic) NSString *error;
@property (nonatomic) NSString *errorLandscape;

@property (nonatomic, copy, readonly) NSDictionary *customExtras;
@property (nonatomic, copy, readwrite) NSDictionary *actionExtras;

@property (nonatomic, readonly) BOOL isRequestForPushPermission;
@property (nonatomic, readonly) BOOL isLocalInApp;
@property (nonatomic, readonly) BOOL isPushSettingsSoftAlert;
@property (nonatomic, readonly) BOOL fallBackToNotificationSettings;

@property (nonatomic, readonly) CTCustomTemplateInAppData *customTemplateInAppData;

@property (nonatomic, copy, readonly) NSString *contentDescription;
@property (nonatomic, copy, readonly) NSString *landscapeContentDescription;

- (instancetype)init __unavailable;
#if !CLEVERTAP_NO_INAPP_SUPPORT
- (instancetype)initWithJSON:(NSDictionary*)json;
#endif

+ (NSString * _Nullable)inAppId:(NSDictionary * _Nullable)inApp;

- (void)setPreparedInAppImage:(UIImage * _Nullable)inAppImage
               inAppImageData:(NSData * _Nullable)inAppImageData error:(NSString * _Nullable)error;

- (void)setPreparedInAppImageLandscape:(UIImage * _Nullable)inAppImageLandscape
               inAppImageLandscapeData:(NSData * _Nullable)inAppImageLandscapeData error:(NSString * _Nullable)error;

@end
