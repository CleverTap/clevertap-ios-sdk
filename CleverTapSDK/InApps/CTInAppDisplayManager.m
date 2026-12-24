//
//  CTInAppDisplayManager.m
//  CleverTapSDK
//
//  Created by Nikola Zagorchev on 3.10.23.
//  Copyright © 2023 CleverTap. All rights reserved.
//
#import "CleverTapInternal.h"
#import "CTImpressionManager.h"
#import "CTInAppDisplayManager.h"
#import "CTPreferences.h"
#import "CTConstants.h"
#import "CTInAppNotification.h"
#import "CTInAppDisplayViewController.h"
#import "CTInAppDisplayViewControllerPrivate.h"
#import "CleverTapJSInterface.h"
#import "CTInAppFCManager.h"
#import "CTDeviceInfo.h"
#import "CTEventBuilder.h"
#import "CTValidationResult.h"
#import "CTUtils.h"
#import "CTUIUtils.h"
#import "CleverTapURLDelegate.h"

#if !CLEVERTAP_NO_INAPP_SUPPORT
#import "CleverTapJSInterface.h"
#import "CTInAppHTMLViewController.h"
#import "CTInterstitialViewController.h"
#import "CTHalfInterstitialViewController.h"
#import "CTCoverViewController.h"
#import "CTHeaderViewController.h"
#import "CTFooterViewController.h"
#import "CTAlertViewController.h"
#import "CTCoverImageViewController.h"
#import "CTInterstitialImageViewController.h"
#import "CTHalfInterstitialImageViewController.h"
#import "CleverTap+InAppNotifications.h"
#import "CTLocalInApp.h"
#import "CleverTap+PushPermission.h"
#import "CleverTapJSInterfacePrivate.h"

#import "CTCustomTemplatesManager-Internal.h"
#import "CTCustomTemplateInAppData-Internal.h"
#import "CTPiPWindowController.h"
#endif

#if !(TARGET_OS_TV)
#import <SDWebImage/UIImageView+WebCache.h>
#import <SDWebImage/SDAnimatedImageView.h>
#endif
#if __has_include(<CleverTapSDK/CleverTapSDK-Swift.h>)
#import <CleverTapSDK/CleverTapSDK-Swift.h>
#else
#import "CleverTapSDK-Swift.h"
#endif

static const void *const kNotificationQueueKey = &kNotificationQueueKey;
static const NSString *kInAppNotificationKey = @"inAppNotification";

// static here as we may have multiple instances handling inapps
static CTInAppDisplayViewController *currentDisplayController;
static CTInAppNotification *currentlyDisplayingNotification;
static NSMutableArray<NSArray *> *pendingNotifications;

// private class
@interface ImageLoadingResult : NSObject

@property (nonatomic, strong) UIImage *image;
@property (nonatomic, strong) NSData *imageData;
@property (nonatomic, copy) NSString *error;

@end

@implementation ImageLoadingResult

@end

@interface CTInAppDisplayManager() <CTInAppNotificationDisplayDelegate> {
}

@property (nonatomic, strong) CleverTapInstanceConfig *config;
@property (nonatomic, assign) CleverTapInAppRenderingStatus inAppRenderingStatus;

@property (nonatomic, strong) CTDispatchQueueManager *dispatchQueueManager;

@property (nonatomic, strong) CTInAppFCManager *inAppFCManager;
@property (nonatomic, strong) CTInAppStore *inAppStore;

@property (nonatomic, weak) CleverTap* instance;

@property (nonatomic, strong) CTFileDownloader *fileDownloader;

@property (nonatomic, strong) CTCustomTemplatesManager *templatesManager;

@property (nonatomic, strong, readonly) NSString *imageInterstitialHtml;
@property (nonatomic, strong) CTInAppScheduler *inAppDelayManager;
@property (nonatomic, strong) CTInAppScheduler *inAppInActionManager;

@end

@implementation CTInAppDisplayManager

@synthesize imageInterstitialHtml = _imageInterstitialHtml;

+ (void)initialize {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        pendingNotifications = [NSMutableArray new];
    });
}

- (instancetype _Nonnull)initWithCleverTap:(CleverTap * _Nonnull)instance
                      dispatchQueueManager:(CTDispatchQueueManager * _Nonnull)dispatchQueueManager
                            inAppFCManager:(CTInAppFCManager *)inAppFCManager
                         impressionManager:(CTImpressionManager *)impressionManager
                                inAppStore:(CTInAppStore *)inAppStore
                          templatesManager:(CTCustomTemplatesManager *)templatesManager
                            fileDownloader:(CTFileDownloader *)fileDownloader {
    if ((self = [super init])) {
        self.dispatchQueueManager = dispatchQueueManager;
        self.instance = instance;
        self.config = instance.config;
        self.inAppFCManager = inAppFCManager;
        self.inAppStore = inAppStore;
        self.templatesManager = templatesManager;
        self.fileDownloader = fileDownloader;
        [self createDelayedInAppScheduler];
        [self createInActionInAppScheduler];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onDisplayPendingNotification:)
                                                     name:[self.class pendingNotificationKey:self.config.accountId]
                                                   object:nil];
    }
    return self;
}

- (void)createDelayedInAppScheduler {
    InAppTimerManager *timerManager = [[InAppTimerManager alloc]initWithTagSuffix:@"Delayed"];
    DelayedInAppStorageStrategy *strategy = [[DelayedInAppStorageStrategy alloc] initWithDelayedLegacyInAppStore: self.inAppStore];
    DelayedInAppDataExtractor *extractor = [[DelayedInAppDataExtractor alloc] init];
    self.inAppDelayManager = [[CTInAppScheduler alloc] initWithTimerManager:timerManager storageStrategy:strategy dataExtractor:extractor];
}

- (void)createInActionInAppScheduler {
    InAppTimerManager *timerManager = [[InAppTimerManager alloc]initWithTagSuffix:@"InAction"];
    InActionDataExtractor *extractor = [[InActionDataExtractor alloc] init];
    InactionInAppStorageStrategy *strategy = [[InactionInAppStorageStrategy alloc]init];
    self.inAppInActionManager = [[CTInAppScheduler alloc] initWithTimerManager:timerManager storageStrategy:strategy dataExtractor:extractor];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:[self.class pendingNotificationKey:self.config.accountId]
                                                  object:nil];
}

#pragma mark CTSwitchUserDelegate

- (void)deviceIdWillChange {
    // We're switching users. Cancel any pending delayed or inaction in-app
    // timers so an in-app meant for the previous user can't fire for the next
    // one, and clear their stored data.
    [self.inAppDelayManager cancelAllSchedulingWithCompletion:nil];
    [self.inAppInActionManager cancelAllSchedulingWithCompletion:nil];
}

- (void)setPushPrimerManager:(CTPushPrimerManager *)pushPrimerManagerObj {
    pushPrimerManager = pushPrimerManagerObj;
}

#pragma mark - CleverTapInAppNotificationDelegate
@synthesize inAppNotificationDelegate = _inAppNotificationDelegate;

- (void)setInAppNotificationDelegate:(id <CleverTapInAppNotificationDelegate>)delegate {
    if ([CTUIUtils runningInsideAppExtension]){
        CleverTapLogDebug(self.config.logLevel, @"%@: setInAppNotificationDelegate is a no-op in an app extension.", self);
        return;
    }
    if (delegate && [delegate conformsToProtocol:@protocol(CleverTapInAppNotificationDelegate)]) {
        _inAppNotificationDelegate = delegate;
    } else {
        CleverTapLogDebug(self.config.logLevel, @"%@: CleverTap InAppNotification Delegate does not conform to the CleverTapInAppNotificationDelegate protocol", self);
    }
}

- (id<CleverTapInAppNotificationDelegate>)inAppNotificationDelegate {
    return _inAppNotificationDelegate;
}

#pragma mark - InApp Notifications Queue

- (void)_addInAppNotificationsToQueue:(NSArray *)inappNotifs {
    @try {
        NSArray *filteredInAppNotifs = [self filterNonRegisteredTemplates:inappNotifs];
        if (pushPrimerManager.pushPermissionStatus == CTPushEnabled) {
            filteredInAppNotifs = [self filterRFPInApps:filteredInAppNotifs];
        }
        //Partition immediate delayed inApps here
        [self.inAppStore enqueueInApps:filteredInAppNotifs];
        
        [CTUtils runSyncMainQueue:^{
            if (!self.isAppActiveForeground) {
                CleverTapLogInternal(self.config.logLevel, @"%@: Application is not in the foreground, won't try to show in-app if available.", self);
                return;
            }
            
            // Fire the first notification, if any
            [self.dispatchQueueManager runOnNotificationQueue:^{
                [self _showNotificationIfAvailable];
            }];
        }];
    } @catch (NSException *e) {
        CleverTapLogInternal(self.config.logLevel, @"%@: InApp notification handling error: %@", self, e.debugDescription);
    }
}

- (void)scheduleDelayedInAppsForAllModes:(NSArray<NSDictionary *> *)inappNotifs {
    if (inappNotifs.count <= 0) return;
    __weak typeof(self) weakSelf = self;
    CleverTapLogDebug(self.config.logLevel, @"Scheduling %lu delayed inApps", (unsigned long)inappNotifs.count);
    [_inAppDelayManager scheduleInApps:inappNotifs onComplete:^(CTDelayedInAppResult *result) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        switch (result.type) {
            case CTDelayedInAppResultTypeSuccess: {
                NSMutableDictionary *mutableData = [result.data mutableCopy];
                [strongSelf.inAppStore updateTTL:mutableData];
                [strongSelf _addInAppNotificationsToQueue:@[mutableData]];
                break;
            }
            case CTDelayedInAppResultTypeError: break;
            case CTDelayedInAppResultTypeDiscarded: break;
        }
    }];
}

- (void)scheduleInActionInApps:(NSArray *)inappNotifs {
    if (inappNotifs.count <= 0) return;
    __weak typeof(self) weakSelf = self;
    CleverTapLogDebug(self.config.logLevel, @"Scheduling %lu inaction inApps", (unsigned long)inappNotifs.count);
    [_inAppInActionManager scheduleInApps:inappNotifs onComplete:^(CTInActionResult *result) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        
        switch (result.type) {
            case CTInActionResultTypeReadyToFetch:
                [self.instance fetchInactionInApps:result.inActionId];
                break;
            case CTInActionResultTypeError:
                CleverTapLogDebug(self.config.logLevel, @"Error scheduling in-action in-app: %@ for inAppID: %@", result.message, result.inActionId);
                break;
            case CTInActionResultTypeDiscarded:
                CleverTapLogDebug(self.config.logLevel, @"In-action: in-app discarded : %@ for inAppID: %@", result.message, result.inActionId);
                break;
            case CTInActionResultTypeCancelled:
                CleverTapLogDebug(self.config.logLevel, @"Cancelled timer with id: %@", result.inActionId);
                break;
        }
    }];
}

- (void)_addInAppNotificationInFrontOfQueue:(CTInAppNotification *)inappNotif {
    @try {
        NSString *templateName = inappNotif.customTemplateInAppData.templateName;
        if ([self.templatesManager isRegisteredTemplateWithName:templateName]) {
            [self.inAppStore insertInFrontInApp:inappNotif.jsonDescription];
            
            if (!self.isAppActiveForeground) {
                CleverTapLogInternal(self.config.logLevel, @"%@: Application is not in the foreground, won't try to show in-app if available.", self);
                return;
            }
            // Fire the first notification, if any
            [self.dispatchQueueManager runOnNotificationQueue:^{
                [self _showNotificationIfAvailable];
            }];
        }
    } @catch (NSException *e) {
        CleverTapLogInternal(self.config.logLevel, @"%@: InApp notification handling error: %@", self, e.debugDescription);
    }
}

- (NSArray *)filterNonRegisteredTemplates:(NSArray *)inappNotifs {
    NSMutableArray *filteredInAppNotifs = [NSMutableArray new];
    for (NSDictionary *inAppJSON in inappNotifs) {
        if ([self isTemplateRegistered:inAppJSON]) {
            [filteredInAppNotifs addObject:inAppJSON];
        }
    }
    return filteredInAppNotifs;
}

- (BOOL)isTemplateRegistered:(NSDictionary *)inAppJSON {
    CTCustomTemplateInAppData *customTemplateData = [CTCustomTemplateInAppData createWithJSON:inAppJSON];
    
    if (customTemplateData) {
        if ([self.templatesManager isRegisteredTemplateWithName:customTemplateData.templateName]) {
            return YES;
        } else {
            CleverTapLogDebug(self.config.logLevel, @"%@: Template with name: \"%@\" is not registered and cannot be presented.", self, customTemplateData.templateName);
            return NO;
        }
    } else {
        return YES;
    }
}

- (void)_showInAppNotificationIfAny {
    if ([CTUIUtils runningInsideAppExtension]){
        CleverTapLogDebug(self.config.logLevel, @"%@: showInAppNotificationIfAny is a no-op in an app extension.", self);
        return;
    }
    if (!self.config.analyticsOnly) {
        if (!self.isAppActiveForeground) {
            CleverTapLogInternal(self.config.logLevel, @"%@: Application is not in the foreground, won't try to show in-app if any.", self);
            return;
        }
        
        [self.dispatchQueueManager runOnNotificationQueue:^{
            [self _showNotificationIfAvailable];
        }];
    }
}

- (void)_suspendInAppNotifications {
    if ([CTUIUtils runningInsideAppExtension]) {
        CleverTapLogDebug(self.config.logLevel, @"%@: suspendInAppNotifications is a no-op in an app extension.", self);
        return;
    }
    if (!self.config.analyticsOnly) {
        self.inAppRenderingStatus = CleverTapInAppSuspend;
        CleverTapLogDebug(self.config.logLevel, @"%@: InApp Notifications will be suspended till resumeInAppNotifications() is not called again", self);
    }
}

- (void)_discardInAppNotifications:(BOOL)dismissInAppIfVisible {
    if ([CTUIUtils runningInsideAppExtension]) {
        CleverTapLogDebug(self.config.logLevel, @"%@: discardInAppNotifications is a no-op in an app extension.", self);
        return;
    }
    if (!self.config.analyticsOnly) {
        self.inAppRenderingStatus = CleverTapInAppDiscard;
        CleverTapLogDebug(self.config.logLevel, @"%@: InApp Notifications will be discarded till resumeInAppNotifications() is not called again", self);
        
        if (dismissInAppIfVisible) {
            CleverTapLogDebug(self.config.logLevel, @"%@: Hiding InApp if visible.", self);
            [[self class] hideCurrentInAppDisplayController];
        }
    }
}

- (void)_dismissPipInApp {
    if ([CTUIUtils runningInsideAppExtension]) {
        CleverTapLogDebug(self.config.logLevel, @"%@: dismissPipInApp is a no-op in an app extension.", self);
        return;
    }

    [CTUtils runSyncMainQueue:^{
        if (currentlyDisplayingNotification == nil || currentDisplayController == nil) {
            CleverTapLogDebug(self.config.logLevel, @"%@: No PiP InApp is currently displayed, nothing to dismiss.", self);
            return;
        }

        if (currentlyDisplayingNotification.inAppType != CTInAppTypePiP) {
            CleverTapLogDebug(self.config.logLevel, @"%@: Currently displaying InApp %@ is not a PiP InApp, nothing to dismiss.", self, currentlyDisplayingNotification.campaignId);
            return;
        }

        if (currentDisplayController.delegate != self) {
            CleverTapLogDebug(self.config.logLevel, @"%@: Currently displaying PiP InApp %@ belongs to another CleverTap instance, not dismissing.", self, currentlyDisplayingNotification.campaignId);
            return;
        }

        CleverTapLogDebug(self.config.logLevel, @"%@: Dismissing currently displaying PiP InApp: %@", self, currentlyDisplayingNotification.campaignId);
        CTInAppDisplayViewController *controller = currentDisplayController;
        [controller triggerCloseActionWithCallToAction:CLTAP_CTA_DISMISS_PIP_API
                                             elementId:CLTAP_INAPP_ELEMENT_DISMISS_API];
        [controller hide:YES];
    }];
}

- (void)_resumeInAppNotifications {
    if ([CTUIUtils runningInsideAppExtension]) {
        CleverTapLogDebug(self.config.logLevel, @"%@: resumeInAppNotifications is a no-op in an app extension.", self);
        return;
    }
    if (!self.config.analyticsOnly) {
        self.inAppRenderingStatus = CleverTapInAppResume;
        CleverTapLogDebug(self.config.logLevel, @"%@: Resuming inApp Notifications", self);
    }
}

- (void)_showNotificationIfAvailable {
    if ([CTUIUtils runningInsideAppExtension]) return;
    if (self.inAppRenderingStatus == CleverTapInAppSuspend) {
        CleverTapLogDebug(self.config.logLevel, @"%@: InApp Notifications are set to be suspended, not showing the InApp Notification", self);
        return;
    }

    @try {
        //Immediate inapps
        NSDictionary *inApp = [self.inAppStore peekInApp];
        if (inApp) {
            // Prepare the in-app for display
            [self prepareNotificationForDisplay:inApp];
            // Remove in-app after prepare
            [self.inAppStore dequeueInApp];
        }
    } @catch (NSException *e) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Problem showing InApp: %@", self, e.debugDescription);
    }
}

- (void)prepareNotificationForDisplay:(NSDictionary*)jsonObj {
    if (self.inAppRenderingStatus == CleverTapInAppDiscard) {
        CleverTapLogDebug(self.config.logLevel, @"%@: InApp Notifications are set to be discarded, not saving and showing the InApp Notification", self);
        return;
    }
    
    [self.dispatchQueueManager runOnNotificationQueue:^{
        CleverTapLogInternal(self.config.logLevel, @"%@: processing inapp notification: %@", self, jsonObj);
        __block CTInAppNotification *notification = [[CTInAppNotification alloc] initWithJSON:jsonObj];
        if (notification.error || notification.errorLandscape) {
            CleverTapLogInternal(self.config.logLevel, @"%@: unable to parse inapp notification: %@ error: %@", self, jsonObj, notification.error ?: notification.errorLandscape);
            return;
        }

        NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
        if (now > notification.timeToLive) {
            CleverTapLogInternal(self.config.logLevel, @"%@: InApp has elapsed its time to live, not showing the InApp: %@ wzrk_ttl: %lu", self, jsonObj, (unsigned long)notification.timeToLive);
            return;
        }
        
        [self prepareNotification:notification withCompletion:^{
            [CTUtils runSyncMainQueue:^{
                [self checkOrientationSupport:notification];
                if (notification.error || notification.errorLandscape) {
                    CleverTapLogInternal(self.config.logLevel, @"%@: Device orientation not supported for inapp notification: %@, error: %@ ", self, notification.jsonDescription, notification.error);
                    return;
                }
                
                [self notificationReady:notification];
            }];
        }];
    }];
}

- (void)checkOrientationSupport:(CTInAppNotification *)notification {
    if (notification.inAppType == CTInAppTypeCustom || notification.inAppType == CTInAppTypePiP) {
        // Orientation support is handled internally by the custom/PiP presenter.
        return;
    }
    
    if (notification.hasPortrait && !notification.hasLandscape && [self deviceOrientationIsLandscape]) {
        notification.error = [NSString stringWithFormat:@"The InApp Notification supports %@ only, the app orientation is %@ dismissing the in-app.", @"portrait", @"landscape"];
        return;
    }
    
    if (notification.hasLandscape && !notification.hasPortrait && ![self deviceOrientationIsLandscape]) {
        notification.error = [NSString stringWithFormat:@"The InApp Notification supports %@ only, the app orientation is %@ dismissing the in-app.", @"landscape", @"portrait"];
        return;
    }
}


- (BOOL)deviceOrientationIsLandscape {
#if (TARGET_OS_TV)
    return nil;
#else
    return [CTUIUtils isDeviceOrientationLandscape];
#endif
}

- (void)prepareNotification:(CTInAppNotification *)notification withCompletion:(void (^)(void))completionHandler {
#if !(TARGET_OS_TV)
    if ([NSThread isMainThread]) {
        notification.error = [NSString stringWithFormat:@"[%@ prepareWithCompletionHandler] should not be called on the main thread", [self class]];
        completionHandler();
        return;
    }
    
    if (notification.imageURL) {
        ImageLoadingResult *result = [self loadImageWithURL:notification.imageURL contentType:notification.contentType];
        [notification setPreparedInAppImage:result.image inAppImageData:result.imageData error:result.error];
    }
    if (notification.imageUrlLandscape && notification.hasLandscape) {
        ImageLoadingResult *result = [self loadImageWithURL:notification.imageUrlLandscape contentType:notification.landscapeContentType];
        [notification setPreparedInAppImageLandscape:result.image inAppImageLandscapeData:result.imageData error:result.error];
    }
    
    NSArray *urls = [[self.templatesManager fileArgsURLsForInAppData:notification.customTemplateInAppData] allObjects];
    if (urls.count > 0) {
        [self.fileDownloader downloadFiles:urls withCompletionBlock:^(NSDictionary<NSString *,NSNumber *> * _Nonnull status) {
            for (NSString *url in status) {
                if (![status[url] boolValue]) {
                    notification.error = @"Failed to download custom template files.";
                    break;
                }
            }
            completionHandler();
        }];
        return;
    }
    
#endif
    
    completionHandler();
}

- (ImageLoadingResult *)loadImageWithURL:(NSURL *)url contentType:(NSString *)contentType {
    ImageLoadingResult *result = [[ImageLoadingResult alloc] init];
    
    UIImage *loadedImage = [self loadImageIfPresentInDiskCache:url];
    if (loadedImage) {
        result.image = loadedImage;
    } else {
        NSError *loadError = nil;
        NSData *imageData = [NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:&loadError];
        UIImage *resultImage = [UIImage imageWithData:imageData];
        if (loadError || !resultImage) {
            result.error = [NSString stringWithFormat:@"unable to load image from URL: %@", url];
        } else {
            if ([contentType isEqualToString:@"image/gif"]) {
                SDAnimatedImage *gif = [SDAnimatedImage imageWithData:imageData];
                if (gif == nil) {
                    result.error = [NSString stringWithFormat:@"unable to decode gif for URL: %@", url];
                }
            }
            result.imageData = imageData;
        }
    }
    
    return result;
}

- (UIImage *)loadImageIfPresentInDiskCache:(NSURL *)imageURL {
    NSString *imageURLString = [imageURL absoluteString];
    UIImage *image = [self.fileDownloader loadImageFromDisk:imageURLString];
    if (image) return image;
    return nil;
}

- (void)notificationReady:(CTInAppNotification*)notification {
    if (![NSThread isMainThread]) {
        [CTUtils runSyncMainQueue:^{
            [self notificationReady: notification];
        }];
        return;
    }
    if (notification.error || notification.errorLandscape) {
        CleverTapLogInternal(self.config.logLevel, @"%@: unable to process inapp notification: %@, error: %@ ", self, notification.jsonDescription, notification.error ?: notification.errorLandscape);
        return;
    }

    CleverTapLogInternal(self.config.logLevel, @"%@: InApp prepared for display: %@", self, notification.campaignId);
    [self displayNotification:notification];
}

- (void)displayNotification:(CTInAppNotification*)notification {
#if !CLEVERTAP_NO_INAPP_SUPPORT
    if (![NSThread isMainThread]) {
        [CTUtils runSyncMainQueue:^{
            [self displayNotification:notification];
        }];
        return;
    }

    if (!self.isAppActiveForeground) {
        CleverTapLogInternal(self.config.logLevel, @"%@: Application is not in the foreground, not displaying in-app: %@", self, notification.jsonDescription);
        return;
    }

    if (![self.inAppFCManager canShow:notification]) {
        CleverTapLogInternal(self.config.logLevel, @"%@: InApp %@ has been rejected by FC, not showing", self, notification.campaignId);
        [self _showInAppNotificationIfAny];  // auto try the next one
        return;
    }
    
    if (notification.isRequestForPushPermission) {
        // If push permission is already enabled, do not show inapp.
        if (pushPrimerManager.pushPermissionStatus == CTPushEnabled) {
            CleverTapLogDebug(self.config.logLevel, @"%@: Not showing push permission request, permission is already granted.", self);
            return;
        }

        // If push permission status is not known yet, check for status and on callback show the inapp is push is not enabled.
        if (pushPrimerManager.pushPermissionStatus == CTPushNotKnown) {
            [pushPrimerManager checkAndUpdatePushPermissionStatusWithCompletion:^(CTPushPermissionStatus status) {
                self->pushPrimerManager.pushPermissionStatus = status;
                if (status == CTPushNotEnabled) {
                    [self displayNotification:notification];
                } else {
                    CleverTapLogDebug(self.config.logLevel, @"%@: Not showing push permission request, status: %ld", self, (long)status);
                }
            }];
            return;
        }
    }
    
    // if we are currently displaying a notification, cache this notification for later display
    if (currentlyDisplayingNotification) {
        if (self.config.accountId && notification) {
            [pendingNotifications addObject:@[self.config.accountId, notification]];
            CleverTapLogDebug(self.config.logLevel, @"%@: InApp already displaying, queueing to pending InApps", self);
        }
        return;
    }
    
    BOOL isHTMLType = (notification.inAppType == CTInAppTypeHTML);
    BOOL isInternetAvailable = self.instance.deviceInfo.isOnline;
    if (isHTMLType && !isInternetAvailable) {
        CleverTapLogInternal(self.config.logLevel, @"%@: Not showing HTML InApp %@ due to no internet. An active internet connection is required to display the HTML InApp", self, notification.campaignId);
        [self _showInAppNotificationIfAny];  // auto try the next one
        return;
    }

    BOOL goFromDelegate = YES;
    if (self.inAppNotificationDelegate && [self.inAppNotificationDelegate respondsToSelector:@selector(shouldShowInAppNotificationWithExtras:)]) {
        goFromDelegate = [self.inAppNotificationDelegate shouldShowInAppNotificationWithExtras:notification.customExtras];
    }

    if (!goFromDelegate) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Application has decided to not show this InApp: %@", self, notification.campaignId ? notification.campaignId : @"<unknown ID>");
        [self _showInAppNotificationIfAny];  // auto try the next one
        return;
    }
    
    if (self.inAppRenderingStatus == CleverTapInAppDiscard) {
        CleverTapLogDebug(self.config.logLevel, @"%@: InApp Notifications are set to be discarded, not saving and showing the InApp Notification", self);
        return;
    }
    
    if (self.inAppRenderingStatus == CleverTapInAppSuspend) {
        if (self.config.accountId && notification) {
            CleverTapLogDebug(self.config.logLevel, @"%@: InApp Notifications are set to be suspended, queueing to pending InApps", self);
            [pendingNotifications addObject:@[self.config.accountId, notification]];
        }
        return;
    }

    CTInAppDisplayViewController *controller;
    NSString *errorString = nil;
    switch (notification.inAppType) {
        case CTInAppTypeHTML:
            controller = [[CTInAppHTMLViewController alloc] initWithNotification:notification config:self.config];
            break;
        case CTInAppTypeInterstitial:
            controller = [[CTInterstitialViewController alloc] initWithNotification:notification];
            break;
        case CTInAppTypeHalfInterstitial:
            controller = [[CTHalfInterstitialViewController alloc] initWithNotification:notification];
            break;
        case CTInAppTypeCover:
            controller = [[CTCoverViewController alloc] initWithNotification:notification];
            break;
        case CTInAppTypeHeader:
            controller = [[CTHeaderViewController alloc] initWithNotification:notification];
            break;
        case CTInAppTypeFooter:
            controller = [[CTFooterViewController alloc] initWithNotification:notification];
            break;
        case CTInAppTypeAlert:
            controller = [[CTAlertViewController alloc] initWithNotification:notification];
            break;
        case CTInAppTypeInterstitialImage:
            controller = [[CTInterstitialImageViewController alloc] initWithNotification:notification];
            break;
        case CTInAppTypeHalfInterstitialImage:
            controller = [[CTHalfInterstitialImageViewController alloc] initWithNotification:notification];
            break;
        case CTInAppTypeCoverImage:
            controller = [[CTCoverImageViewController alloc] initWithNotification:notification];
            break;
        case CTInAppTypePiP:
            controller = [[CTPiPWindowController alloc] initWithNotification:notification];
            break;
        case CTInAppTypeCustom:
            currentlyDisplayingNotification = notification;
            if (![self.templatesManager presentNotification:notification
                                              withDelegate:self
                                         andFileDownloader:self.fileDownloader]) {
                currentlyDisplayingNotification = nil;
                errorString = [NSString stringWithFormat:@"Cannot present custom notification with template name: %@.",
                               notification.customTemplateInAppData.templateName];
            }
            break;
        default:
            errorString = [NSString stringWithFormat:@"Unhandled notification type: %lu", (unsigned long)notification.inAppType];
            break;
    }
    if (controller) {
        currentlyDisplayingNotification = notification;
        CleverTapLogDebug(self.config.logLevel, @"%@: Will show new InApp: %@", self, notification.campaignId);
        controller.delegate = self;
        controller.textScalingEnabled = self.config.inAppFontScaleEnabled;
        if (notification.inAppType == CTInAppTypeHTML) {
            [controller loadViewIfNeeded];
        }
        [[self class] displayInAppDisplayController:controller];

        // Update local in-app count only if it is from local push primer.
        if (notification.isLocalInApp && !notification.isPushSettingsSoftAlert) {
            [self.inAppFCManager incrementLocalInAppCount];
        }
    }
    if (errorString) {
        CleverTapLogDebug(self.config.logLevel, @"%@: %@", self, errorString);
    }
#endif
}

- (void)notifyNotificationDidShow:(CTInAppNotification *)notification {
    if (self.inAppNotificationDelegate && [self.inAppNotificationDelegate respondsToSelector:@selector(inAppNotificationDidShow:)]) {
        [self.inAppNotificationDelegate inAppNotificationDidShow:notification.jsonDescription];
    }
}

- (void)notifyNotificationDismissed:(CTInAppNotification *)notification {
    if (self.inAppNotificationDelegate && [self.inAppNotificationDelegate respondsToSelector:@selector(inAppNotificationDismissedWithExtras:andActionExtras:)]) {
        NSDictionary *extras;
        if (notification.actionExtras && [notification.actionExtras isKindOfClass:[NSDictionary class]]) {
            extras = [NSDictionary dictionaryWithDictionary:notification.actionExtras];
        } else {
            extras = [NSDictionary new];
        }
        [self.inAppNotificationDelegate inAppNotificationDismissedWithExtras:notification.customExtras andActionExtras:extras];
    }
}

- (BOOL)isAppActiveForeground {
    UIApplication *app = [CTUIUtils getSharedApplication];
    if (app != nil) {
        return [app applicationState] == UIApplicationStateActive;
    }
    return NO;
}

#pragma mark - Pending Notification

- (void)onDisplayPendingNotification:(NSNotification *)notification {
    currentlyDisplayingNotification = nil;
    CleverTapLogDebug(self.config.logLevel, @"%@: Displaying pending notification.", self);
    [self displayNotification:notification.userInfo[kInAppNotificationKey]];
}

#pragma mark - InAppDisplayController static
+ (void)displayInAppDisplayController:(CTInAppDisplayViewController*)controller {
    currentDisplayController = controller;
    [controller show:YES];
}

+ (void)inAppDisplayControllerDidDismiss:(CTInAppDisplayViewController*)controller {
    if (controller) {
        if (currentDisplayController && currentDisplayController == controller) {
            currentDisplayController = nil;
            [self checkPendingNotifications];
        }
    } else {
        [self checkPendingNotifications];
    }
}

// static display handling as we may have more than one instance competing to show an inapp
+ (void)checkPendingNotifications {
    if (pendingNotifications && [pendingNotifications count] > 0) {
        NSArray *pendingNotification = [pendingNotifications objectAtIndex:0];
        [pendingNotifications removeObjectAtIndex:0];
        NSString *accountId = [pendingNotification objectAtIndex:0];
        CTInAppNotification *inAppNotification = [pendingNotification objectAtIndex:1];
        [[NSNotificationCenter defaultCenter] postNotificationName:[self pendingNotificationKey:accountId] object:nil userInfo:@{kInAppNotificationKey: inAppNotification}];
    } else {
        currentlyDisplayingNotification = nil;
    }
}

+ (NSString *)pendingNotificationKey:(NSString *)accountId {
    return [NSString stringWithFormat:@"%@:%@:onDisplayPendingNotification", [self class], accountId];
}

+ (void)hideCurrentInAppDisplayController {
    if (currentDisplayController == nil) {
        CleverTapLogStaticDebug(@"No InApp is currently displayed.");
        return;
    }
    
    CleverTapLogStaticDebug(@"Hiding current displaying inApp: %@", currentlyDisplayingNotification.campaignId);
    [CTUtils runSyncMainQueue:^{
        [currentDisplayController hide:YES];
    }];
}

#pragma mark - CTInAppNotificationDisplayDelegate

- (void)notificationDidDismiss:(CTInAppNotification*)notification fromViewController:(CTInAppDisplayViewController*)controller {
    CleverTapLogInternal(self.config.logLevel, @"%@: InApp did dismiss: %@", self, notification.campaignId);
    [self notifyNotificationDismissed:notification];
    [[self class] inAppDisplayControllerDidDismiss:controller];
    [self _showInAppNotificationIfAny];
}

- (void)notificationDidShow:(CTInAppNotification*)notification {
    CleverTapLogInternal(self.config.logLevel, @"%@: InApp did show: %@", self, notification.campaignId);
    [self.instance recordInAppNotificationStateEvent:NO forNotification:notification andQueryParameters:nil];
    [self.inAppFCManager didShow:notification];
    [self notifyNotificationDidShow:notification];
}

- (void)notifyNotificationButtonTappedWithCustomExtras:(NSDictionary *)customExtras {
    if (self.inAppNotificationDelegate && [self.inAppNotificationDelegate respondsToSelector:@selector(inAppNotificationButtonTappedWithCustomExtras:)]) {
        [self.inAppNotificationDelegate inAppNotificationButtonTappedWithCustomExtras:customExtras];
    }
}

- (void)handleNotificationAction:(CTNotificationAction *)action forNotification:(CTInAppNotification *)notification withExtras:(NSDictionary *)extras {
    // When an image/video fails to load, the SDK's HTML media template auto-dismisses
    // with wzrk_c2a = image/video-error-dismiss. That's a load failure, not a user click:
    // report a structured wzrk_error and skip the clicked event. Only HTML in-apps can
    // send these reason strings, so this never misfires on a native in-app's wzrk_c2a.
    if (notification.inAppType == CTInAppTypeHTML) {
        CTValidationResult *mediaError = [self mediaLoadErrorForReason:extras[CLTAP_PROP_WZRK_CTA]];
        if (mediaError) {
            [self.instance recordInAppNotificationMediaError:mediaError forNotification:notification];
            return;
        }
    }
    
    CleverTapLogInternal(self.config.logLevel, @"%@: handle InApp action type:%@ with cta: %@ button custom extras: %@ with options:%@", self, [CTInAppUtils inAppActionTypeString:action.type], action.actionURL.absoluteString, action.keyValues, extras);

    // record the notification clicked event
    [self.instance recordInAppNotificationStateEvent:YES forNotification:notification andQueryParameters:extras];

    // add the action extras so they can be passed to the dismissedWithExtras delegate
    if (extras) {
        notification.actionExtras = extras;
    }
    
    switch (action.type) {
        case CTInAppActionTypeUnknown:
            CleverTapLogDebug(self.config.logLevel, @"%@: Triggered in-app action with unknown type.", self);
            break;
        case CTInAppActionTypeClose:
            // SDK in-apps are dismissed in CTInAppDisplayViewController buttonTapped: or tappedDismiss
            if (notification.inAppType == CTInAppTypeCustom) {
                [self.templatesManager closeNotification:notification];
            }
            break;
        case CTInAppActionTypeOpenURL:
            [self handleCTAOpenURL:action.actionURL];
            break;
        case CTInAppActionTypeKeyValues:
            if (action.keyValues && action.keyValues.count > 0) {
                CleverTapLogDebug(self.config.logLevel, @"%@: InApp: button tapped with custom extras: %@", self, action.keyValues);
                [self notifyNotificationButtonTappedWithCustomExtras:action.keyValues];
            }
            break;
        case CTInAppActionTypeCustom:
            [self triggerCustomTemplateAction:action.customTemplateInAppData forNotification:notification];
            break;
    }
}

// Maps an advanced-builder media preload failure reason (carried in wzrk_c2a) to a
// CTValidationResult so it can be reported via wzrk_error. Returns nil for normal CTAs.
- (CTValidationResult *)mediaLoadErrorForReason:(NSString *)reason {
    if ([reason isEqualToString:CLTAP_INAPP_ERROR_IMAGE_DISMISS]) {
        return [CTValidationResult resultWithErrorCode:CLTAP_ERROR_CODE_INAPP_IMAGE_LOAD
                                            andMessage:CLTAP_ERROR_MSG_INAPP_IMAGE_LOAD];
    }
    if ([reason isEqualToString:CLTAP_INAPP_ERROR_VIDEO_DISMISS]) {
        return [CTValidationResult resultWithErrorCode:CLTAP_ERROR_CODE_INAPP_VIDEO_LOAD
                                            andMessage:CLTAP_ERROR_MSG_INAPP_VIDEO_LOAD];
    }
    return nil;
}

- (void)handleCTAOpenURL:(NSURL *)ctaURL {
#if !CLEVERTAP_NO_INAPP_SUPPORT
        if (self.instance.urlDelegate) {
            // URL DELEGATE FOUND. OPEN DEEP LINKS ONLY IF USER ALLOWS IT
            if ([self.instance.urlDelegate respondsToSelector: @selector(shouldHandleCleverTapURL: forChannel:)] && [self.instance.urlDelegate shouldHandleCleverTapURL: ctaURL forChannel: CleverTapInAppNotification]) {
                [CTUtils runSyncMainQueue:^{
                    [CTUIUtils openURL:ctaURL forModule:@"InApp"];
                }];
            }
        }
        else {
            // OPEN DEEP LINKS BY DEFAULT
            [CTUtils runSyncMainQueue:^{
                [CTUIUtils openURL:ctaURL forModule:@"InApp"];
            }];
        }
#endif
}

- (void)triggerCustomTemplateAction:(CTCustomTemplateInAppData *)actionData forNotification:(CTInAppNotification *)notification {
    if (actionData && actionData.templateName) {
        if ([self.templatesManager isRegisteredTemplateWithName:actionData.templateName]) {
            CTCustomTemplateInAppData *inAppData = [actionData copy];
            [inAppData setIsAction:YES];
            CTInAppNotification *notificationFromAction = [self createNotificationForAction:inAppData andParentNotification:notification];
            
            if ([self.templatesManager isVisualTemplateWithName:inAppData.templateName]) {
                [self _addInAppNotificationInFrontOfQueue:notificationFromAction];
            } else {
                NSSet *fileURLs = [self.templatesManager fileArgsURLsForInAppData:notificationFromAction.customTemplateInAppData];
                [self.fileDownloader downloadFiles:[fileURLs allObjects] withCompletionBlock:^(NSDictionary<NSString *,NSNumber *> * _Nonnull status) {
                    for (NSString *url in status) {
                        if (![status[url] boolValue]) {
                            CleverTapLogDebug(self.config.logLevel, @"%@: Cannot trigger action due to file download error.", [self class]);
                            return;
                        }
                    }
                    [CTUtils runSyncMainQueue:^{
                        [self.templatesManager presentNotification:notificationFromAction withDelegate:self andFileDownloader:self.fileDownloader];
                    }];
                }];
            }
        } else {
            CleverTapLogDebug(self.config.logLevel, @"%@: Cannot trigger non-registered template with name: %@", [self class], actionData.templateName);
        }
    } else {
        CleverTapLogDebug(self.config.logLevel, @"%@: Cannot trigger action without template name.", [self class]);
    }
}

- (CTInAppNotification *)createNotificationForAction:(CTCustomTemplateInAppData *)inAppData andParentNotification:(CTInAppNotification *)notification {
    NSMutableDictionary *json = [@{
        CLTAP_INAPP_ID: notification.Id ? notification.Id : @"",
        CLTAP_PROP_WZRK_ID: notification.campaignId ? notification.campaignId : @"",
        CLTAP_INAPP_TYPE: [CTInAppUtils inAppTypeString:CTInAppTypeCustom],
        CLTAP_INAPP_EXCLUDE_GLOBAL_CAPS: @(YES),
        CLTAP_INAPP_EXCLUDE_FROM_CAPS: @(YES),
        CLTAP_INAPP_TTL: @(notification.timeToLive)
    } mutableCopy];
    
    if (notification.jsonDescription[CLTAP_NOTIFICATION_PIVOT]) {
        json[CLTAP_NOTIFICATION_PIVOT] = notification.jsonDescription[CLTAP_NOTIFICATION_PIVOT];
    }
    if (notification.jsonDescription[CLTAP_NOTIFICATION_CONTROL_GROUP_ID]) {
        json[CLTAP_NOTIFICATION_CONTROL_GROUP_ID] = notification.jsonDescription[CLTAP_NOTIFICATION_CONTROL_GROUP_ID];
    }
    
    [json addEntriesFromDictionary:inAppData.json];
    
    return [[CTInAppNotification alloc] initWithJSON:json];
}

- (void)handleInAppPushPrimer:(CTInAppNotification *)notification
           fromViewController:(CTInAppDisplayViewController *)controller
       withFallbackToSettings:(BOOL)isFallbackToSettings {
    CleverTapLogDebug(self.config.logLevel, @"%@: InApp Push Primer Accepted:", self);
    [pushPrimerManager promptForOSPushNotificationWithFallbackToSettings:isFallbackToSettings withCompletionBlock:nil];
    
}

- (void)inAppPushPrimerDidDismissed {
    [pushPrimerManager notifyPushPermissionResponse:NO];
}

#pragma mark - Handle InApp test from Push
- (BOOL)didHandleInAppTestFromPushNotificaton:(NSDictionary * _Nullable)notification {
#if !CLEVERTAP_NO_INAPP_SUPPORT
    if ([CTUIUtils runningInsideAppExtension] || !notification || [notification count] <= 0) {
        return NO;
    }
    
    // Handle S3 URL path (newer approach)
    NSString *s3URL = notification[@"wzrk_inapp_s3_url"];
    if (s3URL) {
        [self fetchAndDisplayInAppFromS3:s3URL withPreviewType:notification[CLTAP_INAPP_PREVIEW_TYPE]];
        return YES;
    }
    
    // fallback: handle legacy JSON
    NSString *jsonString = notification[@"wzrk_inapp"];
    if (!jsonString) {
        return NO;
    }
    
    [self.instance.impressionManager resetSession];
    CleverTapLogDebug(self.config.logLevel, @"%@: Received in-app notification from push payload", self);
    
    NSMutableDictionary *inapp = [self parseInAppJSON:jsonString];
    if (!inapp) {
        return YES;
    }
    
    // Transform HTML preview if needed
    inapp = [self transformHTMLPreviewIfNeeded:inapp withType:notification[CLTAP_INAPP_PREVIEW_TYPE]] ?: inapp;
    
    [self scheduleInAppDisplay:inapp];
    
#endif
    return YES;
}

#pragma mark - Helper Methods

- (void)fetchAndDisplayInAppFromS3:(NSString *)url withPreviewType:(NSString *)previewType {
    __weak typeof(self) weakSelf = self;
    [_instance fetchInAppPreviewContent:url onSuccess:^(NSDictionary *inappJson) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        
        NSMutableDictionary *inapp = [inappJson mutableCopy];
        if (!inapp) {
            return;
        }
        
        // Transform HTML preview if needed
        inapp = [strongSelf transformHTMLPreviewIfNeeded:inapp withType:previewType] ?: inapp;
        
        [CTUtils runAsyncMainQueue:^{
            [strongSelf scheduleInAppDisplay:inapp];
        }];
        
    }];
}

- (NSMutableDictionary *)parseInAppJSON:(NSString *)jsonString {
    if (!jsonString) {
        return nil;
    }
    
    NSData *data = [jsonString dataUsingEncoding:NSUTF8StringEncoding];
    NSError *error = nil;
    NSMutableDictionary *inapp = [NSJSONSerialization JSONObjectWithData:data
                                                                 options:NSJSONReadingMutableContainers
                                                                   error:&error];
    
    if (!inapp || error) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Failed to parse inapp notification as JSON: %@", self, error.localizedDescription);
    }
    
    return inapp;
}

- (NSMutableDictionary *)transformHTMLPreviewIfNeeded:(NSMutableDictionary *)inapp
                                             withType:(NSString *)previewType {
    if (!previewType || !inapp) {
        return nil;
    }
    
    if ([previewType isEqualToString:CLTAP_INAPP_IMAGE_INTERSTITIAL_TYPE] ||
        [previewType isEqualToString:CLTAP_INAPP_ADVANCED_BUILDER_TYPE]) {
        
        NSMutableDictionary *htmlInapp = [self handleHTMLInAppPreview:inapp];
        if (!htmlInapp) {
            CleverTapLogDebug(self.config.logLevel, @"%@: Failed to handle HTML inapp preview transformation", self);
        }
        return htmlInapp;
    }
    
    return nil;
}

- (void)scheduleInAppDisplay:(NSMutableDictionary *)inapp {
    if (!inapp) {
        return;
    }
    
    float delay = self.isAppActiveForeground ? 0.5 : 2.0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        @try {
            [self prepareNotificationForDisplay:inapp];
        } @catch (NSException *e) {
            CleverTapLogDebug(self.config.logLevel, @"%@: Failed to display inapp notification: %@",
                            self, e.debugDescription);
        }
    });
}

- (NSString *)imageInterstitialHtml {
    if (!_imageInterstitialHtml) {
        NSString *path = [[CTInAppUtils bundle] pathForResource:CLTAP_INAPP_IMAGE_INTERSTITIAL_HTML_NAME ofType:@"html"];
        NSData *data = [NSData dataWithContentsOfFile:path];
        _imageInterstitialHtml = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    }
    return _imageInterstitialHtml;
}

- (NSString *)wrapImageInterstitialContent:(NSString *)content {
    NSString *html = [self imageInterstitialHtml];
    if (html && content) {
        NSArray *parts = [html componentsSeparatedByString:CLTAP_INAPP_HTML_SPLIT];
        if ([parts count] == 2) {
            return [NSString stringWithFormat:@"%@%@%@", parts[0], content, parts[1]];
        }
    }
    return nil;
}

- (NSMutableDictionary *)handleHTMLInAppPreview:(NSMutableDictionary *)inapp {
    NSMutableDictionary *htmlInapp = [inapp mutableCopy];
    NSString *config = [htmlInapp valueForKeyPath:CLTAP_INAPP_IMAGE_INTERSTITIAL_CONFIG];
    NSString *htmlContent = [self wrapImageInterstitialContent:[CTUtils jsonObjectToString:config]];
    if (config && htmlContent) {
        htmlInapp[@"type"] = CLTAP_INAPP_HTML_TYPE;
        id data = htmlInapp[CLTAP_INAPP_DATA_TAG];
        if (data && [data isKindOfClass:[NSDictionary class]]) {
            data = [data mutableCopy];
            // Update the html
            data[CLTAP_INAPP_HTML] = htmlContent;
        } else {
            // If data key is not present or it is not a dictionary,
            // set it and overwrite it
            htmlInapp[CLTAP_INAPP_DATA_TAG] = @{
                CLTAP_INAPP_HTML: htmlContent
            };
        }
        return htmlInapp;
    } else {
        CleverTapLogDebug(self.config.logLevel, @"%@: Failed to parse the image-interstitial notification", self);
        return nil;
    }
}

#pragma mark - Request for Push Permission

- (NSArray *)filterRFPInApps:(NSArray *)inappNotifs {
    // Don't add inapps in queue if it is RFP inapp and push is enabled.
    NSMutableArray *filteredInAppNotifs = [NSMutableArray new];
    for (NSDictionary *inAppJSON in inappNotifs) {
        if (![self isRFPInApp:inAppJSON]) {
            [filteredInAppNotifs addObject:inAppJSON];
        } else {
            CleverTapLogDebug(self.config.logLevel, @"%@: Not adding InApp having Push Permission action button in queue as Push Notification permission is already granted: %@", self, inAppJSON[@"wzrk_id"]);
        }
    }
    return filteredInAppNotifs;
}

- (BOOL)isRFPInApp:(NSDictionary *)inAppJSON {
    BOOL isRFP = inAppJSON[@"rfp"] ? [inAppJSON[@"rfp"] boolValue] : NO;
    return isRFP;
}

@end
