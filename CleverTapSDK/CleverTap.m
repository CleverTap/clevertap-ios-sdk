
#import "CleverTap.h"
#import "CleverTapInternal.h"
#import "CTUtils.h"
#import "CTUIUtils.h"
#import "CTSwizzle.h"
#import "CTSwizzleManager.h"
#import "CTConstants.h"
#import "CTPlistInfo.h"
#import "CTInAppUtils.h"
#import "CTDeviceInfo.h"
#import "CTPreferences.h"
#import "CTEventBuilder.h"
#import "CTProfileBuilder.h"
#import "CTLocalDataStore.h"
#import "CleverTapUTMDetail.h"
#import "CleverTapEventDetail.h"
#import "CleverTapSyncDelegate.h"
#import "CleverTapURLDelegate.h"
#import "CleverTapInstanceConfig.h"
#import "CleverTapInstanceConfigPrivate.h"
#import "CleverTapPushNotificationDelegate.h"
#import "CleverTapInAppNotificationDelegate.h"
#import "CTValidationResult.h"
#import "CTValidationResultStack.h"
#import "CTIdentityRepoFactory.h"
#import "CTLoginInfoProvider.h"
#import "CTDispatchQueueManager.h"
#import "CTMultiDelegateManager.h"
#if __has_include("CTImpressionManager.h")
#import "CTImpressionManager.h"
#endif
#import "CTFileDownloader.h"
#import "CTCryptMigrator.h"

#if !defined(CLEVERTAP_TVOS)
#import "CTContentFetchManager.h"
#endif

#if !CLEVERTAP_NO_INAPP_SUPPORT
#import "CTInAppFCManager.h"
#import "CTInAppNotification.h"
#import "CTInAppDisplayViewController.h"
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
#import "CTPushPrimerManager.h"
#import "CTInAppDisplayManager.h"
#import "CleverTap+InAppsResponseHandler.h"
#import "CTInAppEvaluationManager.h"
#import "CTInAppTriggerManager.h"
#import "CTCustomTemplatesManager-Internal.h"
#import "CTSystemAppFunctions.h"
#endif

#if !CLEVERTAP_NO_INBOX_SUPPORT
#import "CTInboxController.h"
#import "CleverTap+Inbox.h"
#import "CleverTapInboxViewControllerPrivate.h"
#endif

#if CLEVERTAP_SSL_PINNING
#import "CTPinnedNSURLSessionDelegate.h"
static NSArray *sslCertNames;
#endif

#if !CLEVERTAP_NO_DISPLAY_UNIT_SUPPORT
#import "CTDisplayUnitController.h"
#import "CleverTap+DisplayUnit.h"
#import "CleverTapDisplayUnitCache.h"
// Native Display uses these two classes with its own storage names. They are imported here as well
// as in the in-app block above. Display units are built even when in-app is compiled out.
#import "CTImpressionManager.h"
#import "CTInAppTriggerManager.h"
#endif

#import "CTBatchSentDelegate.h"
#import "CTAttachToBatchHeaderDelegate.h"
#import "CTSwitchUserDelegate.h"

#import "CleverTap+FeatureFlags.h"
#import "CleverTapFeatureFlagsPrivate.h"
#import "CTFeatureFlagsController.h"

#import "CleverTap+ProductConfig.h"
#import "CleverTapProductConfigPrivate.h"
#import "CTProductConfigController.h"

#import "CTVarCache.h"
#import "CTVariables.h"
#import "CleverTap+CTVar.h"

#import "CTRequestFactory.h"
#import "CTRequestSender.h"
#import "CTDomainFactory.h"
#import "CleverTap+SCDomain.h"

#import "CTEncryptionManager.h"

#import <objc/runtime.h>
#if __has_include(<CleverTapSDK/CleverTapSDK-Swift.h>)
#import <CleverTapSDK/CleverTapSDK-Swift.h>
#else
#import "CleverTapSDK-Swift.h"
#endif

#import "CTValidationConfig.h"
#import "CTDataFlattener.h"
static const void *const kQueueKey = &kQueueKey;
static const void *const kNotificationQueueKey = &kNotificationQueueKey;
static NSMutableDictionary *auxiliarySdkVersions;

static NSRecursiveLock *instanceLock;
static const int kMaxBatchSize = 49;
NSString *const kQUEUE_NAME_PROFILE = @"net_queue_profile";
NSString *const kQUEUE_NAME_EVENTS = @"events";
NSString *const kQUEUE_NAME_NOTIFICATIONS = @"notifications";

NSString *const kI_KEY = @"CLTAP_I_KEY";
NSString *const kJ_KEY = @"CLTAP_J_KEY";

NSString *const kMultiUserPrefix = @"mt_";

NSString *const kNetworkInfoReportingKey = @"NetworkInfo";

NSString *const kWR_KEY_PERSONALISATION_ENABLED = @"boolPersonalisationEnabled";
NSString *const CleverTapProfileDidInitializeNotification = CLTAP_PROFILE_DID_INITIALIZE_NOTIFICATION;
NSString *const CleverTapProfileDidChangeNotification = CLTAP_PROFILE_DID_CHANGE_NOTIFICATION;
NSString *const CleverTapGeofencesDidUpdateNotification = CLTAP_GEOFENCES_DID_UPDATE_NOTIFICATION;

NSString *const kOnUserLoginAction = @"onUserLogin";
NSString *const kInstanceWithCleverTapIDAction = @"instanceWithCleverTapID";

static int currentRequestTimestamp = 0;
static int initialAppEnteredForegroundTime = 0;
static BOOL isAutoIntegrated;
static BOOL freshAppLaunchSent = NO;

typedef NS_ENUM(NSInteger, CleverTapPushTokenRegistrationAction) {
    CleverTapPushTokenRegister,
    CleverTapPushTokenUnregister,
};

#if !CLEVERTAP_NO_INBOX_SUPPORT
@interface CleverTapInboxMessage ()
- (instancetype) init __unavailable;
- (instancetype)initWithJSON:(NSDictionary *)json;
@end
#endif

#if !CLEVERTAP_NO_INBOX_SUPPORT
@interface CleverTap () <CTInboxDelegate, CleverTapInboxViewControllerAnalyticsDelegate> {}
@property(atomic, strong) CTInboxController *inboxController;
@property(nonatomic, strong) NSMutableArray<CleverTapInboxUpdatedBlock> *inboxUpdateBlocks;
@property(atomic, assign) NSTimeInterval lastInboxRefreshTimestamp;
@property(atomic, assign) BOOL isInboxV2Enabled;
@property(nonatomic, assign) BOOL needsInboxFetchAfterProfileSend;
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *inboxViewedDebounceMap;
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *inboxClickedDebounceMap;
@end
#endif

@interface CleverTap () {}
#if CLEVERTAP_SSL_PINNING
@property(nonatomic, strong) CTPinnedNSURLSessionDelegate *urlSessionDelegate;
#endif
@end

#if !CLEVERTAP_NO_DISPLAY_UNIT_SUPPORT
@interface CleverTap () {}
@property (nonatomic, strong) id<CleverTapDisplayUnitCache> displayUnitCache;
@property (atomic, weak) id <CleverTapDisplayUnitDelegate> displayUnitDelegate;

// Native Display frequency caps. Kept separate from the in-app ones on purpose. If they were
// shared, a display unit would count towards an in-app's limits and the other way round. All five
// are nil when the instance is analytics only or running in an app extension.
@property (nonatomic, strong, readwrite) CTNdStore *ndStore;
@property (nonatomic, strong, readwrite) CTNdFCManager *ndFCManager;
@property (nonatomic, strong, readwrite) CTNdEvaluationManager *ndEvaluationManager;
@property (nonatomic, strong, readwrite) CTImpressionManager *ndImpressionManager;
@property (nonatomic, strong, readwrite) CTInAppTriggerManager *ndTriggerManager;

// Used only to warn when the app never reports a view. Without those reports nothing is counted.
// Every Native Display cap then stays open. Nothing looks wrong unless we say so.
@property (atomic, assign) BOOL sentCappedNativeDisplaysToApp;
@property (atomic, assign) BOOL appReportedANativeDisplayView;
@end
#endif

@interface CleverTap () <CTFeatureFlagsDelegate, CleverTapPrivateFeatureFlagsDelegate> {}
@property (atomic, strong) CTFeatureFlagsController *featureFlagsController;
@property (atomic, strong, readwrite, nonnull) CleverTapFeatureFlags *featureFlags;

@end

@interface CleverTap () <CTProductConfigDelegate, CleverTapPrivateProductConfigDelegate> {}
@property (atomic, strong) CTProductConfigController *productConfigController;
@property (atomic, strong, readwrite, nonnull) CleverTapProductConfig *productConfig;

@end

@interface CleverTap () <CTDomainResolverDelegate> {}
@end

#if !defined(CLEVERTAP_TVOS)
@interface CleverTap () <CTContentFetchManagerDelegate> {}
@end
#endif

#import <UserNotifications/UserNotifications.h>

@interface CleverTap () <UIApplicationDelegate> {
}

@property (nonatomic, strong, readwrite) CleverTapInstanceConfig *config;
@property (nonatomic, assign) NSTimeInterval lastAppLaunchedTime;
@property (nonatomic, assign) NSTimeInterval userLastVisitTs;
@property (nonatomic, strong) CTDeviceInfo *deviceInfo;
@property (nonatomic, strong) CTLocalDataStore *localDataStore;
@property (nonatomic, strong) CTDispatchQueueManager *dispatchQueueManager;
@property (nonatomic, strong) CTCryptMigrator *cryptMigrator;

@property (nonatomic, strong) NSMutableArray *eventsQueue;
@property (nonatomic, strong) NSMutableArray *profileQueue;
@property (nonatomic, strong) NSMutableArray *notificationsQueue;
@property (nonatomic, strong) NSURLSession *urlSession;
@property (nonatomic, strong) CTDomainFactory *domainFactory;
@property (nonatomic, strong) CTRequestSender *requestSender;
@property (nonatomic, assign) NSTimeInterval lastMutedTs;
@property (nonatomic, assign) int sendQueueFails;

@property (nonatomic, assign, readwrite) BOOL isAppForeground;

@property (nonatomic, assign) BOOL pushedAPNSId;
@property (atomic, assign) BOOL currentUserOptedOut;
@property (atomic, assign) BOOL currentUserOptedOutAllowSystemEvents;
@property (atomic, assign) BOOL offline;
@property (atomic, assign) BOOL enableNetworkInfoReporting;
@property (atomic, assign) BOOL initialEventsPushed;
@property (atomic, assign) CLLocationCoordinate2D userSetLocation;
@property (nonatomic, assign) double lastLocationPingTime;

@property (atomic, retain) NSDictionary *wzrkParams;
@property (atomic, retain) NSDictionary *lastUTMFields;
@property (atomic, strong) NSString *currentViewControllerName;

@property (atomic, strong) CTValidationResultStack *validationResultStack;
@property (nonatomic, strong) CTSessionManager *sessionManager;

@property (atomic, weak) id <CleverTapSyncDelegate> syncDelegate;
@property (atomic, weak) id <CleverTapURLDelegate> urlDelegate;
@property (atomic, weak) id <CleverTapPushNotificationDelegate> pushNotificationDelegate;
@property (atomic, weak) id <CleverTapInAppNotificationDelegate> inAppNotificationDelegate;
@property (nonatomic, weak) id <CleverTapDomainDelegate> domainDelegate;

@property (atomic, weak) id <CTBatchSentDelegate> batchSentDelegate;
@property (nonatomic, strong, readwrite) CTMultiDelegateManager *delegateManager;

@property (nonatomic, strong, readwrite) CTFileDownloader *fileDownloader;

#if !defined(CLEVERTAP_TVOS)
@property (nonatomic, strong) CTContentFetchManager *contentFetchManager;
#endif

#if !CLEVERTAP_NO_INAPP_SUPPORT
@property (atomic, weak) id <CleverTapPushPermissionDelegate> pushPermissionDelegate;
@property (atomic, strong) CTPushPrimerManager *pushPrimerManager;

@property (strong, nonatomic, nullable) CleverTapFetchInAppsBlock fetchInAppsBlock;
@property (nonatomic, strong, readwrite) CTInAppFCManager *inAppFCManager;
@property (nonatomic, strong, readwrite) CTInAppEvaluationManager *inAppEvaluationManager;
@property (nonatomic, strong, readwrite) CTInAppDisplayManager *inAppDisplayManager;
@property (nonatomic, strong, readwrite) CTImpressionManager *impressionManager;
@property (nonatomic, strong, readwrite) CTInAppStore * _Nullable inAppStore;
@property (nonatomic, strong, readwrite) CTCustomTemplatesManager *customTemplatesManager;
@property (nonatomic, strong, readwrite) CTSystemTemplateActionHandler *systemTemplateActionHandler;
#endif

@property (atomic, strong) NSString *processingLoginUserIdentifier;

@property (nonatomic, assign, readonly) BOOL sslPinningEnabled;

@property (atomic, assign) BOOL geofenceLocation;
@property (nonatomic, strong) NSString *gfSDKVersion;

@property (nonatomic, strong) CTVariables *variables;

@property (nonatomic, strong) NSLocale *locale;

@property (atomic, assign) BOOL isUserSwitching;
@property (nonatomic, strong) CTValidationConfig *validationConfig;

- (instancetype)init __unavailable;

@end

@implementation CleverTap

@synthesize wzrkParams=_wzrkParams;
@synthesize syncDelegate=_syncDelegate;
@synthesize urlDelegate=_urlDelegate;
@synthesize pushNotificationDelegate=_pushNotificationDelegate;
@synthesize inAppNotificationDelegate=_inAppNotificationDelegate;
@synthesize userSetLocation=_userSetLocation;
@synthesize offline=_offline;
@synthesize geofenceLocation=_geofenceLocation;
@synthesize domainDelegate=_domainDelegate;

#if !CLEVERTAP_NO_DISPLAY_UNIT_SUPPORT
@synthesize displayUnitDelegate=_displayUnitDelegate;
#endif

@synthesize featureFlagsDelegate=_featureFlagsDelegate;
@synthesize productConfigDelegate=_productConfigDelegate;
#if !CLEVERTAP_NO_INAPP_SUPPORT
@synthesize pushPermissionDelegate=_pushPermissionDelegate;
#endif

static CTPlistInfo *_plistInfo;
static NSMutableDictionary<NSString*, CleverTap*> *_instances;
static CleverTapInstanceConfig *_defaultInstanceConfig;
static BOOL sharedInstanceErrorLogged;

#pragma mark - Lifecycle

+ (void)load {
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onDidFinishLaunchingNotification:) name:UIApplicationDidFinishLaunchingNotification object:nil];
}

+ (void)initialize {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instanceLock = [NSRecursiveLock new];
        _instances = [NSMutableDictionary new];
        _plistInfo = [CTPlistInfo sharedInstance];
#if CLEVERTAP_SSL_PINNING
        // Only pin anchor/CA certificates
        sslCertNames = @[@"AmazonRootCA1"];
#endif
    });
}

+ (void)onDidFinishLaunchingNotification:(NSNotification *)notification {
    if (initialAppEnteredForegroundTime <= 0) {
        initialAppEnteredForegroundTime = (int) [[[NSDate alloc] init] timeIntervalSince1970];
    }
    NSDictionary *launchOptions = notification.userInfo;
    if (!_instances || [_instances count] <= 0) {
        [[self sharedInstance] notifyApplicationLaunchedWithOptions:launchOptions];
        return;
    }
    
    if ([_instances respondsToSelector: @selector(enumerateKeysAndObjectsUsingBlock:)]) {
        [_instances enumerateKeysAndObjectsUsingBlock:^(NSString* _Nonnull key, CleverTap* _Nonnull instance, BOOL * _Nonnull stop) {
            if ([instance respondsToSelector: @selector(notifyApplicationLaunchedWithOptions:)]) {
                [instance notifyApplicationLaunchedWithOptions:launchOptions];
            }
        }];
    }
}

+ (nullable instancetype)autoIntegrate {
    return [self _autoIntegrateWithCleverTapID:nil];
}

+ (nullable instancetype)autoIntegrateWithCleverTapID:(NSString *)cleverTapID {
    return [self _autoIntegrateWithCleverTapID:cleverTapID];
}

+ (nullable instancetype)_autoIntegrateWithCleverTapID:(NSString *)cleverTapID {
    CleverTapLogStaticInfo(@"%@: Auto Integration enabled", self);
    isAutoIntegrated = YES;
    [CTSwizzleManager swizzleAppDelegate];
    CleverTap *instance = cleverTapID ? [CleverTap sharedInstanceWithCleverTapID:cleverTapID] : [CleverTap sharedInstance];
    return instance;
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
#if !defined(CLEVERTAP_TVOS)
    if ([keyPath isEqualToString:@"delegate"]) {
        if (@available(iOS 10.0, *)) {
            Class cls = [[UNUserNotificationCenter currentNotificationCenter].delegate class];
            if (class_getInstanceMethod(cls, NSSelectorFromString(@"userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:"))) {
                SEL sel = NSSelectorFromString(@"userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:");
                if (sel) {
                    __block NSInvocation *invocation = nil;
                    invocation = [cls ct_swizzleMethod:sel withBlock:^(id obj, UNUserNotificationCenter *center, UNNotificationResponse *response, void (^completion)(void) ) {
                        [CleverTap handlePushNotification:response.notification.request.content.userInfo openDeepLinksInForeground:YES];
                        [invocation setArgument:&center atIndex:2];
                        [invocation setArgument:&response atIndex:3];
                        [invocation setArgument:&completion atIndex:4];
                        [invocation invokeWithTarget:obj];
                    } error:nil];
                }
            }
            [CTSwizzleManager swizzleWillPresentOnClass:cls];
        }
    }
#endif
}

#pragma mark - Instance Lifecycle

+ (nullable instancetype)sharedInstance {
    return [self _sharedInstanceWithCleverTapID:nil];
}

+ (nullable instancetype)sharedInstanceWithCleverTapID:(NSString *)cleverTapID {
    return [self _sharedInstanceWithCleverTapID:cleverTapID];
}

+ (nullable instancetype)_sharedInstanceWithCleverTapID:(NSString *)cleverTapID {
    @try {
        [instanceLock lock];
        if (_defaultInstanceConfig == nil) {
            if (!_plistInfo.accountId || !_plistInfo.accountToken) {
                if (!sharedInstanceErrorLogged) {
                    sharedInstanceErrorLogged = YES;
                    CleverTapLogStaticInfo(@"Unable to initialize default CleverTap SDK instance. %@: %@ %@: %@", CLTAP_ACCOUNT_ID_LABEL, _plistInfo.accountId, CLTAP_TOKEN_LABEL, _plistInfo.accountToken);
                }
                return nil;
            }
            if (_plistInfo.proxyDomain.length > 0 && _plistInfo.spikyProxyDomain.length > 0) {
                _defaultInstanceConfig = [[CleverTapInstanceConfig alloc] initWithAccountId:_plistInfo.accountId accountToken:_plistInfo.accountToken proxyDomain:_plistInfo.proxyDomain spikyProxyDomain:_plistInfo.spikyProxyDomain isDefaultInstance:YES];
            } else if (_plistInfo.proxyDomain.length > 0) {
                _defaultInstanceConfig = [[CleverTapInstanceConfig alloc] initWithAccountId:_plistInfo.accountId accountToken:_plistInfo.accountToken proxyDomain:_plistInfo.proxyDomain isDefaultInstance:YES];
            } else if (_plistInfo.handshakeDomain.length > 0) {
                _defaultInstanceConfig = [[CleverTapInstanceConfig alloc] initWithAccountId:_plistInfo.accountId accountToken:_plistInfo.accountToken handshakeDomain:_plistInfo.handshakeDomain isDefaultInstance:YES];
            } else {
                _defaultInstanceConfig = [[CleverTapInstanceConfig alloc] initWithAccountId:_plistInfo.accountId accountToken:_plistInfo.accountToken accountRegion:_plistInfo.accountRegion isDefaultInstance:YES];
            }
            
            if (_defaultInstanceConfig == nil) {
                return nil;
            }
            _defaultInstanceConfig.enablePersonalization = [CleverTap isPersonalizationEnabled];
            _defaultInstanceConfig.logLevel = [self getDebugLevel];
            _defaultInstanceConfig.enableFileProtection = _plistInfo.enableFileProtection;
            _defaultInstanceConfig.handshakeDomain = _plistInfo.handshakeDomain;
            NSString *regionLog = (!_plistInfo.accountRegion || _plistInfo.accountRegion.length < 1) ? @"default" : _plistInfo.accountRegion;
            NSString *proxyDomainLog = (!_plistInfo.proxyDomain || _plistInfo.proxyDomain.length < 1) ? @"" : _plistInfo.proxyDomain;
            NSString *spikyProxyDomainLog = (!_plistInfo.spikyProxyDomain || _plistInfo.spikyProxyDomain.length < 1) ? @"" : _plistInfo.spikyProxyDomain;
            CleverTapLogStaticInfo(@"Initializing default CleverTap SDK instance. %@: %@ %@: %@ %@: %@ %@: %@ %@: %@ %@: %d", CLTAP_ACCOUNT_ID_LABEL, _plistInfo.accountId, CLTAP_TOKEN_LABEL, _plistInfo.accountToken, CLTAP_REGION_LABEL, regionLog, CLTAP_PROXY_DOMAIN_LABEL, proxyDomainLog, CLTAP_SPIKY_PROXY_DOMAIN_LABEL, spikyProxyDomainLog, CLTAP_ENABLE_FILE_PROTECTION, _plistInfo.enableFileProtection);
        }
        return [self _instanceWithConfig:_defaultInstanceConfig andCleverTapID:cleverTapID];
    } @finally {
        [instanceLock unlock];
    }
}

+ (instancetype)instanceWithConfig:(CleverTapInstanceConfig*)config {
    return [self _instanceWithConfig:config andCleverTapID:nil];
}

+ (instancetype)instanceWithConfig:(CleverTapInstanceConfig *)config andCleverTapID:(NSString *)cleverTapID {
    return [self _instanceWithConfig:config andCleverTapID:cleverTapID];
}

+ (instancetype)_instanceWithConfig:(CleverTapInstanceConfig *)config andCleverTapID:(NSString *)cleverTapID {
    if (!_instances) {
        _instances = [[NSMutableDictionary alloc] init];
    }
    __block CleverTap *instance = [_instances objectForKey:config.accountId];
    if (instance == nil || instance.deviceInfo.deviceId == nil) {
        if (config.accountId) {
            instance = [[self alloc] initWithConfig:config andCleverTapID:cleverTapID];
            _instances[config.accountId] = instance;
            [instance recordDeviceErrors];
#if !CLEVERTAP_NO_INAPP_SUPPORT
            // Set resume status for inApp notifications to handle it on device level
            [instance.inAppDisplayManager _resumeInAppNotifications];
#endif
        }
    } else {
        if ([instance.deviceInfo isErrorDeviceID] && instance.config.useCustomCleverTapId && cleverTapID != nil && [CTUtils isValidCleverTapId:cleverTapID]) {
            [instance _asyncSwitchUser:nil withCachedGuid:nil andCleverTapID:cleverTapID forAction:kInstanceWithCleverTapIDAction];
        }
    }
    return instance;
}

- (instancetype)initWithConfig:(CleverTapInstanceConfig*)config andCleverTapID:(NSString *)cleverTapID {
    self = [super init];
    if (self) {
        _config = [config copy];
        if (_config.analyticsOnly) {
            CleverTapLogDebug(_config.logLevel, @"%@ is configured as analytics only!", self);
        }
        _deviceInfo = [[CTDeviceInfo alloc] initWithConfig:_config andCleverTapID:cleverTapID];
        NSMutableDictionary *initialProfileValues = [NSMutableDictionary new];
        if (_deviceInfo.carrier && ![_deviceInfo.carrier isEqualToString:@""]) {
            initialProfileValues[CLTAP_SYS_CARRIER] = _deviceInfo.carrier;
        }
        if (_deviceInfo.countryCode && ![_deviceInfo.countryCode isEqualToString:@""]) {
            initialProfileValues[CLTAP_SYS_CC] = _deviceInfo.countryCode;
        }
        if (_deviceInfo.timeZone&& ![_deviceInfo.timeZone isEqualToString:@""]) {
            initialProfileValues[CLTAP_SYS_TZ] = _deviceInfo.timeZone;
        }
        
        self.dispatchQueueManager = [[CTDispatchQueueManager alloc] initWithConfig:_config];
        self.delegateManager = [[CTMultiDelegateManager alloc] init];
        
        _cryptMigrator = [[CTCryptMigrator alloc] initWithConfig:_config andDeviceInfo:_deviceInfo];

#if !CLEVERTAP_NO_INAPP_SUPPORT
        if (![CTUIUtils runningInsideAppExtension]) {
            [self dedupeSSEvaluationIds];
        }
#endif

        _localDataStore = [[CTLocalDataStore alloc] initWithConfig:_config profileValues:initialProfileValues andDeviceInfo:_deviceInfo dispatchQueueManager:_dispatchQueueManager];
        
        _lastAppLaunchedTime = [self eventGetLastTime:CLTAP_APP_LAUNCHED_EVENT];
        CleverTapEventDetail *eventDetails = [self getUserEventLog:CLTAP_APP_LAUNCHED_EVENT];
        _userLastVisitTs = eventDetails ? eventDetails.lastTime : -1;
        self.validationResultStack = [[CTValidationResultStack alloc] initWithConfig:_config];
        self.userSetLocation = kCLLocationCoordinate2DInvalid;
        self.validationConfig = [CTValidationConfig defaultConfigWithCountryCode:_deviceInfo.countryCode];
        [CTProfileBuilder initializeWithValidationConfig:self.validationConfig];
        [CTEventBuilder initializeWithValidationConfig:self.validationConfig];
        // save config to defaults
        [CTPreferences archiveObject:config
                         forFileName:[CleverTapInstanceConfig dataArchiveFileNameWithAccountId:_config.accountId]
                              config:_config];
        
        [self _setDeviceNetworkInfoReportingFromStorage];
        [self _setCurrentUserOptOutStateFromStorage];
        [self initNetworking];
        [self inflateQueuesAsync];
        [self addObservers];
        
        self.fileDownloader = [[CTFileDownloader alloc] initWithConfig:self.config];
        // Initialise Variables
        self.variables = [[CTVariables alloc] initWithConfig:self.config deviceInfo:self.deviceInfo fileDownloader:self.fileDownloader];
        // Load Vars and Variants from cache
        [self.variables.varCache loadDiffs];
        [self.variables.varCache loadVariants];
        
#if !defined(CLEVERTAP_TVOS)
        if (self.requestSender && self.domainFactory && self.dispatchQueueManager) {
            self.contentFetchManager = [[CTContentFetchManager alloc] initWithConfig:_config
                                                                       requestSender:self.requestSender
                                                                dispatchQueueManager:self.dispatchQueueManager
                                                                    domainOperations:self.domainFactory
                                                                            delegate:self];
            
            [self.delegateManager addSwitchUserDelegate:self.contentFetchManager];
        } else {
            CleverTapLogDebug(_config.logLevel, @"%@: Failed to initialize contentFetchManager due to missing dependencies", self);
        }
#endif
        
#if !CLEVERTAP_NO_INAPP_SUPPORT
        if (!_config.analyticsOnly && ![CTUIUtils runningInsideAppExtension]) {
            [self initializeInAppSupport];
        }
#endif
#if !CLEVERTAP_NO_DISPLAY_UNIT_SUPPORT
        if (!_config.analyticsOnly && ![CTUIUtils runningInsideAppExtension]) {
            // Runs after in-app. The session manager is built there. Native Display has to
            // give it an impression manager to reset.
            [self initializeNativeDisplaySupport];
            self.sessionManager.ndImpressionManager = self.ndImpressionManager;
        }
#endif
#if defined(CLEVERTAP_TVOS)
        self.sessionManager = [[CTSessionManager alloc] initWithConfig:self.config validationConfig:self.validationConfig];
#endif
        
        int now = [[[NSDate alloc] init] timeIntervalSince1970];
        if (now - initialAppEnteredForegroundTime > 5) {
            _config.isCreatedPostAppLaunched = YES;
        }
        
        [self _initFeatureFlags];
        [self _initProductConfig];
#if !CLEVERTAP_NO_INBOX_SUPPORT
        [self _initInbox];
#endif
        [self notifyUserProfileInitialized];
    }
    
    return self;
}

#if !CLEVERTAP_NO_INAPP_SUPPORT
- (void)initializeInAppSupport {
    CTInAppStore *inAppStore = [[CTInAppStore alloc] initWithConfig:self.config
                                                    delegateManager:self.delegateManager
                                                           deviceId:self.deviceInfo.deviceId];
    self.inAppStore = inAppStore;
    
    CTImpressionManager *impressionManager = [[CTImpressionManager alloc] initWithAccountId:self.config.accountId deviceId:self.deviceInfo.deviceId delegateManager:self.delegateManager];
    CTInAppTriggerManager *triggerManager = [[CTInAppTriggerManager alloc] initWithAccountId:self.config.accountId deviceId:self.deviceInfo.deviceId delegateManager:self.delegateManager];
    
    CTInAppFCManager *inAppFCManager = [[CTInAppFCManager alloc] initWithConfig:self.config delegateManager:self.delegateManager deviceId:[_deviceInfo.deviceId copy] impressionManager:impressionManager inAppTriggerManager:triggerManager];
    
    self.systemTemplateActionHandler = [[CTSystemTemplateActionHandler alloc] init];
    NSDictionary<NSString *, CTCustomTemplate *> *systemAppFunctions = [CTSystemAppFunctions systemAppFunctionsWithHandler:self.systemTemplateActionHandler];
    CTCustomTemplatesManager *templatesManager = [[CTCustomTemplatesManager alloc] initWithConfig:self.config
                                                                               systemAppFunctions:systemAppFunctions];
    
    CTInAppDisplayManager *displayManager = [[CTInAppDisplayManager alloc] initWithCleverTap:self
                                                                        dispatchQueueManager:self.dispatchQueueManager
                                                                              inAppFCManager:inAppFCManager
                                                                           impressionManager:impressionManager
                                                                                  inAppStore:inAppStore
                                                                            templatesManager:templatesManager
                                                                              fileDownloader:self.fileDownloader];
    
    CTInAppEvaluationManager *evaluationManager = [[CTInAppEvaluationManager alloc] initWithAccountId:self.config.accountId deviceId:self.deviceInfo.deviceId delegateManager:self.delegateManager impressionManager:impressionManager inAppDisplayManager:displayManager inAppStore:inAppStore inAppTriggerManager:triggerManager localDataStore:self.localDataStore];
    
    self.customTemplatesManager = templatesManager;
    self.inAppFCManager = inAppFCManager;
    self.impressionManager = impressionManager;
    self.inAppEvaluationManager = evaluationManager;
    self.inAppEvaluationManager.location = self.userSetLocation;
    self.inAppDisplayManager = displayManager;
    [self.delegateManager addSwitchUserDelegate:displayManager];
    
    self.sessionManager = [[CTSessionManager alloc] initWithConfig:self.config impressionManager:self.impressionManager inAppStore:inAppStore validationConfig:self.validationConfig];
    
    self.pushPrimerManager = [[CTPushPrimerManager alloc] initWithConfig:_config inAppDisplayManager:self.inAppDisplayManager dispatchQueueManager:_dispatchQueueManager];
    [self.inAppDisplayManager setPushPrimerManager:self.pushPrimerManager];
    [self.systemTemplateActionHandler setPushPrimerManager:self.pushPrimerManager];
}
#endif

#if !CLEVERTAP_NO_DISPLAY_UNIT_SUPPORT
- (void)initializeNativeDisplaySupport {
    // Native Display keeps its own impression and trigger counts, under its own storage names. The
    // two channels never see each other's numbers. Everything else about these two managers is
    // the same as in-app's.
    self.ndImpressionManager = [[CTImpressionManager alloc] initWithAccountId:self.config.accountId
                                                                     deviceId:self.deviceInfo.deviceId
                                                              delegateManager:self.delegateManager
                                                             storageNamespace:CLTAP_PREFS_ND_IMPRESSIONS_NAMESPACE];
    self.ndTriggerManager = [[CTInAppTriggerManager alloc] initWithAccountId:self.config.accountId
                                                                    deviceId:self.deviceInfo.deviceId
                                                             delegateManager:self.delegateManager
                                                            storageNamespace:CLTAP_PREFS_ND_TRIGGERS_NAMESPACE];

    self.ndStore = [[CTNdStore alloc] initWithConfig:self.config
                                     delegateManager:self.delegateManager
                                            deviceId:self.deviceInfo.deviceId];

    self.ndFCManager = [[CTNdFCManager alloc] initWithConfig:self.config
                                             delegateManager:self.delegateManager
                                                    deviceId:[self.deviceInfo.deviceId copy]
                                           impressionManager:self.ndImpressionManager
                                              triggerManager:self.ndTriggerManager];

    self.ndEvaluationManager = [[CTNdEvaluationManager alloc] initWithAccountId:self.config.accountId
                                                                       deviceId:self.deviceInfo.deviceId
                                                                delegateManager:self.delegateManager
                                                              impressionManager:self.ndImpressionManager
                                                                 triggerManager:self.ndTriggerManager
                                                                        ndStore:self.ndStore
                                                                 localDataStore:self.localDataStore];
    [self.ndEvaluationManager setLocationWithLatitude:self.userSetLocation.latitude
                                            longitude:self.userSetLocation.longitude];
}
#endif

+ (CleverTap *)getGlobalInstance:(NSString *)accountId {
    
    if (!_instances || [_instances count] <= 0) {
        NSSet *allowedClasses = [NSSet setWithObjects:[CleverTapInstanceConfig class], [CTEncryptionManager class], [NSArray class], [NSString class], nil];
        CleverTapInstanceConfig *config = [CTPreferences unarchiveFromFile:[CleverTapInstanceConfig dataArchiveFileNameWithAccountId:accountId] ofTypes:allowedClasses removeFile:NO];
        return [CleverTap instanceWithConfig:config];
    }
    
    return _instances[accountId];
}

// notify application code once we have a device GUID
- (void)notifyUserProfileInitialized {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
        NSString *deviceID = self.deviceInfo.deviceId;
        if (!deviceID) return;
        CleverTapLogInternal(self.config.logLevel, @"%@: Notifying user profile initialized with ID %@", self, deviceID);
        
        id <CleverTapSyncDelegate> apiDelegate = [self syncDelegate];
        
        if (apiDelegate && [apiDelegate respondsToSelector:@selector(profileDidInitialize:)]) {
            [apiDelegate profileDidInitialize:deviceID];
        }
        if (apiDelegate && [apiDelegate respondsToSelector:@selector(profileDidInitialize:forAccountId:)]) {
            [apiDelegate profileDidInitialize:deviceID forAccountId:self.config.accountId];
        }
        
        [[NSNotificationCenter defaultCenter] postNotificationName:CleverTapProfileDidInitializeNotification object:nil userInfo:@{@"CleverTapID" : deviceID, @"CleverTapAccountID":self.config.accountId}];
    });
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Private

+ (void)_setCredentialsWithAccountID:(NSString *)accountID token:(NSString *)token region:(NSString *)region {
    [self _setCredentialsWithAccountID:accountID token:token];
    
    if (region != nil && ![region isEqualToString:@""]) {
        region = [region stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (region.length <= 0) {
            region = nil;
        }
    }
    [_plistInfo setCredentialsWithAccountID:accountID token:token region:region];
}

+ (void)_setCredentialsWithAccountID:(NSString *)accountID token:(NSString *)token proxyDomain:(NSString *)proxyDomain {
    [self _setCredentialsWithAccountID:accountID token:token];
    
    if (proxyDomain != nil && ![proxyDomain isEqualToString:@""]) {
        proxyDomain = [proxyDomain stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (proxyDomain.length <= 0) {
            proxyDomain = nil;
        }
    }
}

+ (void)_setCredentialsWithAccountID:(NSString *)accountID token:(NSString *)token {
    @try {
        [instanceLock lock];
        if (_defaultInstanceConfig) {
            CleverTapLogStaticDebug(@"CleverTap SDK already initialized with accountID: %@ and token: %@. Cannot change credentials to %@ : %@", _defaultInstanceConfig.accountId, _defaultInstanceConfig.accountToken, accountID, token);
            return;
        }
        accountID = [accountID stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        token = [token stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    } @finally {
        [instanceLock unlock];
    }
}

+ (NSMutableDictionary<NSString*, CleverTap*>*)getInstances {
    return _instances;
}

- (void)addObservers {
    NSNotificationCenter *notificationCenter = [NSNotificationCenter defaultCenter];
    [notificationCenter addObserver:self selector:@selector(applicationWillTerminate:) name:UIApplicationWillTerminateNotification object:nil];
    [notificationCenter addObserver:self selector:@selector(applicationWillResignActive:) name:UIApplicationWillResignActiveNotification object:nil];
    [notificationCenter addObserver:self selector:@selector(applicationDidBecomeActive:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [notificationCenter addObserver:self selector:@selector(applicationDidEnterBackground:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [notificationCenter addObserver:self selector:@selector(applicationWillEnterForeground:) name:UIApplicationWillEnterForegroundNotification object:nil];
}

- (NSString*)description {
    return [NSString stringWithFormat:@"CleverTap.%@", self.config.accountId];
}

- (void)initNetworking {
#if CLEVERTAP_SSL_PINNING
    self.urlSessionDelegate = [[CTPinnedNSURLSessionDelegate alloc] initWithConfig:self.config];
    self.domainFactory = [[CTDomainFactory alloc] initWithConfig:self.config pinnedNSURLSessionDelegate:self.urlSessionDelegate sslCertNames: sslCertNames];
    self.requestSender = [[CTRequestSender alloc] initWithConfig:self.config redirectDomain:self.domainFactory.redirectDomain pinnedNSURLSessionDelegate:self.urlSessionDelegate sslCertNames:sslCertNames];
#else
    self.domainFactory = [[CTDomainFactory alloc] initWithConfig:self.config];
    self.requestSender = [[CTRequestSender alloc] initWithConfig:self.config redirectDomain:self.domainFactory.redirectDomain];
#endif
    
    // Set the request sender in the domain factory so it can perform handshakes
    [self.domainFactory setRequestSender:self.requestSender];
    // Ensure the dispatchQueueManager is initialized
    [self.domainFactory setDispatchQueueManager:self.dispatchQueueManager];
    [self.domainFactory setDomainDelegate:self.domainDelegate];
    [self.domainFactory setDomainResolverDelegate:self];
    
    // Perform handshake if needed
    [self.domainFactory runSerialAsyncEnsureHandshake:nil];
}

- (void)setUserSetLocation:(CLLocationCoordinate2D)location {
    _userSetLocation = location;
#if !CLEVERTAP_NO_INAPP_SUPPORT
    [self.inAppEvaluationManager setLocation:location];
#endif
#if !CLEVERTAP_NO_DISPLAY_UNIT_SUPPORT
    [self.ndEvaluationManager setLocationWithLatitude:location.latitude longitude:location.longitude];
#endif
    if (!self.isAppForeground) return;
    // if in foreground, queue the ping event to transmit location update to server
    // min 10 second interval between location pings
    double now = [[[NSDate alloc] init] timeIntervalSince1970];
    if (now > (self.lastLocationPingTime + CLTAP_LOCATION_PING_INTERVAL_SECONDS)) {
        [self queueEvent:@{} withType:CleverTapEventTypePing];
        self.lastLocationPingTime = now;
    }
}

- (CLLocationCoordinate2D)userSetLocation {
    return _userSetLocation;
}

# pragma mark - Handshake Handling

- (void)onHandshakeSuccess {
    [self resetFailsCounter];
}

- (void)onMute {
    [self clearQueues];
}

- (void)resetFailsCounter {
    self.sendQueueFails = 0;
}

- (void)handleSendQueueSuccess {
    [self setLastRequestTimestamp:currentRequestTimestamp];
    [self setFirstRequestTimestampIfNeeded:currentRequestTimestamp];
    [self resetFailsCounter];
}

- (void)handleSendQueueFail {
    self.sendQueueFails += 1;
    if (self.sendQueueFails > 5) {
        [self.domainFactory clearRedirectDomain];
        self.sendQueueFails = 0;
    }
}


#pragma mark - Queue/Dispatch helpers

- (NSString *)endpointForQueue: (NSMutableArray *)queue {
    if (!self.domainFactory.redirectDomain) return nil;
    NSString *accountId = self.config.accountId;
    NSString *sdkRevision = self.deviceInfo.sdkVersion;
    NSString *endpointDomain;
    if (queue == _notificationsQueue) {
        endpointDomain = self.domainFactory.redirectNotifViewedDomain;
    } else {
        endpointDomain = self.domainFactory.redirectDomain;
    }
    NSString *endpointUrl = [[NSString alloc] initWithFormat:@"https://%@/a1?os=iOS&t=%@&z=%@", endpointDomain, sdkRevision, accountId];
    currentRequestTimestamp = (int) [[[NSDate alloc] init] timeIntervalSince1970];
    endpointUrl = [endpointUrl stringByAppendingFormat:@"&ts=%d", currentRequestTimestamp];
    return endpointUrl;
}

- (NSDictionary *)batchHeaderForQueue:(CTQueueType)queueType {
    NSDictionary *appFields = [self generateAppFields];
    NSMutableDictionary *header = [@{@"type" : @"meta", @"af" : appFields} mutableCopy];
    
    header[@"g"] = self.deviceInfo.deviceId;
    header[@"tk"] = self.config.accountToken;
    header[@"id"] = self.config.accountId;
    
    header[@"ddnd"] = @([self getStoredDeviceToken].length <= 0);
    
    header[@"frs"] = @(self.sessionManager.firstRequestInSession);
    self.sessionManager.firstRequestInSession = NO;
    
    int lastTS = [self getLastRequestTimeStamp];
    header[@"l_ts"] = @(lastTS);
    
    int firstTS = [self getFirstRequestTimestamp];
    header[@"f_ts"] = @(firstTS);
    
    NSArray *registeredURLSchemes = _plistInfo.registeredUrlSchemes;
    if (registeredURLSchemes && [registeredURLSchemes count] > 0) {
        header[@"regURLs"] = registeredURLSchemes;
    }
    
    // Adds debug flag to show errors and events on the dashboard - integration-debugger when dubug level is set to 3
    if ([CleverTap getDebugLevel] >= CleverTapLogDebug){
        header[@"debug"] = @YES;
    }
    
    @try {
        NSDictionary *arp = [self getARP];
        if (arp && [arp count] > 0) {
            header[@"arp"] = arp;
        }
    } @catch (NSException *ex) {
        CleverTapLogInternal(self.config.logLevel, @"%@: Failed to attach ARP to batch header", self);
    }
    
    @try {
        NSMutableDictionary *ref = [NSMutableDictionary new];
        if (self.sessionManager.source != nil) {
            ref[@"us"] = self.sessionManager.source;
        }
        if (self.sessionManager.medium != nil) {
            ref[@"um"] = self.sessionManager.medium;
        }
        if (self.sessionManager.campaign != nil) {
            ref[@"uc"] = self.sessionManager.campaign;
        }
        if ([ref count] > 0) {
            header[@"ref"] = ref;
        }
        
    } @catch (NSException *ex) {
        CleverTapLogInternal(self.config.logLevel, @"%@: Failed to attach ref to batch header", self);
    }
    
    @try {
        if (self.wzrkParams != nil && [self.wzrkParams count] > 0) {
            header[@"wzrk_ref"] = self.wzrkParams;
        }
        
    } @catch (NSException *ex) {
        CleverTapLogInternal(self.config.logLevel, @"%@: Failed to attach wzrk_ref to batch header", self);
    }
        
    header[@"fl"] = @([self isFreshAppLaunch]);
    
    @try {
        NSDictionary *additionalHeaders = [[self delegateManager] notifyAttachToHeaderDelegatesAndCollectKeyPathValues:queueType];
        for (NSString *keyPath in additionalHeaders) {
            if (![header valueForKeyPath:keyPath]) {
                [header setValue:additionalHeaders[keyPath] forKeyPath:keyPath];
            }
        }
    } @catch (NSException *exception) {
        CleverTapLogInternal(self.config.logLevel, @"%@: Failed to attach headers from delegates", self);
    }
    
    return header;
}

- (BOOL)isFreshAppLaunch {
    BOOL isInitialTimeRecorded = (initialAppEnteredForegroundTime > 0);
    BOOL result = isInitialTimeRecorded && !freshAppLaunchSent;
    freshAppLaunchSent = isInitialTimeRecorded;
    return result;
}

- (NSArray *)insertHeader:(NSDictionary *)header inBatch:(NSArray *)batch {
    if (batch == nil || header == nil) {
        return batch;
    }
    NSMutableArray *newBatch = [NSMutableArray arrayWithArray:batch];
    [newBatch insertObject:header atIndex:0];
    return newBatch;
}

- (NSDictionary *)generateAppFields {
    NSMutableDictionary *evtData = [NSMutableDictionary new];
    // Custom SDK versions go in first, so a name that matches a built-in key can't replace its value.
    // Copied under the lock, since setCustomSdkVersion:version: can run on another thread.
    NSDictionary *customSdkVersions;
    @synchronized ([CleverTap class]) {
        customSdkVersions = [auxiliarySdkVersions copy];
    }
    [customSdkVersions enumerateKeysAndObjectsUsingBlock:^(id  _Nonnull key, id  _Nonnull value, BOOL * _Nonnull stop) {
        [evtData setObject:value forKey:key];
    }];
    
    evtData[CLTAP_APP_VERSION] = self.deviceInfo.appVersion;
    
    evtData[@"Build"] = self.deviceInfo.appBuild;
    
    evtData[CLTAP_SDK_VERSION] = @([self.deviceInfo.sdkVersion integerValue]);
    
    if (self.deviceInfo.model) {
        evtData[@"Model"] = self.deviceInfo.model;
    }
    
    if (CLLocationCoordinate2DIsValid(self.userSetLocation)) {
        evtData[CLTAP_LATITUDE] = @(self.userSetLocation.latitude);
        evtData[CLTAP_LONGITUDE] = @(self.userSetLocation.longitude);
    }
    
    evtData[@"Make"] = self.deviceInfo.manufacturer;
    evtData[CLTAP_OS_VERSION] = self.deviceInfo.osVersion;
    
    if (self.deviceInfo.carrier && ![self.deviceInfo.carrier isEqualToString:@""]) {
        evtData[CLTAP_CARRIER] = self.deviceInfo.carrier;
    }
    
    evtData[@"useIP"] = @(self.enableNetworkInfoReporting);
    if (self.enableNetworkInfoReporting) {
        // Left out while unknown, as on Android. No placeholder values.
        NSString *radio = self.deviceInfo.radio;
        if (radio.length > 0) {
            evtData[CLTAP_NETWORK_TYPE] = radio;
        }
        if (self.deviceInfo.wifiKnown) {
            evtData[CLTAP_CONNECTED_TO_WIFI] = @(self.deviceInfo.wifi);
        }
        // Same keys as Android, left out while unknown.
        NSNumber *metered = self.deviceInfo.metered;
        if (metered != nil) {
            evtData[@"metered"] = metered;
        }
        NSNumber *lowData = self.deviceInfo.lowData;
        if (lowData != nil) {
            evtData[@"lowData"] = lowData;
        }
    }
    
    evtData[@"ifaA"] = @NO;
    if (self.deviceInfo.vendorIdentifier) {
        CTLoginInfoProvider *loginInfoProvider = [[CTLoginInfoProvider alloc]initWithDeviceInfo:self.deviceInfo config:self.config];
        NSString *ifvString = [loginInfoProvider deviceIsMultiUser] ?  [NSString stringWithFormat:@"%@%@", kMultiUserPrefix, @"ifv"] : @"ifv";
        if (ifvString) {
            evtData[ifvString] = self.deviceInfo.vendorIdentifier;
        }
    }
    
    if ([CTUIUtils runningInsideAppExtension]) {
        evtData[@"appex"] = @1;
    }
    
    evtData[@"OS"] = self.deviceInfo.osName;
    evtData[@"wdt"] = self.deviceInfo.deviceWidth;
    evtData[@"hgt"] = self.deviceInfo.deviceHeight;
    NSString *cc = self.deviceInfo.countryCode;
    if (cc != nil && ![cc isEqualToString:@""]) {
        evtData[@"cc"] = cc;
    }
    
    if (self.deviceInfo.library) {
        evtData[@"lib"] = self.deviceInfo.library;
    }
    
    if (_locale){
        evtData[@"locale"] = [_locale localeIdentifier];
    }else{
        evtData[@"locale"] = [self.deviceInfo.systemLocale localeIdentifier];
    }
    
#if CLEVERTAP_SSL_PINNING
    evtData[@"sslpin"] = @YES;
#endif
    
    NSString *proxyDomain = [self.config.proxyDomain stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (proxyDomain != nil && proxyDomain.length > 0) {
        evtData[@"proxyDomain"] = self.config.proxyDomain;
    }
    
    NSString *spikyProxyDomain = [self.config.spikyProxyDomain stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (spikyProxyDomain != nil && spikyProxyDomain.length > 0) {
        evtData[@"spikyProxyDomain"] = self.config.spikyProxyDomain;
    }
    
    if (self.config.wv_init) {
        evtData[@"wv_init"] = @(YES);
    }
    
    evtData[@"dt"] = self.deviceInfo.deviceType;
    evtData[@"lowPower"] = @(self.deviceInfo.lowPowerModeEnabled);
    
    NSNumber *thermalState = self.deviceInfo.thermalState;
    if (thermalState != nil) {
        evtData[@"thermal"] = thermalState;
    }
    
    // Set on foreground, nil until then.
    NSNumber *darkMode = self.deviceInfo.darkMode;
    if (darkMode != nil) {
        evtData[@"darkMode"] = darkMode;
    }
    NSString *textSize = self.deviceInfo.textSize;
    if (textSize != nil) {
        evtData[@"textSize"] = textSize;
    }
    NSNumber *reduceMotion = self.deviceInfo.reduceMotion;
    if (reduceMotion != nil) {
        evtData[@"reduceMotion"] = reduceMotion;
    }
    
    // Read async on foreground, nil until it completes.
    NSNumber *pushStatus = self.deviceInfo.pushStatus;
    if (pushStatus != nil) {
        evtData[@"pushStatus"] = pushStatus;
    }

    // Same keys as Android, left out while unknown.
    NSNumber *batteryLevelBand = self.deviceInfo.batteryLevelBand;
    if (batteryLevelBand != nil) {
        evtData[@"batt"] = batteryLevelBand;
    }
    NSNumber *charging = self.deviceInfo.charging;
    if (charging != nil) {
        evtData[@"chg"] = charging;
    }
    NSNumber *ramTier = self.deviceInfo.ramTier;
    if (ramTier != nil) {
        evtData[@"ram"] = ramTier;
    }
    NSNumber *cpuCount = self.deviceInfo.cpuCount;
    if (cpuCount != nil) {
        evtData[@"cpu"] = cpuCount;
    }
    NSNumber *boldText = self.deviceInfo.boldText;
    if (boldText != nil) {
        evtData[@"boldText"] = boldText;
    }

    return evtData;
}

- (id)convertDataToPrimitive:(id)event {
    @try {
        if ([event isKindOfClass:[NSArray class]]) {
            NSMutableArray *eventData = [[NSMutableArray alloc] init];
            for (id value in event) {
                id obj = value;
                obj = [self convertDataToPrimitive:obj];
                if (obj != nil) {
                    [eventData addObject:obj];
                }
            }
            return eventData;
        } else if ([event isKindOfClass:[NSDictionary class]]) {
            NSMutableDictionary *eventData = [[NSMutableDictionary alloc] init];
            for (id key in [event allKeys]) {
                id obj = [event objectForKey:key];
                if ([key isKindOfClass:[NSString class]]
                    && ([(NSString *) key isEqualToString:@"FBID"] || [(NSString *) key isEqualToString:@"GPID"])) {
                    if (obj != nil) {
                        eventData[key] = obj;
                    }
                } else {
                    obj = [self convertDataToPrimitive:obj];
                    if (obj != nil) {
                        eventData[key] = obj;
                    }
                }
            }
            return eventData;
        } else if ([event isKindOfClass:[NSString class]]) {
            // Try to convert it to a double first
            double forcedDoubleValue = [(NSString *) event doubleValue];
            if ([[@(forcedDoubleValue) stringValue] isEqualToString:(NSString *) event]) {
                return @(forcedDoubleValue);
            } else {
                int forcedIntValue = [(NSString *) event intValue];
                if ([[@(forcedIntValue) stringValue] isEqualToString:(NSString *) event]) {
                    return @(forcedIntValue);
                }
            }
            return event;
        } else if ([event isKindOfClass:[NSNumber class]]) {
            return event;
        } else {
            // Couldn't understand what it was
            return nil;
        }
    } @catch (NSException *exception) {
        // Ignore
    }
    return nil;
}


#pragma mark - Timestamp bookkeeping helpers

- (void)setLastRequestTimestamp:(double)ts {
    [CTPreferences putInt:ts forKey:[CTPreferences storageKeyWithSuffix:LAST_TS_KEY config: self.config]];
}

- (NSTimeInterval)getLastRequestTimeStamp {
    if (self.config.isDefaultInstance) {
        return [CTPreferences getIntForKey:[CTPreferences storageKeyWithSuffix:LAST_TS_KEY config:self.config] withResetValue:[CTPreferences getIntForKey:LAST_TS_KEY withResetValue:0]];
    } else {
        return [CTPreferences getIntForKey:[CTPreferences storageKeyWithSuffix:LAST_TS_KEY config:self.config] withResetValue:0];
    }
}

- (void)clearLastRequestTimestamp {
    [CTPreferences putInt:0 forKey:[CTPreferences storageKeyWithSuffix:LAST_TS_KEY config: self.config]];
}

- (void)setFirstRequestTimestampIfNeeded:(double)ts {
    NSTimeInterval firstRequestTS = [self getFirstRequestTimestamp];
    if (firstRequestTS > 0) return;
    [CTPreferences putInt:ts forKey:[CTPreferences storageKeyWithSuffix:FIRST_TS_KEY config: self.config]];
}

- (NSTimeInterval)getFirstRequestTimestamp {
    if (self.config.isDefaultInstance) {
        return [CTPreferences getIntForKey:[CTPreferences storageKeyWithSuffix:FIRST_TS_KEY config: self.config] withResetValue:[CTPreferences getIntForKey:FIRST_TS_KEY withResetValue:0]];
    } else {
        return [CTPreferences getIntForKey:[CTPreferences storageKeyWithSuffix:FIRST_TS_KEY config: self.config] withResetValue:0];
    }
}

- (void)clearFirstRequestTimestamp {
    [CTPreferences putInt:0 forKey:[CTPreferences storageKeyWithSuffix:FIRST_TS_KEY config: self.config]];
}

- (BOOL)isMuted {
    return [self.domainFactory isMuted];
}

- (void)unmute {
    CleverTapLogDebug(self.config.logLevel, @"%@: unmute called, clearing mute state", self);
    [self.domainFactory unmute];
}


#pragma mark - Lifecycle Handling

- (void)applicationDidBecomeActive:(NSNotification *)notification {
    [self _appEnteredForeground];
    
#if !CLEVERTAP_NO_INAPP_SUPPORT
    // Update push permission status everytime app is resumed.
    [self.pushPrimerManager checkAndUpdatePushPermissionStatusWithCompletion:^(CTPushPermissionStatus status) {
        self.pushPrimerManager.pushPermissionStatus = status;
    }];
#endif
}

- (void)applicationWillResignActive:(NSNotification *)notification {
    if ([self isMuted]) return;
    [self flushQueue];
}

- (void)applicationDidEnterBackground:(NSNotification *)notification {
    CleverTapLogInternal(self.config.logLevel, @"%@: applicationDidEnterBackground", self);
    [self _appEnteredBackground];
}

- (void)applicationWillEnterForeground:(NSNotificationCenter *)notification {
    [self.domainFactory runSerialAsyncEnsureHandshake:nil];
    // Fires before didBecomeActive, so a Settings change is more likely to reach App Launched.
    if (![CTUIUtils runningInsideAppExtension]) {
        [self.deviceInfo refreshPushStatus];
    }
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    UIApplication *application = [CTUIUtils getSharedApplication];
    UIBackgroundTaskIdentifier __block backgroundTask;
    
    void (^finishTaskHandler)(void) = ^(){
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [application endBackgroundTask:backgroundTask];
            backgroundTask = UIBackgroundTaskInvalid;
        });
    };
    // Start background task to make sure it runs when the app is in background.
    backgroundTask = [application beginBackgroundTaskWithExpirationHandler:finishTaskHandler];
    
    @try {
        [self.dispatchQueueManager runSerialAsync:^{
            if (![self isMuted]) {
                [self persistOrClearQueues];
            }
            finishTaskHandler();
        }];
    }
    @catch (NSException *exception) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Exception caught: %@", self, [exception reason]);
        finishTaskHandler();
    }
}

- (void)_appEnteredForegroundWithLaunchingOptions:(NSDictionary *)launchOptions {
    CleverTapLogInternal(self.config.logLevel, @"%@: appEnteredForeground with options: %@", self, launchOptions);
    if ([CTUIUtils runningInsideAppExtension]) return;
    [self _appEnteredForeground];
    
#if !defined(CLEVERTAP_TVOS)
    // check for a launching push and handle
    if (isAutoIntegrated) {
        if (@available(iOS 10.0, *)) {
            Class ncdCls = [[UNUserNotificationCenter currentNotificationCenter].delegate class];
            if ([UNUserNotificationCenter class] && ncdCls) {
                CleverTapLogDebug(self.config.logLevel, @"%@: CleverTap autoIntegration enabled in iOS10+ with a UNUserNotificationCenterDelegate, not manually checking for push notification at launch", self);
                return;
            }
        }
    }
    if (launchOptions && launchOptions[UIApplicationLaunchOptionsRemoteNotificationKey]) {
        NSDictionary *notification = launchOptions[UIApplicationLaunchOptionsRemoteNotificationKey];
        CleverTapLogDebug(self.config.logLevel, @"%@: found push notification at launch: %@", self, notification);
        if ([self.deviceInfo.library isEqualToString:@"Leanplum"]) {
            CleverTapLogDebug(self.config.logLevel, @"%@: Leanplum will handle the notification: %@", self, notification);
        } else {
            [self _handlePushNotification:notification];
        }
    }
#endif
}

- (void)_appEnteredForeground {
    if ([CTUIUtils runningInsideAppExtension]) return;
    
    [self.deviceInfo refreshDisplaySettings];
    [self.deviceInfo refreshPushStatus];
    
    // Check application state
    UIApplication *application = [CTUIUtils getSharedApplication];
    BOOL isActuallyInForeground = (application.applicationState == UIApplicationStateActive);
    [self.sessionManager updateSessionStateOnLaunch];
    
    // Only record app launched if app is transitioning to foreground and app is active
    if (!self.isAppForeground && isActuallyInForeground) {
        [self recordAppLaunched:@"appEnteredForeground"];
        [self scheduleQueueFlush];
        CleverTapLogInternal(self.config.logLevel, @"%@: app is in foreground", self);
    }

    // Set flag based on actual state
    self.isAppForeground = isActuallyInForeground;

#if !CLEVERTAP_NO_INAPP_SUPPORT
    if (isActuallyInForeground && !_config.analyticsOnly && ![CTUIUtils runningInsideAppExtension]) {
        [self.inAppFCManager checkUpdateDailyLimits];
        // Show inapps that were not shown because of the app being in the background
        [self.inAppDisplayManager _showInAppNotificationIfAny];
    }
#endif
}

- (void)_appEnteredBackground {
    self.isAppForeground = NO;
    
#if !CLEVERTAP_NO_INAPP_SUPPORT
    // Update push status as CTPushNotKnown as it is again updated when app is resumed.
    self.pushPrimerManager.pushPermissionStatus = CTPushNotKnown;
#endif
    
    UIApplication *application = [CTUIUtils getSharedApplication];
    UIBackgroundTaskIdentifier __block backgroundTask;
    
    void (^finishTaskHandler)(void) = ^(){
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [application endBackgroundTask:backgroundTask];
            backgroundTask = UIBackgroundTaskInvalid;
        });
    };
    // Start background task to make sure it runs when the app is in background.
    backgroundTask = [application beginBackgroundTaskWithExpirationHandler:finishTaskHandler];
    
    @try {
        [self.dispatchQueueManager runSerialAsync:^{
            if (![self isMuted]) {
                [self persistOrClearQueues];
            }
            [self.sessionManager updateSessionTime:(long) [[NSDate date] timeIntervalSince1970]];
            finishTaskHandler();
        }];
    }
    @catch (NSException *exception) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Exception caught: %@", self, [exception reason]);
        finishTaskHandler();
    }
}

- (void)recordAppLaunched:(NSString *)caller {
    
    if ([CTUIUtils runningInsideAppExtension]) return;
    
    if (self.sessionManager.appLaunchProcessed) {
        CleverTapLogInternal(self.config.logLevel, @"%@: App Launched already processed", self);
        return;
    }
    
    self.sessionManager.appLaunchProcessed = YES;
    
    if (self.config.disableAppLaunchedEvent) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Dropping App Launched event - reporting disabled in instance configuration", self);
        return;
    }
    
    CleverTapLogInternal(self.config.logLevel, @"%@: recording App Launched event from: %@", self, caller);
    
    NSMutableDictionary *event = [[NSMutableDictionary alloc] init];
    event[CLTAP_EVENT_NAME] = CLTAP_APP_LAUNCHED_EVENT;
    event[CLTAP_EVENT_DATA] = [self generateAppFields];
    
    if (self.lastUTMFields) {
        [event addEntriesFromDictionary:self.lastUTMFields];
    }
    [self queueEvent:event withType:CleverTapEventTypeRaised];
}

- (void)recordPageEventWithExtras:(NSDictionary *)extras {
    NSMutableDictionary *jsonObject = [[NSMutableDictionary alloc] init];
    @try {
        // Add the extras
        if (extras != nil && ((int) [extras count]) > 0) {
            for (NSString *key in [extras allKeys]) {
                @try {
                    jsonObject[key] = extras[key];
                } @catch (NSException *ignore) {
                    // no-op
                }
            }
        }
        [self queueEvent:jsonObject withType:CleverTapEventTypePage];
    } @catch (NSException *e) {
        //no-op
        CleverTapLogInternal(self.config.logLevel, @"%@: error recording page event: %@", self, e.debugDescription);
    }
}

- (void)pushInitialEventsIfNeeded {
    if (!self.initialEventsPushed) {
        self.initialEventsPushed = YES;
        [self pushInitialEvents];
    }
}

- (void)pushInitialEvents {
    if ([CTUIUtils runningInsideAppExtension]) return;
    NSDate *d = [NSDate date];
    NSDateFormatter *dateFormatter = [[NSDateFormatter alloc] init];
    [dateFormatter setDateFormat:@"d"];
    
    if ([CTPreferences getIntForKey:[CTPreferences storageKeyWithSuffix:CLTAP_PREFS_LAST_DAILY_PUSHED_EVENTS_DATE config: self.config] withResetValue:0] != [[dateFormatter stringFromDate:d] intValue]) {
        CleverTapLogInternal(self.config.logLevel, @"%@: queuing daily events", self);
        [self _pushBaseProfile];
        if (!self.pushedAPNSId) {
            [self pushDeviceTokenWithAction:CleverTapPushTokenRegister];
        } else {
            CleverTapLogInternal(self.config.logLevel, @"%@: Skipped push of the APNS ID, already sent.", self);
        }
    }
    [CTPreferences putInt:[[dateFormatter stringFromDate:d] intValue] forKey:[CTPreferences storageKeyWithSuffix:CLTAP_PREFS_LAST_DAILY_PUSHED_EVENTS_DATE config: self.config]];
}


#pragma mark - Notifications Private

- (void)pushDeviceTokenWithAction:(CleverTapPushTokenRegistrationAction)action {
    if ([CTUIUtils runningInsideAppExtension]) return;
    NSString *token = [self getStoredDeviceToken];
    if (token != nil && ![token isEqualToString:@""])
        [self pushDeviceToken:token forRegisterAction:action];
}

- (void)pushDeviceToken:(NSString *)deviceToken forRegisterAction:(CleverTapPushTokenRegistrationAction)action {
    if ([CTUIUtils runningInsideAppExtension]) return;
    if (deviceToken == nil) return;
    NSMutableDictionary *event = [[NSMutableDictionary alloc] init];
    NSMutableDictionary *pushDetails = [[NSMutableDictionary alloc] init];
    pushDetails[@"action"] = (action == CleverTapPushTokenRegister ? @"register" : @"unregister");
    pushDetails[@"id"] = deviceToken;
    pushDetails[@"type"] = @"apns";
    event[@"data"] = pushDetails;
    [self queueEvent:event withType:CleverTapEventTypeData];
    self.pushedAPNSId = (action == CleverTapPushTokenRegister);
}

- (void)storeDeviceToken:(NSString *)deviceToken {
    CleverTapLogInternal(self.config.logLevel, @"%@: Saving APNS token for app version %@", self, self.deviceInfo.appVersion);
    [CTPreferences putString:deviceToken forKey:CLTAP_APNS_PROPERTY_DEVICE_TOKEN];
}

- (NSString *)getStoredDeviceToken {
    NSString *deviceToken = [CTPreferences getStringForKey:CLTAP_APNS_PROPERTY_DEVICE_TOKEN withResetValue:@""];
    if (!deviceToken || [deviceToken isEqualToString:@""]) {
        CleverTapLogInternal(self.config.logLevel, @"%@: APNS Push Token not found", self);
        return @"";
    }
    return deviceToken;
}
// MARK: - Live Activities (iOS only; excluded from tvOS)
#if !TARGET_OS_TV
- (void)pushLiveActivityData:(NSDictionary *)data {
    if ([CTUIUtils runningInsideAppExtension]) {
        CleverTapLogInfo(self.config.logLevel, @"%@: Live Activity token data ignored - it was sent from inside an app extension. Call from the main app.", self);
        return;
    }
    if (!data || data.count == 0) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Live Activity token data is empty; nothing was sent to the server", self);
        return;
    }
    NSMutableDictionary *event = [[NSMutableDictionary alloc] init];
    event[@"data"] = data;
    [self queueEvent:event withType:CleverTapEventTypeData];
}

// Hard multi-instance guard for Live Activity analytics events.
//
// Unlike push (which arrives at a static entry point and is ROUTED by wzrk_acct_id),
// Live Activity impression/click/lifecycle events are client-side API calls made on a
// specific CleverTap instance. The caller is responsible for calling on the instance that
// owns the activity. If the wzrk carries a wzrk_acct_id that does NOT match this instance's
// account, we DROP the event to prevent cross-account attribution leakage.
// A missing/empty wzrk_acct_id imposes no constraint (proceeds).
- (BOOL)ct_liveActivityWzrkTargetsThisInstance:(NSDictionary *)wzrk {
    id rawAcctId = wzrk[CLTAP_WZRK_ACCT_ID];
    NSString *acctId = [rawAcctId isKindOfClass:[NSString class]] ? rawAcctId : nil;
    if (acctId.length == 0) return YES;
    if ([acctId isEqualToString:self.config.accountId]) return YES;
    CleverTapLogInternal(self.config.logLevel, @"%@: Live Activity event dropped — wzrk_acct_id '%@' does not match this instance's account '%@'. Record the event on the instance that owns the activity.", self, acctId, self.config.accountId);
    return NO;
}

- (void)pushLiveActivityEventNamed:(NSString *)eventName data:(NSDictionary *)data {
    if ([CTUIUtils runningInsideAppExtension]) {
        CleverTapLogInfo(self.config.logLevel, @"%@: Live Activity event ignored - it was recorded from inside an app extension. Call from the main app.", self);
        return;
    }
    if (eventName.length == 0) return;
    if (![self ct_liveActivityWzrkTargetsThisInstance:data]) return;
    NSMutableDictionary *event = [[NSMutableDictionary alloc] init];
    event[CLTAP_EVENT_NAME] = eventName;
    event[CLTAP_EVENT_DATA] = data ?: @{};
    [self queueEvent:event withType:CleverTapEventTypeNotificationViewed];
}

// Live Activity impression — identical shape/queue to a push "Notification Viewed" event.
- (void)pushLiveActivityViewedEventWithData:(NSDictionary *)wzrk {
    if ([CTUIUtils runningInsideAppExtension]) {
        CleverTapLogInfo(self.config.logLevel, @"%@: Live Activity impression ignored - it was recorded from inside an app extension. Call from the main app.", self);
        return;
    }
    if (![self ct_liveActivityWzrkTargetsThisInstance:wzrk]) return;
    NSMutableDictionary *event = [[NSMutableDictionary alloc] init];
    event[CLTAP_EVENT_NAME] = CLTAP_NOTIFICATION_VIEWED_EVENT_NAME;
    event[CLTAP_EVENT_DATA] = wzrk ?: @{};
    [self queueEvent:event withType:CleverTapEventTypeNotificationViewed];
}

// Live Activity click — identical shape/queue to a push "Notification Clicked" event.
- (void)pushLiveActivityClickedEventWithData:(NSDictionary *)wzrk {
    if ([CTUIUtils runningInsideAppExtension]) {
        CleverTapLogInfo(self.config.logLevel, @"%@: Live Activity click ignored - it was recorded from inside an app extension. Call from the main app.", self);
        return;
    }
    if (![self ct_liveActivityWzrkTargetsThisInstance:wzrk]) return;
    NSMutableDictionary *event = [[NSMutableDictionary alloc] init];
    event[CLTAP_EVENT_NAME] = CLTAP_NOTIFICATION_CLICKED_EVENT_NAME;
    event[CLTAP_EVENT_DATA] = wzrk ?: @{};
    self.wzrkParams = [wzrk copy];
    [self queueEvent:event withType:CleverTapEventTypeRaised];
}

- (void)addLiveActivitySwitchUserDelegate:(id<CTSwitchUserDelegate>)delegate {
    if (!delegate) return;
    [self.delegateManager addSwitchUserDelegate:delegate];
}
#endif // !TARGET_OS_TV — Live Activities

- (void)_handlePushNotification:(id)object {
    [self _handlePushNotification:object openDeepLinksInForeground:NO];
}

- (void)_handlePushNotification:(id)object openDeepLinksInForeground:(BOOL)openInForeground {
    if ([CTUIUtils runningInsideAppExtension]) return;
    
    if (!object) return;
    
#if !defined(CLEVERTAP_TVOS)
    NSDictionary *notification = [self getNotificationDictionary:object];
    
    if (!notification || [notification count] <= 0) return;
    
    // make sure its our notification before processing
    
    BOOL shouldHandlePush = [self _isCTPushNotification:notification];
    if (!shouldHandlePush) {
        CleverTapLogDebug(self.config.logLevel, @"%@: push notification not from CleverTap, not processing: %@", self, notification);
        return;
    }
    shouldHandlePush = !self.config.analyticsOnly;
    if (!shouldHandlePush) {
        CleverTapLogInternal(self.config.logLevel, @"%@: instance is analyticsOnly, not processing push notification %@", self, notification);
        return;
    }
    
    // this is push generated for this instance of the SDK
    NSString *accountId = (NSString *) notification[@"wzrk_acct_id"];
    // if there is no accountId then only process if its the default instance
    shouldHandlePush = accountId ? [accountId isEqualToString:self.config.accountId]: self.config.isDefaultInstance;
    if (!shouldHandlePush) {
        CleverTapLogInternal(self.config.logLevel, @"%@: push notification not targeted as this instance, not processing %@", self, notification);
        return;
    }
    
    CleverTapLogDebug(self.config.logLevel, @"%@: handling push notification: %@", self, notification);
    
    // check to see whether the push includes a test in-app notification, test inbox message or test display unit, if so don't process further
    if ([self _checkAndHandleTestPushPayload:notification]) return;

    // notify application with push notification custom extras
    [self _notifyPushNotificationTapped:notification];
    
    dispatch_async(dispatch_get_main_queue(), ^{
        // determine application state
        UIApplication *application = [CTUIUtils getSharedApplication];
        if (application != nil) {
            BOOL inForeground = !(application.applicationState == UIApplicationStateInactive || application.applicationState == UIApplicationStateBackground);
            
            // should we open a deep link ?
            // if the app is in foreground and force flag is off, then don't fire any deep link
            if (self.urlDelegate && [self.urlDelegate respondsToSelector: @selector(shouldHandleCleverTapURL: forChannel:)]) {
                NSURL *url = [self urlForNotification: notification];
                if (url && [self.urlDelegate shouldHandleCleverTapURL: url forChannel: CleverTapPushNotification]) {
                    [self _checkAndFireDeepLinkForNotification: notification];
                }
            } else if (inForeground && !openInForeground) {
                CleverTapLogDebug(self.config.logLevel, @"%@: app in foreground and openInForeground flag is FALSE, will not process any deep link for notification: %@", self, notification);
            } else {
                [self _checkAndFireDeepLinkForNotification:notification];
            }
            
            [self.dispatchQueueManager runSerialAsync:^{
                [CTEventBuilder buildPushNotificationEvent:YES forNotification:notification completionHandler:^(NSDictionary *event, NSArray<CTValidationResult*>*errors) {
                    if (event) {
                        self.wzrkParams = [event[CLTAP_EVENT_DATA] copy];
                        [self queueEvent:event withType:CleverTapEventTypeRaised];
                    };
                    if (errors) {
                        [self.validationResultStack pushValidationResults:errors];
                    }
                }];
            }];
        }
    });
#endif
}

#if !defined(CLEVERTAP_TVOS)
- (BOOL)_checkAndHandleTestPushPayload:(NSDictionary *)notification {
    if (notification[@"wzrk_inapp"] || notification[@"wzrk_inbox"] || notification[@"wzrk_adunit"] || notification[@"wzrk_inapp_s3_url"] || notification[CLTAP_INAPP_PREVIEW_TYPE]) {
        // remove unknown json attributes
        NSMutableDictionary *testPayload = [NSMutableDictionary new];
        for (NSString *key in [notification allKeys]) {
            if ([CTUtils doesString:key startWith:CLTAP_NOTIFICATION_TAG] || [CTUtils doesString:key startWith:CLTAP_NOTIFICATION_TAG_SECONDARY]) {
                testPayload[key] = notification[key];
            }
        }
#if !CLEVERTAP_NO_INAPP_SUPPORT
        if ([self.inAppDisplayManager didHandleInAppTestFromPushNotificaton:testPayload]) {
            return YES;
        }
#endif
#if !CLEVERTAP_NO_INBOX_SUPPORT
        if ([self didHandleInboxMessageTestFromPushNotificaton:testPayload]) {
            return YES;
        }
#endif
        if ([self didHandleDisplayUnitTestFromPushNotificaton:testPayload]) {
            return YES;
        } else {
            CleverTapLogDebug(self.config.logLevel, @"%@: unable to handle test payload in the push notification: %@", self, notification);
            return NO;
        }
    }
    return NO;
}
#endif

- (void)_notifyPushNotificationTapped:(NSDictionary *)notification {
    if (self.pushNotificationDelegate && [self.pushNotificationDelegate respondsToSelector:@selector(pushNotificationTappedWithCustomExtras:)]) {
        NSMutableDictionary *mutableNotification = [NSMutableDictionary dictionaryWithDictionary:notification];
        [mutableNotification removeObjectForKey:@"aps"];
        [self.pushNotificationDelegate pushNotificationTappedWithCustomExtras:mutableNotification];
    }
}

- (NSURL*)urlForNotification:(NSDictionary *)notification {
    NSString *dl = (NSString *) notification[@"wzrk_dl"];
    if (dl) {
        return [NSURL URLWithString:dl];
    }
    return nil;
}

- (void)_checkAndFireDeepLinkForNotification:(NSDictionary *)notification {
    UIApplication *application = [CTUIUtils getSharedApplication];
    if (application != nil) {
        @try {
            __block NSURL *dlURL = [self urlForNotification: notification];
            if (dlURL) {
                [CTUtils runSyncMainQueue:^{
                    CleverTapLogDebug(self.config.logLevel, @"%@: Firing deep link: %@", self, dlURL.absoluteString);
                    if (@available(iOS 10.0, *)) {
                        if ([application respondsToSelector:@selector(openURL:options:completionHandler:)]) {
                            NSMethodSignature *signature = [UIApplication
                                                            instanceMethodSignatureForSelector:@selector(openURL:options:completionHandler:)];
                            NSInvocation *invocation = [NSInvocation
                                                        invocationWithMethodSignature:signature];
                            [invocation setTarget:application];
                            [invocation setSelector:@selector(openURL:options:completionHandler:)];
                            NSDictionary *options = @{};
                            id completionHandler = nil;
                            [invocation setArgument:&dlURL atIndex:2];
                            [invocation setArgument:&options atIndex:3];
                            [invocation setArgument:&completionHandler atIndex:4];
                            [invocation invoke];
                        } else {
                            if ([application respondsToSelector:@selector(openURL:)]) {
                                [application performSelector:@selector(openURL:) withObject:dlURL];
                            }
                        }
                    } else {
                        if ([application respondsToSelector:@selector(openURL:)]) {
                            [application performSelector:@selector(openURL:) withObject:dlURL];
                        }
                    }
                }];
                
            }
        }
        @catch (NSException *exception) {
            CleverTapLogDebug(self.config.logLevel, @"%@: Unable to fire deep link: %@", self, [exception reason]);
        }
    }
}

- (void)_pushDeepLink:(NSString *)uri withSourceApp:(NSString *)sourceApp andInstall:(BOOL)install {
    if (uri == nil)
        return;
    if (!sourceApp) sourceApp = uri;
    NSDictionary *referrer = [CTUriHelper getUrchinFromUri:uri withSourceApp:sourceApp];
    if ([referrer count] == 0) {
        return;
    }
    [self.sessionManager setSource:referrer[@"us"]];
    [self.sessionManager setMedium:referrer[@"um"]];
    [self.sessionManager setCampaign:referrer[@"uc"]];
    [referrer setValue:@(install) forKey:@"install"];
    self.lastUTMFields = [[NSMutableDictionary alloc] initWithDictionary:referrer];
    [self recordPageEventWithExtras:self.lastUTMFields];
}

- (void)_pushDeepLink:(NSString *)uri withSourceApp:(NSString *)sourceApp {
    [self _pushDeepLink:uri withSourceApp:sourceApp andInstall:false];
}

- (BOOL)_isCTPushNotification:(NSDictionary *)notification {
    BOOL isOurs = NO;
    @try {
        for (NSString *key in [notification allKeys]) {
            if (([CTUtils doesString:key startWith:CLTAP_NOTIFICATION_TAG] || [CTUtils doesString:key startWith:CLTAP_NOTIFICATION_TAG_SECONDARY])) {
                isOurs = YES;
                break;
            }
        }
    } @catch (NSException *e) {
        // no-op
    }
    
    return isOurs;
}

#if !(TARGET_OS_TV)
/// Get notification dictionary object from id object to normalize the notification data
/// @param object notification, data or notification userInfo dictionary
- (NSDictionary *)getNotificationDictionary:(id)object {
    NSDictionary *notification;
    
    if (@available(iOS 10.0, tvOS 10.0, *)) {
        if ([object isKindOfClass:[UNNotification class]]) {
            notification = ((UNNotification *) object).request.content.userInfo;
        } else if ([object isKindOfClass:[NSDictionary class]]) {
            notification = object;
        }
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    else if ([object isKindOfClass:[UILocalNotification class]]) {
        notification = [((UILocalNotification *) object) userInfo];
    }
#pragma clang diagnostic pop
    else if ([object isKindOfClass:[NSDictionary class]]) {
        notification = object;
    }
    return notification;
}
#endif

- (void)fetchInAppPreviewContent:(NSString* _Nullable)url onSuccess:(void(^ _Nonnull)(NSDictionary* _Nullable inappJSON))completion {
    if (!url) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Inapp preview URL is nil", self);
        completion(nil);
        return;
    }
    
    CTRequest *ctRequest = [CTRequestFactory previewRequestWithConfig:self.config url:url];
    [ctRequest onResponse:^(NSData * _Nullable data, NSURLResponse * _Nullable response) {
        if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
            NSHTTPURLResponse *httpResponse = (NSHTTPURLResponse *)response;
            if (httpResponse.statusCode == 200 && data) {
                NSError *jsonError = nil;
                NSDictionary *inAppJson = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:&jsonError];
                if (jsonError) {
                    CleverTapLogDebug(self.config.logLevel, @"%@: Failed to parse inapp preview JSON: %@", self, jsonError.localizedDescription);
                    completion(nil);
                } else {
                    completion(inAppJson);
                }
            }
            else  {
                CleverTapLogDebug(self.config.logLevel, @"%@: Could not fetch inapp preview content with status code: %li", self, httpResponse.statusCode);
                completion(nil);
            }
        }
        else {
            completion(nil);
        }
    }];
    [ctRequest onError:^(NSError * _Nullable error) {
        if (error) {
            CleverTapLogDebug(self.config.logLevel, @"%@: Could not fetch inapp preview content with error: %@", self, error.localizedDescription);
            completion(nil);
        }
    }];
    [self.requestSender send:ctRequest];
}

#pragma mark - InApp Notifications

#pragma mark Public Method
#if !CLEVERTAP_NO_INAPP_SUPPORT
- (void)showInAppNotificationIfAny {
    [self.inAppDisplayManager _showInAppNotificationIfAny];
}

- (void)suspendInAppNotifications {
    [self.inAppDisplayManager _suspendInAppNotifications];
}

- (void)discardInAppNotifications {
    [self.inAppDisplayManager _discardInAppNotifications:NO];
}

- (void)resumeInAppNotifications {
    [self.inAppDisplayManager _resumeInAppNotifications];
    [self.inAppDisplayManager _showInAppNotificationIfAny];
}

- (void)clearInAppResources:(BOOL)expiredOnly {
    [self.fileDownloader clearFileAssets:expiredOnly];
}

- (void)discardInAppNotifications:(BOOL)dismissInAppIfVisible {
    [self.inAppDisplayManager _discardInAppNotifications:dismissInAppIfVisible];
}

- (void)dismissPipInApp {
    [self.inAppDisplayManager _dismissPipInApp];
}

+ (void)registerCustomInAppTemplates:(id<CTTemplateProducer> _Nonnull)producer {
    [CTCustomTemplatesManager registerTemplateProducer:producer];
}

- (CTTemplateContext * _Nullable)activeContextForTemplate:(NSString * _Nonnull)templateName {
    return [[self customTemplatesManager] activeContextForTemplate:templateName];
}

#endif

#pragma mark Private Method

- (void)recordInAppNotificationStateEvent:(BOOL)clicked
                          forNotification:(CTInAppNotification *)notification andQueryParameters:(NSDictionary *)params {
    [self.dispatchQueueManager runSerialAsync:^{
        [CTEventBuilder buildInAppNotificationStateEvent:clicked forNotification:notification andQueryParameters:params completionHandler:^(NSDictionary *event, NSArray<CTValidationResult*>*errors) {
            if (event) {
                if (clicked) {
                    self.wzrkParams = [event[CLTAP_EVENT_DATA] copy];
                }
                [self queueEvent:event withType:CleverTapEventTypeRaised];
            };
            if (errors) {
                [self.validationResultStack pushValidationResults:errors];
            }
        }];
    }];
}

#if !CLEVERTAP_NO_INAPP_SUPPORT
- (void)recordInAppNotificationMediaError:(CTValidationResult *)error
                          forNotification:(CTInAppNotification *)notification {
    // A media (image/video) load failure must NOT raise a Notification Viewed/Clicked
    // event. Push the error so it is reported as wzrk_error on the next event that is
    // queued, matching how device/validation errors are already surfaced.
    [self.dispatchQueueManager runSerialAsync:^{
        CleverTapLogInternal(self.config.logLevel, @"%@: InApp media load error for campaign %@ queued as wzrk_error (code %d)", self, notification.campaignId, error.errorCode);
        [self.validationResultStack pushValidationResult:error];
    }];
}
#endif

- (void)openURL:(NSURL *)ctaURL forModule:(NSString *)module {
    UIApplication *sharedApplication = [CTUIUtils getSharedApplication];
    if (sharedApplication == nil) {
        return;
    }
    CleverTapLogDebug(self.config.logLevel, @"%@: %@: firing deep link: %@", module, self, ctaURL);
    id dlURL;
    if (@available(iOS 10.0, *)) {
        if ([sharedApplication respondsToSelector:@selector(openURL:options:completionHandler:)]) {
            NSMethodSignature *signature = [UIApplication
                                            instanceMethodSignatureForSelector:@selector(openURL:options:completionHandler:)];
            NSInvocation *invocation = [NSInvocation
                                        invocationWithMethodSignature:signature];
            [invocation setTarget:sharedApplication];
            [invocation setSelector:@selector(openURL:options:completionHandler:)];
            NSDictionary *options = @{};
            id completionHandler = nil;
            dlURL = ctaURL;
            [invocation setArgument:&dlURL atIndex:2];
            [invocation setArgument:&options atIndex:3];
            [invocation setArgument:&completionHandler atIndex:4];
            [invocation invoke];
        } else {
            if ([sharedApplication respondsToSelector:@selector(openURL:)]) {
                [sharedApplication performSelector:@selector(openURL:) withObject:ctaURL];
            }
        }
    } else {
        if ([sharedApplication respondsToSelector:@selector(openURL:)]) {
            [sharedApplication performSelector:@selector(openURL:) withObject:ctaURL];
        }
    }
}

# pragma mark - Event Helpers

- (NSMutableDictionary *)getErrorObject:(CTValidationResult *)vr {
    NSMutableDictionary *error = [[NSMutableDictionary alloc] init];
    @try {
        error[@"c"] = @([vr errorCode]);
        error[@"d"] = [vr errorDesc];
    } @catch (NSException *e) {
        // Won't reach here
    }
    return error;
}

- (void)recordDeviceErrors {
    for (CTValidationResult *error in self.deviceInfo.validationErrors) {
        [self.validationResultStack pushValidationResult:error];
    }
}


# pragma mark - Additional Request Parameters(ARP) and I/J handling

/**
 * Process additional request parameters (if available) in the response.
 * These parameters are then sent back with the next request as HTTP GET parameters.
 *
 * only used in [self endpoint]
 */

- (void)processAdditionalRequestParameters:(NSDictionary *)response {
    if (!response) return;
    
    NSNumber *i = response[@"_i"];
    if (i != nil) {
        [self saveI:i];
    }
    
    NSNumber *j = response[@"_j"];
    if (j != nil) {
        [self saveJ:j];
    }
    
    NSDictionary *arp = response[@"arp"];
    if (!arp || [arp count] < 1) return;
    
    [self updateARP:arp];
}

- (void)processDiscardedEventsRequest:(NSDictionary *)arp {
    if (!arp) return;
    
    if (!arp[CLTAP_DISCARDED_EVENT_JSON_KEY]) {
        CleverTapLogInternal(self.config.logLevel, @"%@: ARP doesn't contain the Discarded Events key.", self);
        return;
    }
    
    if (![arp[CLTAP_DISCARDED_EVENT_JSON_KEY] isKindOfClass:[NSArray class]]) {
        CleverTapLogInternal(self.config.logLevel, @"%@: Error parsing discarded events: %@", self, arp);
        return;
    }
    
    @try {
        // make sure event names are strings
        NSArray *rawDiscardedEvents = arp[CLTAP_DISCARDED_EVENT_JSON_KEY];
        NSMutableSet<NSString *> *discardedEvents = [NSMutableSet set];
        for (id event in rawDiscardedEvents) {
            if ([event isKindOfClass:[NSString class]]) {
                [discardedEvents addObject:event];
            } else if ([event isKindOfClass:[NSNumber class]]) {
                [discardedEvents addObject:[(NSNumber *)event stringValue]];
            } else {
                CleverTapLogInternal(self.config.logLevel, @"%@: Error parsing discarded events list: %@", self, rawDiscardedEvents);
                return;
            }
        }
        [self.validationConfig setDiscardedEventNames:discardedEvents];
    } @catch (NSException *e) {
        CleverTapLogInternal(self.config.logLevel, @"%@: Error parsing discarded events list: %@", self, e.debugDescription);
    }
}

- (NSString *)arpKey {
    NSString *accountId = self.config.accountId;
    NSString *guid = self.deviceInfo.deviceId;
    if (accountId == nil || guid == nil) {
        return nil;
    }
    return [NSString stringWithFormat:@"arp:%@:%@", accountId, guid];
}

- (NSDictionary *)getARP {
    [self migrateARPKeysForLocalStorage];
    NSString *key = [self arpKey];
    if (!key) return nil;
    NSDictionary *arp = [CTPreferences getObjectForKey:key];
    // older SDK versions cached discarded events here, drop them once so they
    // are never sent back to the server
    if (arp[CLTAP_DISCARDED_EVENT_JSON_KEY]) {
        NSMutableDictionary *cleaned = [arp mutableCopy];
        [cleaned removeObjectForKey:CLTAP_DISCARDED_EVENT_JSON_KEY];
        arp = cleaned;
        [self saveARP:arp];
    }
    CleverTapLogInternal(self.config.logLevel, @"%@: Getting ARP: %@ for key: %@", self, arp, key);
    return arp;
}

- (void)saveARP:(NSDictionary *)arp {
    NSString *key = [self arpKey];
    if (!key) return;
    CleverTapLogInternal(self.config.logLevel, @"%@: Saving ARP: %@ for key: %@", self, arp, key);
    [CTPreferences putObject:arp forKey:key];
}

- (void)updateARP:(NSDictionary *)arp {
    // keep discarded events in memory for the current session
    [self processDiscardedEventsRequest:arp];

    NSMutableDictionary *update;
    NSDictionary *staleARP = [self getARP];
    if (staleARP) {
        update = [staleARP mutableCopy];
    } else {
        update = [[NSMutableDictionary alloc] init];
    }
    [update addEntriesFromDictionary:arp];
    // removing discarded events so they dont get cached to UserDefaults
    [update removeObjectForKey:CLTAP_DISCARDED_EVENT_JSON_KEY];

    // Remove any keys that have the value -1
    NSArray *keys = [update allKeys];
    for (NSUInteger i = 0; i < [keys count]; i++) {
        id value = update[keys[i]];
        if ([value isKindOfClass:[NSNumber class]] && ((NSNumber *) value).intValue == -1) {
            [update removeObjectForKey:keys[i]];
            CleverTapLogInternal(self.config.logLevel, @"%@: Purged key %@ from future additional request parameters", self, keys[i]);
        }
    }
    [self saveARP:update];
    [self.productConfig updateProductConfigWithOptions:[self _setProductConfig:arp]];
}

- (void)migrateARPKeysForLocalStorage {
    //Fetch latest key which is updated in the new method we are using the old key structure below
    NSString *accountId = self.config.accountId;
    if (accountId == nil) {
        return;
    }
    NSString *key = [NSString stringWithFormat:@"arp:%@", accountId];
    NSDictionary *arp = [CTPreferences getObjectForKey:key];
    
    //Set ARP value in new key and delete the value for old key
    if (arp != nil) {
        [self saveARP:arp];
        [CTPreferences removeObjectForKey:key];
    }
}

- (long)getI {
    return [CTPreferences getIntForKey:[CTPreferences storageKeyWithSuffix:kI_KEY config: self.config] withResetValue:0];
}

- (void)saveI:(NSNumber *)i {
    [CTPreferences putInt:[i longValue] forKey:[CTPreferences storageKeyWithSuffix:kI_KEY config: self.config]];
}

- (void)clearI {
    [CTPreferences removeObjectForKey:[CTPreferences storageKeyWithSuffix:kI_KEY config: self.config]];
}

- (long)getJ {
    return [CTPreferences getIntForKey:[CTPreferences storageKeyWithSuffix:kJ_KEY config: self.config] withResetValue:0];
}

- (void)saveJ:(NSNumber *)j {
    [CTPreferences putInt:[j longValue] forKey:[CTPreferences storageKeyWithSuffix:kJ_KEY config: self.config]];
}

- (void)clearJ {
    [CTPreferences removeObjectForKey:[CTPreferences storageKeyWithSuffix:kJ_KEY config: self.config]];
}

- (void)clearUserContext {
    [self clearI];
    [self clearJ];
    [self clearLastRequestTimestamp];
    [self clearFirstRequestTimestamp];
}

#pragma mark - Queues/Persistence/Dispatch Handling

- (BOOL)shouldDeferProcessingEvent: (NSDictionary *)event withType:(CleverTapEventType)type {
    
    if (self.config.isCreatedPostAppLaunched){
        return NO;
    }
    
    return (type == CleverTapEventTypeRaised && !self.sessionManager.appLaunchProcessed);
}

- (BOOL)_shouldDropEvent:(NSDictionary *)event withType:(CleverTapEventType)type {
    
    // fetch events
    if (type == CleverTapEventTypeFetch) {
        return NO;
    }
    // muted
    if ([self isMuted]) {
        CleverTapLogDebug(self.config.logLevel, @"%@: is muted, dropping event: %@", self, event);
        return YES;
    }
    // opted in
    if (!self.currentUserOptedOut) {
        return NO;
    }
    // fully opted out
    if (!self.currentUserOptedOutAllowSystemEvents) {
        CleverTapLogDebug(self.config.logLevel, @"%@: User: %@ has opted out of sending events, dropping event: %@", self, self.deviceInfo.deviceId, event);
        return YES;
    }
    // opted out and system events allowed
    if (type != CleverTapEventTypeRaised && type != CleverTapEventTypeNotificationViewed) {
        return NO;
    }
    
    BOOL isSystemEvent = [CTValidationConfig isRestrictedEventName:event[CLTAP_EVENT_NAME]];
    if (!isSystemEvent) {
        // Custom event
        CleverTapLogDebug(self.config.logLevel, @"%@: User: %@ has opted out of sending events, dropping event: %@", self, self.deviceInfo.deviceId, event);
        return YES;
    }
    return NO;
}

- (void)queueEvent:(NSDictionary *)event withType:(CleverTapEventType)type {
    [self queueEvent:event withType:type flattenedEventData:[self getFlattenedEventProperties:event[CLTAP_EVENT_DATA]]];
}

- (void)queueEvent:(NSDictionary *)event withType:(CleverTapEventType)type flattenedEventData:(CTFlattenedEventData *)flattenedEventData {
    if ([self _shouldDropEvent:event withType:type]) {
        return;
    }
    
    // make sure App Launched is processed first
    // if not defer this one; push back on the queue
    if ([self shouldDeferProcessingEvent:event withType:type]) {
        CleverTapLogDebug(self.config.logLevel, @"%@: App Launched not yet processed re-queueing: %@, %lu", self, event, (long)type);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, .3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [self.dispatchQueueManager runSerialAsync:^{
                [self queueEvent:event withType:type flattenedEventData:flattenedEventData];
            }];
        });
        return;
    }
    
    if (type == CleverTapEventTypeFetch) {
        [self.dispatchQueueManager runSerialAsync:^{
            [self processEvent:event withType:type flattenedEventData:flattenedEventData];
        }];
    } else {
        [self.sessionManager createSessionIfNeeded];
        [self pushInitialEventsIfNeeded];
        [self.dispatchQueueManager runSerialAsync:^{
            [self.sessionManager updateSessionTime:(long) [[NSDate date] timeIntervalSince1970]];
            [self processEvent:event withType:type flattenedEventData:flattenedEventData];
        }];
    }
}

- (void)addEventMeta:(CleverTapEventType)eventType mutableEvent:(NSMutableDictionary *)mutableEvent {
    NSString *type;
    if (eventType == CleverTapEventTypePage) {
        type = @"page";
    } else if (eventType == CleverTapEventTypePing) {
        type = @"ping";
    } else if (eventType == CleverTapEventTypeProfile) {
        type = @"profile";
    } else if (eventType == CleverTapEventTypeData) {
        type = @"data";
    } else if (eventType == CleverTapEventTypeNotificationViewed) {
        type = @"event";
    } else {
        type = @"event";
    }
    
    if ([type isEqualToString:@"event"]) {
        NSString *bundleIdentifier = _deviceInfo.bundleId;
        if (bundleIdentifier) {
            mutableEvent[@"pai"] = bundleIdentifier;
        }
    }
    mutableEvent[@"type"] = type;
    mutableEvent[@"ep"] = @((int) [[NSDate date] timeIntervalSince1970]);
    mutableEvent[@"s"] = @(self.sessionManager.sessionId);
    int screenCount = self.sessionManager.screenCount == 0 ? 1 : self.sessionManager.screenCount;
    mutableEvent[@"pg"] = @(screenCount);
    mutableEvent[@"lsl"] = @(self.sessionManager.lastSessionLengthSeconds);
    mutableEvent[@"f"] = @(self.sessionManager.firstSession);
    mutableEvent[@"n"] = self.currentViewControllerName ? self.currentViewControllerName : @"_bg";
    
    if (eventType == CleverTapEventTypePing && _geofenceLocation) {
        mutableEvent[@"gf"] = @(_geofenceLocation);
        mutableEvent[@"gfSDKVersion"] = _gfSDKVersion;
        _geofenceLocation = NO;
    }
}

- (void)processEvent:(NSDictionary *)event withType:(CleverTapEventType)eventType flattenedEventData:(CTFlattenedEventData *)flattenedEventData {
    @try {
        // just belt and suspenders
        if ([self isMuted]) {
            [self flushQueue];  //this will clear the queues when in a muted state
            return;
        }
        NSMutableDictionary *mutableEvent = [NSMutableDictionary dictionaryWithDictionary:event];
        
        if (!self.config.accountId || !self.config.accountToken) {
            CleverTapLogInternal(self.config.logLevel, @"%@: Account ID/token not found, will not add to queue", self);
            return;
        }
        
        // ignore pings if queue is not draining
        if ([self.eventsQueue count] >= 50 && (eventType == CleverTapEventTypePing || eventType == CleverTapEventTypeFetch)) {
            CleverTapLogInternal(self.config.logLevel, @"%@: Events queue not draining, ignoring ping and fetch events", self);
            return;
        }
        
        if (eventType != CleverTapEventTypeRaised || eventType != CleverTapEventTypeNotificationViewed) {
            event = [self convertDataToPrimitive:event];
        }
        
        [self addEventMeta:eventType mutableEvent:mutableEvent];
        
        // Report any pending validation error
        CTValidationResult *vr = [self.validationResultStack popValidationResult];
        if (vr != nil) {
            mutableEvent[CLTAP_ERROR_KEY] = [self getErrorObject:vr];
        }
        
        if (self.config.enablePersonalization) {
            [self.localDataStore addDataSyncFlag:mutableEvent];
        }
        
        if (eventType == CleverTapEventTypeRaised || eventType == CleverTapEventTypeNotificationViewed) {
            [self.dispatchQueueManager runSerialAsync:^{
                [self.localDataStore persistEvent:mutableEvent];
            }];
        }
        
        if (eventType == CleverTapEventTypeProfile) {
            [self.profileQueue addObject:mutableEvent];
            if ([self.profileQueue count] > 500) {
                [self.profileQueue removeObjectAtIndex:0];
            }
        } else if (eventType == CleverTapEventTypeNotificationViewed) {
            [self.notificationsQueue addObject:mutableEvent];
            if ([self.notificationsQueue count] > 100) {
                [self.notificationsQueue removeObjectAtIndex:0];
            }
        } else {
            [self.eventsQueue addObject:mutableEvent];
            if ([self.eventsQueue count] > 500) {
                [self.eventsQueue removeObjectAtIndex:0];
            }
        }
        
        CleverTapLogDebug(self.config.logLevel, @"%@: New event processed: %@", self, [CTUtils jsonObjectToString:mutableEvent]);
        
#if !CLEVERTAP_NO_INAPP_SUPPORT
        // Evaluate the event only if it will be processed
        [self.dispatchQueueManager runSerialAsync:^{
            [self evaluateOnEvent:event withType: eventType flattenedEventData: flattenedEventData];
        }];
        // For tvOS, removed the else block that called `userAttributeChangeProperties`
        // Persist profile is already handled in `updateLocalProfileWithChanges`
#endif
        if (eventType == CleverTapEventTypeFetch) {
            [self flushQueue];
        } else {
            [self scheduleQueueFlush];
        }
        
    } @catch (NSException *e) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Processing event failed with a exception: %@", self, e.debugDescription);
    }
}

- (void)logFlattenedData:(CTFlattenedEventData *)flattenedEventData {
    switch (flattenedEventData.type) {
        case CTFlattenedEventDataTypeNoData:
            CleverTapLogDebug(self.config.logLevel, @"%@ FlattenedData: No Data", self);
            break;
        case CTFlattenedEventDataTypeProfileChanges:
            CleverTapLogDebug(self.config.logLevel, @"%@ FlattenedProfileData: %@", self, flattenedEventData.profileChanges);
            break;
        case CTFlattenedEventDataTypeEventProperties:
            CleverTapLogDebug(self.config.logLevel, @"%@ FlattenedEventData: %@", self, flattenedEventData.eventProperties);
            break;
    }
}

- (void)evaluateOnEvent:(NSDictionary *)event withType:(CleverTapEventType)eventType flattenedEventData:(CTFlattenedEventData *)flattenedEventData {
    [self logFlattenedData:flattenedEventData];
#if !CLEVERTAP_NO_INAPP_SUPPORT
    NSString *eventName = event[CLTAP_EVENT_NAME];
    // Add the system properties for evaluation
    NSMutableDictionary *eventData = [[NSMutableDictionary alloc] initWithDictionary:[self generateAppFields]];
    // Add the event properties last, so custom properties are not overriden
    if (eventName && [eventName isEqualToString:CLTAP_CHARGED_EVENT]) {
        [eventData addEntriesFromDictionary:event[CLTAP_EVENT_DATA]];
        NSArray *items = eventData[CLTAP_CHARGED_EVENT_ITEMS];
        [self.inAppEvaluationManager evaluateOnChargedEvent:eventData andItems:items];
    } else if (eventType == CleverTapEventTypeProfile) {
        NSDictionary<NSString *, NSDictionary<NSString *, id> *> *flattenedProfileChanges = flattenedEventData.profileChanges;
        [self.inAppEvaluationManager evaluateOnUserAttributeChange:flattenedProfileChanges];
    } else if (eventName) {
        NSDictionary<NSString *, NSDictionary<NSString *, id> *> *flattenedEventChanges = flattenedEventData.eventProperties;
        [eventData addEntriesFromDictionary:flattenedEventChanges];
        [self.inAppEvaluationManager evaluateOnEvent:eventName withProps:eventData];
    }
#endif

#if !CLEVERTAP_NO_DISPLAY_UNIT_SUPPORT
    // This block reads the event again instead of reusing the in-app variables above, on purpose.
    // Either channel can be compiled out on its own. This way the in-app path stays untouched.
    // The @try is here so a problem in this code cannot stop the event being queued and sent.
    @try {
        NSString *ndEventName = event[CLTAP_EVENT_NAME];
        if (ndEventName && [ndEventName isEqualToString:CLTAP_CHARGED_EVENT]) {
            NSMutableDictionary *ndEventData = [[NSMutableDictionary alloc] initWithDictionary:[self generateAppFields]];
            [ndEventData addEntriesFromDictionary:event[CLTAP_EVENT_DATA]];
            [self.ndEvaluationManager evaluateOnChargedEvent:ndEventData andItems:ndEventData[CLTAP_CHARGED_EVENT_ITEMS]];
        } else if (eventType == CleverTapEventTypeProfile) {
            [self.ndEvaluationManager evaluateOnUserAttributeChange:flattenedEventData.profileChanges];
        } else if (ndEventName) {
            // The app fields go in first. The event properties go in last. A custom property with
            // the same name as an app field then wins.
            NSMutableDictionary *ndEventData = [[NSMutableDictionary alloc] initWithDictionary:[self generateAppFields]];
            [ndEventData addEntriesFromDictionary:flattenedEventData.eventProperties];
            [self.ndEvaluationManager evaluateOnEvent:ndEventName withProps:ndEventData];
        }
    } @catch (NSException *e) {
        CleverTapLogInternal(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Native Display evaluation failed: %@", self, e.debugDescription);
    }
#endif
}

- (void)scheduleQueueFlush {
    CleverTapLogInternal(self.config.logLevel, @"%@: scheduling delayed queue flush", self);
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(flushQueue) object:nil];
        [self performSelector:@selector(flushQueue) withObject:nil afterDelay:CLTAP_PUSH_DELAY_SECONDS];
    });
}

- (void)flushQueue {
    [self.domainFactory runSerialAsyncEnsureHandshake:nil];
    [self.dispatchQueueManager runSerialAsync:^{
        if ([self isMuted]) {
            [self clearQueues];
        } else {
            [self sendQueues];
        }
    }];
}

- (void)clearQueue {
    [self.dispatchQueueManager runSerialAsync:^{
        [self sendQueues];
        [self clearQueues];
    }];
}

- (void)sendQueues {
    if ([self isMuted] || _offline) return;
    // Sending profiles and events together
    NSArray *combined = [_profileQueue arrayByAddingObjectsFromArray:_eventsQueue];
    [self sendQueue:[combined mutableCopy] ofType:CTQueueTypeEvents];
    [self sendQueue:_notificationsQueue ofType:CTQueueTypeNotifications];
}

- (void)inflateQueuesAsync {
    [self.dispatchQueueManager runSerialAsync:^{
        [self inflateProfileQueue];
        [self inflateEventsQueue];
        [self inflateNotificationsQueue];
    }];
}

- (void)inflateEventsQueue {
    // If the previous encryption level was 2/high, decrypt the object
    BOOL wasEncrypted = (self.config.cryptManager.previousEncryptionLevel == CleverTapEncryptionHigh);

    if (wasEncrypted) {
        CleverTapLogInternal(self.config.logLevel,
            @"%@: Inflating events queue — decrypting (previous level: High)", self);
        // File was encrypted, so decrypt when reading
        self.eventsQueue = (NSMutableArray *)[self.config.cryptManager decryptObject:
            [CTPreferences unarchiveFromFile:[self eventsFileName]
                                       ofType:[NSMutableArray class]
                                    removeFile:YES]];
    } else {
        CleverTapLogInternal(self.config.logLevel,
            @"%@: Inflating events queue — reading raw (previous level: %d)",
            self, (int)self.config.cryptManager.previousEncryptionLevel);
        // File was stored raw
        self.eventsQueue = (NSMutableArray *)[CTPreferences unarchiveFromFile:
            [self eventsFileName] ofType:[NSMutableArray class] removeFile:YES];
    }

    // fallback incase decryption fails
    if (!self.eventsQueue || ![self.eventsQueue isKindOfClass:[NSMutableArray class]] || [self isMuted]) {
        CleverTapLogInternal(self.config.logLevel,
            @"%@: Events queue empty or invalid after inflate, starting fresh", self);
        self.eventsQueue = [NSMutableArray array];
    }
}

- (void)inflateProfileQueue {
    // If the previous encryption level was 2/high, decrypt the object
    BOOL wasEncrypted = (self.config.cryptManager.previousEncryptionLevel == CleverTapEncryptionHigh);

    if (wasEncrypted) {
        CleverTapLogInternal(self.config.logLevel,
            @"%@: Inflating profile queue — decrypting (previous level: High)", self);
        // File was encrypted, so decrypt when reading
        self.profileQueue = (NSMutableArray *)[self.config.cryptManager decryptObject:
            [CTPreferences unarchiveFromFile:[self profileEventsFileName]
                                       ofType:[NSMutableArray class]
                                    removeFile:YES]];
    } else {
        CleverTapLogInternal(self.config.logLevel,
            @"%@: Inflating profile queue — reading raw (previous level: %d)",
            self, (int)self.config.cryptManager.previousEncryptionLevel);
        // File was stored raw
        self.profileQueue = (NSMutableArray *)[CTPreferences unarchiveFromFile:
            [self profileEventsFileName] ofType:[NSMutableArray class] removeFile:YES];
    }
    
    // fallback incase decryption fails
    if (!self.profileQueue || ![self.profileQueue isKindOfClass:[NSMutableArray class]] || [self isMuted]) {
        CleverTapLogInternal(self.config.logLevel,
            @"%@: Profile queue empty or invalid after inflate, starting fresh", self);
        self.profileQueue = [NSMutableArray array];
    }
}

- (void)inflateNotificationsQueue {
    // If the previous encryption level was 2/high, decrypt the object
    BOOL wasEncrypted = (self.config.cryptManager.previousEncryptionLevel == CleverTapEncryptionHigh);

    if (wasEncrypted) {
        CleverTapLogInternal(self.config.logLevel,
            @"%@: Inflating notifications queue — decrypting (previous level: High)", self);
        // File was encrypted, so decrypt when reading
        self.notificationsQueue = (NSMutableArray *)[self.config.cryptManager decryptObject:
            [CTPreferences unarchiveFromFile:[self notificationsFileName]
                                       ofType:[NSMutableArray class]
                                    removeFile:YES]];
    } else {
        CleverTapLogInternal(self.config.logLevel,
            @"%@: Inflating notifications queue — reading raw (previous level: %d)",
            self, (int)self.config.cryptManager.previousEncryptionLevel);
        // File was stored raw
        self.notificationsQueue = (NSMutableArray *)[CTPreferences unarchiveFromFile:[self notificationsFileName] ofType:[NSMutableArray class] removeFile:YES];
    }
    // fallback incase decryption fails
    if (!self.notificationsQueue || ![self.notificationsQueue isKindOfClass:[NSMutableArray class]] || [self isMuted]) {
        CleverTapLogInternal(self.config.logLevel,
            @"%@: Notifications queue empty or invalid after inflate, starting fresh", self);
        self.notificationsQueue = [NSMutableArray array];
    }
}

- (void)clearQueues {
    [self clearProfileQueue];
    [self clearEventsQueue];
    [self clearNotificationsQueue];
}

- (void)clearEventsQueue {
    self.eventsQueue = (NSMutableArray *)[CTPreferences unarchiveFromFile:[self eventsFileName] ofType:[NSMutableArray class] removeFile:YES];
    self.eventsQueue = [NSMutableArray array];
}

- (void)clearProfileQueue {
    self.profileQueue = (NSMutableArray *)[CTPreferences unarchiveFromFile:[self profileEventsFileName] ofType:[NSMutableArray class] removeFile:YES];
    self.profileQueue = [NSMutableArray array];
}

- (void)clearNotificationsQueue {
    self.notificationsQueue = (NSMutableArray *)[CTPreferences unarchiveFromFile:[self notificationsFileName] ofType:[NSMutableArray class] removeFile:YES];
    self.notificationsQueue = [NSMutableArray array];
}

- (void)persistOrClearQueues {
    if ([self isMuted]) {
        [self clearQueues];
    } else {
        // encrypt if level has been changed to 2/high
        [self persistProfileQueue];
        [self persistEventsQueue];
        [self persistNotificationsQueue];
    }
}

- (void)persistEventsQueue {
    NSString *fileName = [self eventsFileName];
    id eventsCopy;
    @synchronized (self) {
        eventsCopy = [NSMutableArray arrayWithArray:[self.eventsQueue copy]];
        if (self.config.encryptionLevel == CleverTapEncryptionHigh) {
            eventsCopy = [self.config.cryptManager encryptObject:eventsCopy];
        }
    }
    [CTPreferences archiveObject:eventsCopy forFileName:fileName config:_config];
}

- (void)persistProfileQueue {
    NSString *fileName = [self profileEventsFileName];
    id profileEventsCopy;
    @synchronized (self) {
        profileEventsCopy = [NSMutableArray arrayWithArray:[self.profileQueue copy]];
        if (self.config.encryptionLevel == CleverTapEncryptionHigh) {
            profileEventsCopy = [self.config.cryptManager encryptObject:profileEventsCopy];
        }
    }
    [CTPreferences archiveObject:profileEventsCopy forFileName:fileName config:_config];
}

- (void)persistNotificationsQueue {
    NSString *fileName = [self notificationsFileName];
    id notificationsCopy;
    @synchronized (self) {
        notificationsCopy = [NSMutableArray arrayWithArray:[self.notificationsQueue copy]];
        if (self.config.encryptionLevel == CleverTapEncryptionHigh) {
            notificationsCopy = [self.config.cryptManager encryptObject:notificationsCopy];
        }
    }
    [CTPreferences archiveObject:notificationsCopy forFileName:fileName config:_config];
}

- (NSString *)fileNameForQueue:(NSString *)queueName {
    return [NSString stringWithFormat:@"clevertap-%@-%@.plist", self.config.accountId, queueName];
}

- (NSString *)eventsFileName {
    return [self fileNameForQueue:kQUEUE_NAME_EVENTS];
}

- (NSString *)profileEventsFileName {
    return [self fileNameForQueue:kQUEUE_NAME_PROFILE];
}

- (NSString *)notificationsFileName {
    return [self fileNameForQueue:kQUEUE_NAME_NOTIFICATIONS];
}

# pragma mark - Request/Response handling

- (void)sendQueue:(NSMutableArray *)queue ofType:(CTQueueType)queueType {
    if (queue == nil || ((int) [queue count]) <= 0) {
        CleverTapLogInternal(self.config.logLevel, @"%@: No events in the queue", self);
        return;
    }
    // just belt and suspenders here, should never get here in muted state
    if ([self isMuted]) {
        CleverTapLogInternal(self.config.logLevel, @"%@: is muted won't send queue", self);
        return;
    }
    
    NSString *endpoint = [self endpointForQueue:queue];
    
    if (endpoint == nil) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Endpoint is not set, will not start sending queue", self);
        return;
    }
    
    NSDictionary *header = [self batchHeaderForQueue:queueType];
    
    int originalCount = (int) [queue count];
    float numBatches = (float) ceil((float) originalCount / kMaxBatchSize);
    CleverTapLogDebug(self.config.logLevel, @"%@: Pending events to be sent: %d in %d batches", self, originalCount, (int) numBatches);
    
    while ([queue count] > 0) {
        NSUInteger batchSize = ([queue count] > kMaxBatchSize) ? kMaxBatchSize : [queue count];
        NSArray *batch = [queue subarrayWithRange:NSMakeRange(0, batchSize)];
        NSArray *batchWithHeader = [self insertHeader:header inBatch:batch];
        id finalPayload = [batchWithHeader copy];
        NSMutableDictionary *additionalHeaders = [NSMutableDictionary dictionary];
        
        CleverTapLogInternal(self.config.logLevel, @"%@: Pending events batch contains: %d items", self, (int) [batch count]);
        NSString *jsonBody = [CTUtils jsonObjectToString:batchWithHeader];
        CleverTapLogDebug(self.config.logLevel, @"%@: Sending %@ to servers at %@", self, jsonBody, endpoint);
        
        @try {
            // Encrypt in transit only if the config/plist flag is true, for event queues only and server side encryption hasn't failed yet.
            if (_config.encryptionInTransitEnabled && !self.sessionManager.encryptionInTransitFailed && queueType != CTQueueTypeNotifications) {
                if (@available(iOS 13.0, *)) {
                    NSDictionary *encryptedDict = [[NetworkEncryptionManager shared]encryptWithObject:batchWithHeader];
                    if (encryptedDict.count > 0) {
                        additionalHeaders[ENCRYPTION_HEADER] = @"true";
                        
                        NSString *encryptedPayload = encryptedDict[@"encryptedPayload"];
                        NSString *nonceData = encryptedDict[@"nonceData"];
                        finalPayload = @{
                            NetworkEncryptionManager.ITP: encryptedPayload,
                            NetworkEncryptionManager.ITK: [[NetworkEncryptionManager shared]getSessionKeyBase64],
                            NetworkEncryptionManager.ITV: nonceData
                        };
                        NSString *jsonBody = [CTUtils jsonObjectToString:finalPayload];
                        CleverTapLogDebug(self.config.logLevel, @"%@: Encrypted request: %@", self, jsonBody);
                    }
                } else {
                    CleverTapLogStaticDebug(@"Encryption in transit is only available from iOS 13 and later.");
                }
            }
            
            // update endpoint for current timestamp
            endpoint = [self endpointForQueue:queue];
            if (endpoint == nil) {
                CleverTapLogInternal(self.config.logLevel, @"%@: Endpoint is not set, won't send queue", self);
                return;
            }
            
            __block BOOL success = NO;
            __block BOOL responseEncrypted = NO;
            __block NSData *responseData;
            
            __block BOOL redirect = NO;
            
            // Need to simulate a synchronous request
            dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
            
            CTRequest *ctRequest = [CTRequestFactory eventRequestWithConfig:self.config params:finalPayload url:endpoint additionalHeaders:additionalHeaders];
            [ctRequest onResponse:^(NSData * _Nullable data, NSURLResponse * _Nullable response) {
                responseData = data;
                
                if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
                    NSHTTPURLResponse *httpResponse = (NSHTTPURLResponse *)response;
                    
                    success = (httpResponse.statusCode == HTTP_OK);
                    responseEncrypted = ([httpResponse.allHeaderFields[ENCRYPTION_HEADER]isEqualToString:@"true"]);
                    
                    NSDictionary *headers = httpResponse.allHeaderFields;
                    if (success) {
                        [self.domainFactory updateDomainFromResponseHeaders:headers];
                        [self.domainFactory updateNotificationViewedDomainFromResponseHeaders:headers];
                        [self.domainFactory updateMutedFromResponseHeaders:headers];
                    }
                    else {
                        if (httpResponse.statusCode == HTTP_EXPIRED) {
                            self.sessionManager.encryptionInTransitFailed = YES;
                            CleverTapLogInfo(self.config.logLevel, @"%@: Encryption in transit failed with status code: %lu", self, (long)httpResponse.statusCode);
                        } else if (httpResponse.statusCode == HTTP_PAYMENT_REQUIRED) {
                            self.sessionManager.encryptionInTransitFailed = YES;
                            CleverTapLogInfo(self.config.logLevel, @"%@: Encryption in transit is not enabled for your account, please contact the CleverTap support team.", self);
                        }
                        
                        CleverTapLogDebug(self.config.logLevel, @"%@: Got %lu response when sending queue, will retry", self, (long)httpResponse.statusCode);
                    }
                }
                
                dispatch_semaphore_signal(semaphore);
            }];
            [ctRequest onError:^(NSError * _Nullable error) {
                if (error) {
                    CleverTapLogDebug(self.config.logLevel, @"%@: Network error while sending queue, will retry: %@", self, error.localizedDescription);
                }
                [[self variables] handleVariablesError];
#if !CLEVERTAP_NO_INAPP_SUPPORT
                [self triggerFetchInApps:NO];
#endif
                
                dispatch_semaphore_signal(semaphore);
            }];
            [self.requestSender send:ctRequest];
            dispatch_semaphore_wait(semaphore, DISPATCH_TIME_FOREVER);
            
            if (!success) {
                [self scheduleQueueFlush];
                [self handleSendQueueFail];
                
                [self.delegateManager notifyDelegatesBatchDidSend:batchWithHeader withSuccess:NO withQueueType:queueType];
            }
            
            if (!success || redirect) {
                // error so return without removing events from the queue or parsing the response
                // Note: in an APP Extension we don't persist any unsent queues
                return;
            }
            
            [queue removeObjectsInArray:batch];
            if ([_profileQueue count] > 0) {
                [_profileQueue removeObjectsInArray:batch];
            }
            if ([_eventsQueue count] > 0) {
                [_eventsQueue removeObjectsInArray:batch];
            }

#if !CLEVERTAP_NO_INBOX_SUPPORT
            [self _removePendingInboxReadsForSentBatch:batch];
#endif

            [self parseResponse:responseData responseEncrypted:responseEncrypted];
            
            [self.delegateManager notifyDelegatesBatchDidSend:batchWithHeader withSuccess:YES withQueueType:queueType];

            CleverTapLogDebug(self.config.logLevel,@"%@: Successfully sent %lu events", self, (unsigned long)[batch count]);
            
        } @catch (NSException *e) {
            CleverTapLogDebug(self.config.logLevel, @"%@: An error occurred while sending the queue: %@", self, e.debugDescription);
            break;
        }
    }
}

#pragma mark Response Handling

#if !CLEVERTAP_NO_DISPLAY_UNIT_SUPPORT
- (void)handleDisplayUnitResponse:(id)jsonResp {
    [self handleDisplayUnitResponse:jsonResp source:CTResponseSourceApp];
}

- (void)handleDisplayUnitResponse:(id)jsonResp source:(CTResponseSource)source {
    if (![jsonResp isKindOfClass:[NSDictionary class]]) return;

    // Caps first, on every response, even one that arrives during a user switch. They belong to the
    // account and not to a user. They should stay up to date either way. The content step below
    // also reads what this writes. The rules are a different case.
    // saveNativeDisplayRulesAndCaps: stops before them during a user switch.
    //
    // Every key read in there is read only when it is present. A response that carries none of them
    // leaves all of it untouched. There is no need to ask which endpoint the response came from.
    [self saveNativeDisplayRulesAndCaps:jsonResp];

    // The content step is held back during a user switch. The thing to avoid is showing the old
    // user's display units to the new one. The control group acknowledgements are raised in that
    // same step. They are held back too. An acknowledgement for the old user would otherwise go out
    // on the new user's next batch.
    if (self.isUserSwitching) {
        // Logged only when there was content to hold back. A response with nothing but caps must
        // not look like it lost something.
        if (jsonResp[CLTAP_DISPLAY_UNIT_JSON_RESPONSE_KEY] || jsonResp[CLTAP_ND_APP_LAUNCHED_JSON_RESPONSE_KEY]) {
            CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Display Units response will not be handled due to user switch", self);
        }
        return;
    }
    [self deliverNativeDisplayContent:jsonResp source:source];
}

- (void)saveNativeDisplayRulesAndCaps:(NSDictionary *)jsonResp {
    // Nil for an analytics only instance and inside an app extension, where there is nothing to cap.
    if (!self.ndStore || !self.ndFCManager || !self.ndEvaluationManager) return;

    @try {
        // ndmc is on every response that knows about caps. Seeing it is how we know this response
        // has caps at all. A missing ndmp means there is no daily limit. -1 is how the server says
        // no limit, so -1 is what a missing value becomes.
        if (jsonResp[CLTAP_ND_SESSION_MAX_META_KEY] != nil) {
            int perSession = [self nativeDisplayIntFrom:jsonResp[CLTAP_ND_SESSION_MAX_META_KEY] fallback:-1];
            int perDay = [self nativeDisplayIntFrom:jsonResp[CLTAP_ND_DAILY_MAX_META_KEY] fallback:-1];
            [self.ndFCManager updateGlobalLimitsPerDay:perDay andPerSession:perSession];
        }

        // Campaigns the server has finished with. removeStaleCampaignCounts: clears the counts, the
        // impressions and the triggers, so there is nothing else to clean up here.
        NSArray *staleIds = jsonResp[CLTAP_ND_STALE_JSON_RESPONSE_KEY];
        if ([staleIds isKindOfClass:[NSArray class]]) {
            [self.ndFCManager removeStaleCampaignCounts:staleIds];
        }

        // The rules below belong to a user. A user switch stops here. The store key holds the device
        // id. The device id has already changed by this point. Saving the rules would put the old
        // user's rules under the new user's key.
        if (self.isUserSwitching) {
            CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Native Display rules in this response were skipped because the user is being switched. The account caps in it were still saved. The next response after the switch brings the rules for the new user.", self);
            return;
        }

        // The rules the SDK checks on the device. This replaces whatever was saved. An empty array
        // really does mean clear them. The server sends this list only when it is sending the full
        // current set.
        NSArray *serverSideNativeDisplays = jsonResp[CLTAP_ND_SS_JSON_RESPONSE_KEY];
        if ([serverSideNativeDisplays isKindOfClass:[NSArray class]]) {
            [self.ndStore storeServerSideNativeDisplays:serverSideNativeDisplays];
            CleverTapLogInternal(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Stored %lu Native Display rules", self, (unsigned long)serverSideNativeDisplays.count);
        }

        // The control group acknowledgements are raised in the content step. See
        // appLaunchedNativeDisplaysToDeliver:controlGroupStubs: below.
    } @catch (NSException *e) {
        CleverTapLogInternal(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Failed to read the Native Display caps: %@", self, e.debugDescription);
    }
}

- (void)deliverNativeDisplayContent:(NSDictionary *)jsonResp source:(CTResponseSource)source {
    NSArray *displayUnitJSON = jsonResp[CLTAP_DISPLAY_UNIT_JSON_RESPONSE_KEY];
    NSArray *appLaunchedJSON = [self nativeDisplayAppLaunchedEntries:jsonResp];
    BOOL hasDisplayUnits = [displayUnitJSON isKindOfClass:[NSArray class]] && displayUnitJSON.count > 0;

    // This response says nothing at all about Native Display. The cache is left as it is.
    if (!hasDisplayUnits && appLaunchedJSON.count == 0) return;

    NSArray *appLaunchedWithContent = [self appLaunchedNativeDisplaysWithContent:appLaunchedJSON];
    NSArray *controlGroupStubs = [self appLaunchedNativeDisplayControlGroupStubs:appLaunchedJSON];

    // The first question to ask when a campaign does not appear is whether the server sent it at
    // all. Every other Native Display count in the log is taken after a filter has run. This one is
    // taken before any of them.
    CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Native Display response carried %lu unit(s) in %@ and %lu in %@. %lu of the App-Launched ones are control group stubs and hold no content.",
                      self,
                      (unsigned long)(hasDisplayUnits ? displayUnitJSON.count : 0), CLTAP_DISPLAY_UNIT_JSON_RESPONSE_KEY,
                      (unsigned long)appLaunchedJSON.count, CLTAP_ND_APP_LAUNCHED_JSON_RESPONSE_KEY,
                      (unsigned long)controlGroupStubs.count);

    // This runs before the check below. A response of nothing but stubs still has to acknowledge
    // them. The acknowledgements are a side effect of the call.
    NSArray *appLaunchedToDeliver = [self appLaunchedNativeDisplaysToDeliver:appLaunchedWithContent
                                                          controlGroupStubs:controlGroupStubs];

    // Only a response that brought content reaches the cache. A response of nothing but control
    // group stubs says nothing about what to show. The stubs were acknowledged above. The cache
    // keeps what it holds. A write here would clear the units that an earlier response in this
    // session delivered.
    //
    // A response that did bring content writes the cache even when every unit in it was later held
    // back by a cap. The cache must not keep serving a unit that is no longer allowed.
    if (!hasDisplayUnits && appLaunchedWithContent.count == 0) {
        CleverTapLogInternal(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: This Native Display response carried no content, the cache was left as it is", self);
        return;
    }

    NSMutableArray<CleverTapDisplayUnit *> *displayUnits = [NSMutableArray new];
    if (hasDisplayUnits) {
        [displayUnits addObjectsFromArray:[self _parseDisplayUnitsFromJSONArray:displayUnitJSON]];
    }

    [displayUnits addObjectsFromArray:[self _parseDisplayUnitsFromJSONArray:appLaunchedToDeliver]];

    NSArray<CleverTapDisplayUnit *> *withinCaps = [self nativeDisplayUnitsStillAllowedToShow:displayUnits];

    __weak typeof(self) weakSelf = self;
    [self initializeDisplayUnitWithCallback:^(BOOL success) {
        if (!success) return;
        // The callback above arrives on the main thread. The step below reads the cache and then
        // writes it. Several content fetch responses can be in flight at the same time. Two of those
        // steps running together would lose units. The serial queue makes them run one after the
        // other.
        [weakSelf.dispatchQueueManager runSerialAsync:^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;

            // One write for the whole response. updateDisplayUnits: replaces the cache instead of
            // adding to it. Writing the two lists one after the other would keep only the second.
            NSArray<CleverTapDisplayUnit *> *unitsToStore = withinCaps;
            if (source == CTResponseSourceContentFetch) {
                // A content fetch response carries one campaign's content. It is not the full set.
                // Replacing the cache with it would drop everything the event batch delivered. The
                // new content is merged over what is already held.
                //
                // The merge is done here and not inside the cache. CleverTapDisplayUnitCache is a
                // public protocol. Its contract says updateDisplayUnits: replaces. A cache supplied
                // by the app has to keep working that way.
                unitsToStore = [strongSelf mergeDisplayUnits:withinCaps
                                                        into:[strongSelf.displayUnitCache getAllDisplayUnits]];
            }
            [strongSelf.displayUnitCache updateDisplayUnits:unitsToStore];

            if (unitsToStore.count > 0) {
                // Deliver on main. displayUnitsUpdated: has always arrived there. Apps do interface
                // work inside it.
                [CTUtils runSyncMainQueue:^{
                    [strongSelf _notifyDisplayUnitsUpdated];
                }];
            } else {
                // An empty list is written too. This response did carry Native Display units. None
                // of them came through. The cache has to lose what it still holds. Otherwise
                // getAllDisplayUnits returns a unit that is no longer allowed.
                CleverTapLogInternal(strongSelf.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: No Native Display unit came through, the cache was cleared", strongSelf);
            }
        }];
    }];
}

/**
 The App-Launched entries that carry content.

 A control group user gets a stub in place of the content. @c suppressed marks it. Only the entries
 that are not marked can be shown.
 */
- (NSArray<NSDictionary *> *)appLaunchedNativeDisplaysWithContent:(NSArray<NSDictionary *> *)entries {
    NSMutableArray<NSDictionary *> *withContent = [NSMutableArray new];
    for (NSDictionary *entry in entries) {
        if (![entry[CLTAP_INAPP_IS_SUPPRESSED] boolValue]) {
            [withContent addObject:entry];
        }
    }
    return withContent;
}

/// The App-Launched entries that are control group stubs. The other half of the split that
/// @c appLaunchedNativeDisplaysWithContent: above makes.
- (NSArray<NSDictionary *> *)appLaunchedNativeDisplayControlGroupStubs:(NSArray<NSDictionary *> *)entries {
    NSMutableArray<NSDictionary *> *stubs = [NSMutableArray new];
    for (NSDictionary *entry in entries) {
        if ([entry[CLTAP_INAPP_IS_SUPPRESSED] boolValue]) {
            [stubs addObject:entry];
        }
    }
    return stubs;
}

/**
 The App-Launched entries to hand to the app. Acknowledges the control group stubs on the way.

 Three steps run here, in this order.

 First each list loses the entries that have used up their own limits. See
 @c appLaunchedNativeDisplaysWithinLimits: below. Both lists are checked, not only the content one. A
 stub takes part in the comparison in the next step.

 Then the entries compete on priority. Campaigns that answer the same event compete with each other.
 The server does that comparison for every other event. It cannot do it for App Launched. It does not
 know when the launch will happen. So it sends every candidate and the device compares them. Only the
 entries that hold the highest priority are handed over. See @c selectTopPriorityBandWithContent:
 @c stubs: for how a tie and a control group stub are handled.

 Last the account caps cut the winners down to the room they have left.

 A control group user gets a stub in place of the content. The acknowledgement is what stops the
 server from sending that stub again. Only App Launched needs this. For any other event the server
 handles the control group on its side and sends nothing.

 A stub is acknowledged only when it is still inside its own limits, and only when the priority
 comparison reached it. The two halves of a control group test have to be counted at the same moment.
 The half that sees the campaign is counted when the campaign is shown. A campaign is shown only when
 it passes both of those steps. A stub that would not have been shown must not be counted. Counting
 it would make the half that sees nothing look larger than it is.

 The account caps do not stop an acknowledgement. A stub shows nothing. It takes no room from the
 campaigns that do.

 The evaluator is missing on the send test path. No entry is acknowledged there, and no comparison is
 made. The content passes through to the account caps.

 A failure drops every App-Launched entry and acknowledges nothing. A stub the server hears nothing
 about is sent again later. The failure is caught here, so content in @c adUnit_notifs still arrives.
 */
- (NSArray *)appLaunchedNativeDisplaysToDeliver:(NSArray<NSDictionary *> *)entriesWithContent
                              controlGroupStubs:(NSArray<NSDictionary *> *)stubs {
    NSArray *contentWithinLimits = [self appLaunchedNativeDisplaysWithinLimits:entriesWithContent];
    if (!self.ndEvaluationManager) {
        return [self appLaunchedNativeDisplaysWithinGlobalCaps:contentWithinLimits];
    }
    NSArray *stubsWithinLimits = [self appLaunchedNativeDisplaysWithinLimits:stubs];

    CTNdAppLaunchedSelection *selection = nil;
    @try {
        selection = [self.ndEvaluationManager selectTopPriorityBandWithContent:contentWithinLimits
                                                                        stubs:stubsWithinLimits];
    } @catch (NSException *e) {
        CleverTapLogInternal(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Failed to compare the App-Launched Native Display campaigns on priority, so those units were dropped: %@", self, e.debugDescription);
        return @[];
    }

    for (NSDictionary *stub in selection.controlGroupAcknowledgements) {
        [self.ndEvaluationManager recordSuppressedNativeDisplay:stub];
    }
    return [self appLaunchedNativeDisplaysWithinGlobalCaps:selection.winners];
}

/**
 Drops the App-Launched entries that have used up their own limits.

 App-Launched campaigns are not listed in @c adUnit_notifs_ss. Each entry carries its own
 @c frequencyLimits and @c occurrenceLimits. The SDK never reports them in @c adUnit_eval. This is
 the only place those limits are applied.

 This runs on the content entries and on the control group stubs. Both lists then take part in the
 priority comparison. See @c appLaunchedNativeDisplaysToDeliver:controlGroupStubs: above. An entry
 that is over its limits would not be shown. It must not take the highest priority from an entry that
 would be.

 The evaluator is missing on the send test path. That path applies no limits. The entries pass
 through.

 A failure drops every App-Launched entry. Their limits could not be checked. An unchecked entry must
 not reach the app. The failure is caught here, so content in @c adUnit_notifs still arrives.
 */
- (NSArray *)appLaunchedNativeDisplaysWithinLimits:(NSArray *)entries {
    if (entries.count == 0 || !self.ndEvaluationManager) return entries;
    @try {
        return [self.ndEvaluationManager retainAppLaunchedWithinLimits:entries];
    } @catch (NSException *e) {
        CleverTapLogInternal(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Failed to check the App-Launched Native Display limits, so those units were dropped: %@", self, e.debugDescription);
        return @[];
    }
}

/**
 Drops the App-Launched entries that do not fit in the room the account caps have left.

 The server sends the whole App-Launched set in one response. It does not cut that set down to the
 account caps. The SDK picks how many of them to hand over. Content for a regular event is cut down
 by the server before it is sent. Only this path needs the check.

 @c nativeDisplayUnitsStillAllowedToShow: below reads the same two caps. It reads counts that only
 change when the app reports a view. No view is reported while one response is handled. Every entry
 in that response sees the same counts there. A set of three would all pass with room for one. The
 running total kept here is what stops a single response from going over.

 Every entry that reaches this point holds the same priority. See
 @c appLaunchedNativeDisplaysToDeliver:controlGroupStubs: above. The order they arrive in decides
 which of them gets the last slot. That order is the campaign id, oldest first.

 Two kinds of entry are handed over without using up any of the room. The first is an entry that does
 not take part in the caps. A view of it never reaches the counts the server reads. A campaign that
 does get counted would lose that slot for nothing. The second is a campaign with
 @c excludeGlobalFCaps. The two account caps do not apply to it.
 */
- (NSArray *)appLaunchedNativeDisplaysWithinGlobalCaps:(NSArray *)entries {
    if (entries.count == 0 || !self.ndFCManager) return entries;

    // Check the date first. The room left today must not be read from yesterday's count.
    [self.ndFCManager checkUpdateDailyLimits];

    int remaining = [self.ndFCManager globalCapRemaining];
    NSMutableArray *withinGlobalCaps = [NSMutableArray new];
    for (NSDictionary *entry in entries) {
        NSString *campaignId = [CTNdFCManager campaignIdFrom:entry];
        if (![self nativeDisplayTakesPartInCaps:entry]
            || [self nativeDisplayExcludesGlobalCaps:entry forCampaignId:campaignId]) {
            [withinGlobalCaps addObject:entry];
            continue;
        }
        if (remaining > 0) {
            [withinGlobalCaps addObject:entry];
            remaining--;
            continue;
        }
        CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: App-Launched Native Display campaign %@ was dropped. The account caps have no room left for it in this response.", self, campaignId);
    }
    return withinGlobalCaps;
}

/**
 Drops the Native Display units that have no room left under the session caps.

 Only a unit that takes part in the caps is checked. See @c nativeDisplayTakesPartInCaps: below. The
 rest are handed over as they are. An account that has no limits set lets them all through.

 Only the session caps are applied here. Those are the account cap @c ndmc and the campaign's own
 cap @c mdc. The daily cap @c ndmp is not applied here. For a regular event the server applied it
 before it sent the content. For the App-Launched batch it is applied by
 @c appLaunchedNativeDisplaysWithinGlobalCaps: above. A unit held back here a second time would be a
 unit that was already allowed once.

 @c frequencyLimits and @c occurrenceLimits are not checked again here. The SDK checked them during
 evaluation. It sent the ids that passed in @c adUnit_eval. The server sent content only for those.
 */
- (NSArray<CleverTapDisplayUnit *> *)nativeDisplayUnitsStillAllowedToShow:(NSArray<CleverTapDisplayUnit *> *)displayUnits {
    if (!self.ndFCManager) return displayUnits;

    // Read once for the whole response. The value cannot change while this loop runs.
    BOOL accountHasCaps = [self.ndFCManager hasAccountCaps];

    // Counts only the capped units this response hands to the app. A unit held back is not counted.
    // The warning below is about missing view reports. The app cannot report a view of a unit it
    // never received.
    NSUInteger capManagedDeliveredCount = 0;
    // Every unit goes into one of these four lists. The summary line below is built from them. It
    // names the campaigns in each list.
    NSMutableArray<NSString *> *passedIds = [NSMutableArray new];
    NSMutableArray<NSString *> *heldBackIds = [NSMutableArray new];
    NSMutableArray<NSString *> *outsideCapsLabels = [NSMutableArray new];
    NSMutableArray<NSString *> *noCampaignIdLabels = [NSMutableArray new];
    NSMutableArray<CleverTapDisplayUnit *> *withinCaps = [NSMutableArray new];
    for (CleverTapDisplayUnit *unit in displayUnits) {
        NSDictionary *json = unit.json;
        if (![self nativeDisplayTakesPartInCaps:json]) {
            // This unit is outside the feature. No count moves for it when it is viewed. Holding it
            // back against a cap it can never fill would take room from a campaign that does fill
            // one.
            [withinCaps addObject:unit];
            [outsideCapsLabels addObject:[self nativeDisplayLabelFor:unit]];
            continue;
        }
        NSString *campaignId = [CTNdFCManager campaignIdFrom:json];
        if (campaignId.length == 0) {
            // No id means nothing to store a count under. Showing it is the safer mistake. Holding
            // it back would hide a campaign for a reason nobody can see.
            CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Native Display unit %@ has no ti, so its caps cannot be checked", self, unit.unitID);
            [withinCaps addObject:unit];
            [noCampaignIdLabels addObject:[self nativeDisplayLabelFor:unit]];
            continue;
        }
        // Of the cap fields the gate reads, Native Display sends only excludeGlobalFCaps. efc and mdc
        // belong to in-app. They are passed unset.
        BOOL excludesGlobalCaps = [self nativeDisplayExcludesGlobalCaps:json forCampaignId:campaignId];
        NSString *heldBackReason = [self.ndFCManager reasonCampaignIsHeldBack:campaignId
                                                             excludeFromCaps:NO
                                                           excludeGlobalCaps:excludesGlobalCaps
                                                               maxPerSession:-1];
        if (!heldBackReason) {
            [self logNativeDisplayExemptionIfItMattered:campaignId unitJSON:json exempt:excludesGlobalCaps];
            [withinCaps addObject:unit];
            [passedIds addObject:campaignId];
            if (accountHasCaps) {
                capManagedDeliveredCount++;
            }
        } else {
            [heldBackIds addObject:campaignId];
            CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Native Display campaign %@ held back by its frequency caps. %@.", self, campaignId, heldBackReason);
        }
    }

    [self logNativeDisplayCapSummaryWithPassedIds:passedIds
                                      heldBackIds:heldBackIds
                                outsideCapsLabels:outsideCapsLabels
                               noCampaignIdLabels:noCampaignIdLabels];

    [self warnIfNativeDisplayViewsAreNeverReported:capManagedDeliveredCount];
    return withinCaps;
}

/**
 Prints one line for the whole response, with the campaign of every unit named.

 A unit that passes the caps leaves no other trace. Without this line a working gate and a gate that
 never ran look the same in the logs.

 The two lists of units that were handed over without a check are printed only when they are not
 empty. Most responses have neither kind of unit.

 @param passedIds the campaigns that were checked and allowed.
 @param heldBackIds the campaigns that were checked and held back.
 @param outsideCapsLabels the units that take no part in the caps.
 @param noCampaignIdLabels the units that carry no @c ti. There is no campaign id to check them by.
 */
- (void)logNativeDisplayCapSummaryWithPassedIds:(NSArray<NSString *> *)passedIds
                                    heldBackIds:(NSArray<NSString *> *)heldBackIds
                              outsideCapsLabels:(NSArray<NSString *> *)outsideCapsLabels
                             noCampaignIdLabels:(NSArray<NSString *> *)noCampaignIdLabels {
    NSUInteger checkedCount = passedIds.count + heldBackIds.count;
    if (checkedCount == 0 && outsideCapsLabels.count == 0 && noCampaignIdLabels.count == 0) return;

    NSMutableString *summary = [NSMutableString stringWithFormat:@"Native Display caps checked on %lu unit(s). %lu passed%@. %lu held back%@.",
                                (unsigned long)checkedCount,
                                (unsigned long)passedIds.count,
                                [self nativeDisplayLabelListText:passedIds],
                                (unsigned long)heldBackIds.count,
                                [self nativeDisplayLabelListText:heldBackIds]];
    if (outsideCapsLabels.count > 0) {
        [summary appendFormat:@" %lu more were handed over without a check%@. Those take no part in the caps.",
         (unsigned long)outsideCapsLabels.count,
         [self nativeDisplayLabelListText:outsideCapsLabels]];
    }
    if (noCampaignIdLabels.count > 0) {
        [summary appendFormat:@" %lu more were handed over without a check%@. Those carry no ti.",
         (unsigned long)noCampaignIdLabels.count,
         [self nativeDisplayLabelListText:noCampaignIdLabels]];
    }
    CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: %@", self, summary);
}

/// Writes a list of ids for the summary line. An empty list adds nothing to that line.
- (NSString *)nativeDisplayLabelListText:(NSArray<NSString *> *)labels {
    if (labels.count == 0) return @"";
    return [NSString stringWithFormat:@": %@", [labels componentsJoinedByString:@", "]];
}

/**
 Names one unit for the log.

 The campaign id is used when the unit has one. Counts are kept under that id. A unit with no
 campaign id is named by its @c unitID instead. The two values look alike in a log. The prefix says
 which of the two is printed.
 */
- (NSString *)nativeDisplayLabelFor:(CleverTapDisplayUnit *)unit {
    NSString *campaignId = [CTNdFCManager campaignIdFrom:unit.json];
    if (campaignId.length > 0) return campaignId;
    if (unit.unitID.length > 0) return [NSString stringWithFormat:@"unitID %@", unit.unitID];
    return @"unnamed unit";
}

/**
 Logs the campaigns that only got through because they are an exception to the two account caps.

 A campaign held back by a cap is logged with the cap named. A campaign let through by
 @c excludeGlobalFCaps leaves no line at all. One campaign then stops while the next carries on, and
 nothing in the log says why.

 The cap is asked a second time, with the exemption taken away. Nothing is logged when the answer is
 the same, because the flag changed nothing. The second question is only asked for a campaign that
 carries the flag.
 */
- (void)logNativeDisplayExemptionIfItMattered:(NSString *)campaignId unitJSON:(NSDictionary *)unitJSON exempt:(BOOL)exempt {
    if (!exempt) return;

    NSString *reasonWithoutFlag = [self.ndFCManager reasonCampaignIsHeldBack:campaignId
                                                            excludeFromCaps:NO
                                                          excludeGlobalCaps:NO
                                                              maxPerSession:-1];
    if (!reasonWithoutFlag) return;

    // The flag arrives in one of two places. App-Launched units carry it on the content. Units for
    // event-triggered campaigns get it from the campaign's rule.
    NSString *source = unitJSON[CLTAP_INAPP_EXCLUDE_GLOBAL_CAPS] != nil
        ? @"the unit content"
        : [NSString stringWithFormat:@"the campaign's rule in %@", CLTAP_ND_SS_JSON_RESPONSE_KEY];
    CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Native Display campaign %@ was let through by %@, read from %@. Without that flag it would have been held back. %@.",
                      self, campaignId, CLTAP_INAPP_EXCLUDE_GLOBAL_CAPS, source, reasonWithoutFlag);
}

/**
 Warns when capped Native Display units keep arriving but the app never reports a view.

 Nothing is counted without those reports. Every cap then stays open. The totals sent to the server
 stay at zero. Nothing else about the app looks wrong. That is why this is worth saying.

 It waits for a second delivery before warning. Having no views after the first one is normal,
 because the user may not have scrolled to the unit yet.

 @param capManagedDeliveredCount counts only units the app was really given. A unit held back by its
        caps is not one of them.
 */
- (void)warnIfNativeDisplayViewsAreNeverReported:(NSUInteger)capManagedDeliveredCount {
    if (capManagedDeliveredCount == 0) return;

    if (self.sentCappedNativeDisplaysToApp && !self.appReportedANativeDisplayView) {
        CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Native Display units with frequency caps have been delivered more than once and none has been reported as viewed. The caps cannot work until the app calls recordDisplayUnitViewedEventForID: for every unit it shows.", self);
    }
    self.sentCappedNativeDisplaysToApp = YES;
}

/// The App Launched entries, or an empty array when the response has none.
- (NSArray<NSDictionary *> *)nativeDisplayAppLaunchedEntries:(NSDictionary *)jsonResp {
    NSArray *appLaunched = jsonResp[CLTAP_ND_APP_LAUNCHED_JSON_RESPONSE_KEY];
    if (![appLaunched isKindOfClass:[NSArray class]]) return @[];

    NSMutableArray<NSDictionary *> *entries = [NSMutableArray new];
    for (id entry in appLaunched) {
        if ([entry isKindOfClass:[NSDictionary class]]) {
            [entries addObject:entry];
        }
    }
    return entries;
}

/// Caps come as numbers on some responses and as strings on others. Anything else, or a string that
/// is not a number, uses the fallback instead of being read as zero.
- (int)nativeDisplayIntFrom:(id)value fallback:(int)fallback {
    if ([value isKindOfClass:[NSNumber class]]) return [value intValue];
    if ([value isKindOfClass:[NSString class]]) {
        NSNumber *parsed = [CTUtils numberFromString:(NSString *)value];
        if (parsed) return [parsed intValue];
    }
    return fallback;
}

/*!
 Merge freshly fetched display units over the ones already cached.

 Existing order is preserved and a unit with a matching `unitID` is replaced in place, so a
 personalized version supersedes its placeholder without jumping position in a carousel. Units
 with no counterpart are appended.

 @note `unitID` is never nil — `CleverTapDisplayUnit` substitutes the sentinel `0_0` when a
 payload has no `wzrk_id`. Several such units therefore share an id and collapse to the last one
 seen. That only matters for malformed payloads, and matching them by identity instead would
 grow the cache without bound across responses.
 */
- (NSArray<CleverTapDisplayUnit *> *)mergeDisplayUnits:(NSArray<CleverTapDisplayUnit *> *)incoming
                                                  into:(NSArray<CleverTapDisplayUnit *> *)existing {
    if (existing.count == 0) {
        return incoming;
    }

    NSMutableArray<CleverTapDisplayUnit *> *merged = [existing mutableCopy];
    NSMutableDictionary<NSString *, NSNumber *> *indexByUnitId = [NSMutableDictionary dictionary];
    [merged enumerateObjectsUsingBlock:^(CleverTapDisplayUnit *unit, NSUInteger idx, BOOL *stop) {
        if (unit.unitID) {
            indexByUnitId[unit.unitID] = @(idx);
        }
    }];

    NSUInteger replaced = 0;
    for (CleverTapDisplayUnit *unit in incoming) {
        NSNumber *existingIndex = unit.unitID ? indexByUnitId[unit.unitID] : nil;
        if (existingIndex) {
            merged[existingIndex.unsignedIntegerValue] = unit;
            replaced++;
        } else {
            if (unit.unitID) {
                indexByUnitId[unit.unitID] = @(merged.count);
            }
            [merged addObject:unit];
        }
    }

    CleverTapLogDebug(self.config.logLevel,
                      @"%@: Merged %lu content fetch display unit(s) into %lu cached (%lu replaced, %lu added)",
                      self, (unsigned long)incoming.count, (unsigned long)existing.count,
                      (unsigned long)replaced, (unsigned long)(incoming.count - replaced));
    return merged;
}
#endif

#if !CLEVERTAP_NO_INBOX_SUPPORT
- (void)handleAppInboxResponse:(id)jsonResp {
    NSArray *inboxJSON = jsonResp[CLTAP_INBOX_MSG_JSON_RESPONSE_KEY];
    if (inboxJSON) {
        if (self.isUserSwitching) {
            CleverTapLogDebug(self.config.logLevel, @"%@: App Inbox response will not be handled due to user switch", self);
            return;
        }
        
        NSMutableArray *inboxNotifs;
        @try {
            inboxNotifs = [[NSMutableArray alloc] initWithArray:inboxJSON];
        } @catch (NSException *e) {
            CleverTapLogInternal(self.config.logLevel, @"%@: Error parsing Inbox Message JSON: %@", self, e.debugDescription);
        }
        if (inboxNotifs && [inboxNotifs count] > 0) {
            [self initializeInboxWithCallback:^(BOOL success) {
                if (success) {
                    [self.dispatchQueueManager runSerialAsync:^{
                        NSArray <NSDictionary*> *messages =  [inboxNotifs mutableCopy];;
                        [self.inboxController updateMessages:messages];
                    }];
                }
            }];
        }
    }
}
#endif

- (void)handleFeatureFlagsResponse:(id)jsonResp {
    NSDictionary *featureFlagsJSON = jsonResp[CLTAP_FEATURE_FLAGS_JSON_RESPONSE_KEY];
    if (featureFlagsJSON) {
        NSMutableArray *featureFlagsNotifs;
        @try {
            featureFlagsNotifs = [[NSMutableArray alloc] initWithArray:featureFlagsJSON[@"kv"]];
        } @catch (NSException *e) {
            CleverTapLogInternal(self.config.logLevel, @"%@: Error parsing Feature Flags JSON: %@", self, e.debugDescription);
        }
        if (featureFlagsNotifs && self.featureFlagsController) {
            NSArray <NSDictionary*> *featureFlags =  [featureFlagsNotifs mutableCopy];
            [self.featureFlagsController updateFeatureFlags:featureFlags];
        }
    }
}

- (void)handleProductConfigResponse:(id)jsonResp {
    NSDictionary *productConfigJSON = jsonResp[CLTAP_PRODUCT_CONFIG_JSON_RESPONSE_KEY];
    if (productConfigJSON) {
        NSMutableArray *productConfigNotifs;
        @try {
            productConfigNotifs = [[NSMutableArray alloc] initWithArray:productConfigJSON[@"kv"]];
        } @catch (NSException *e) {
            CleverTapLogInternal(self.config.logLevel, @"%@: Error parsing Product Config JSON: %@", self, e.debugDescription);
        }
        if (productConfigNotifs && self.productConfigController) {
            NSArray <NSDictionary*> *productConfig =  [productConfigNotifs mutableCopy];
            [self.productConfigController updateProductConfig:productConfig];
            NSString *lastFetchTs = productConfigJSON[@"ts"];
            [self.productConfig updateProductConfigWithLastFetchTs:(long) [lastFetchTs longLongValue]];
        }
    }
}

#if !CLEVERTAP_NO_GEOFENCE_SUPPORT
- (void)handleGeofencesResponse:(id)jsonResp {
    NSArray *geofencesJSON = jsonResp[CLTAP_GEOFENCES_JSON_RESPONSE_KEY];
    if (geofencesJSON) {
        NSMutableArray *geofencesList;
        @try {
            geofencesList = [[NSMutableArray alloc] initWithArray:geofencesJSON];
        } @catch (NSException *e) {
            CleverTapLogInternal(self.config.logLevel, @"%@: Error parsing Geofences JSON: %@", self, e.debugDescription);
        }
        if (geofencesList) {
            NSMutableDictionary *geofencesDict = [NSMutableDictionary new];
            geofencesDict[@"geofences"] = geofencesList;
            [CTUtils runSyncMainQueue: ^{
                [[NSNotificationCenter defaultCenter] postNotificationName:CleverTapGeofencesDidUpdateNotification object:nil userInfo:geofencesDict];
            }];
        }
    }
}
#endif

- (void)parseResponse:(NSData *)responseData responseEncrypted:(BOOL)responseEncrypted {
    [self parseResponse:responseData responseEncrypted:responseEncrypted source:CTResponseSourceApp];
}

- (void)parseResponse:(NSData *)responseData
    responseEncrypted:(BOOL)responseEncrypted
               source:(CTResponseSource)source {
    if (responseData) {
        @try {
            if (responseEncrypted) {
                if (@available(iOS 13.0, *)) {
                    NSData *decryptedData = [[NetworkEncryptionManager shared]decryptWithResponseData:responseData];
                    if (decryptedData.length > 0) {
                        responseData = decryptedData;
                    }
                }
                else {
                    return;
                }
            }
            
            id jsonResp = [NSJSONSerialization JSONObjectWithData:responseData options:NSJSONReadingMutableContainers error:nil];
            CleverTapLogInternal(self.config.logLevel, @"%@: Response: %@", self, jsonResp);
            
            if (jsonResp && [jsonResp isKindOfClass:[NSDictionary class]]) {
                NSString *upstreamGUID = [jsonResp objectForKey:@"g"];
                
                if (upstreamGUID && ![upstreamGUID isEqualToString:@""]) {
                    [self.deviceInfo forceUpdateDeviceID:upstreamGUID];
                    CleverTapLogInternal(self.config.logLevel, @"%@: Upstream updated the GUID to %@", self, upstreamGUID);
                }
                
#if !CLEVERTAP_NO_INAPP_SUPPORT
                [self handleInAppResponse:jsonResp source:source];
#endif
                
#if !defined(CLEVERTAP_TVOS)
                if (source == CTResponseSourceContentFetch) {
                    // A content fetch response must not trigger another content fetch. There is no
                    // depth bound anywhere in the chain, so a response echoing the key back would
                    // loop indefinitely.
                    if (jsonResp[CLTAP_CONTENT_FETCH_JSON_RESPONSE_KEY]) {
                        CleverTapLogDebug(self.config.logLevel, @"%@: Ignoring %@ in a content fetch response", self, CLTAP_CONTENT_FETCH_JSON_RESPONSE_KEY);
                    }
                } else if (!self.isUserSwitching) {
                    // An app-launch arbitration window needs to know when this batch has settled.
                    // The completion runs exactly once — including on HTTP failure and on user
                    // switch — so a window can never be left open, which would otherwise suppress
                    // app-launch in-apps for the rest of the session.
                    __weak typeof(self) weakSelf = self;
                    [self.contentFetchManager handleContentFetch:jsonResp completion:^{
#if !CLEVERTAP_NO_INAPP_SUPPORT
                        [weakSelf.inAppEvaluationManager appLaunchedArbitrationContentFetchDidComplete];
#endif
                    }];
                } else if (jsonResp[CLTAP_CONTENT_FETCH_JSON_RESPONSE_KEY]) {
                    CleverTapLogDebug(self.config.logLevel, @"%@: Content fetch response will not be handled due to user switch", self);
                }
#endif
                
#if !CLEVERTAP_NO_INBOX_SUPPORT
                if (jsonResp[CLTAP_INBOX_V2_RESPONSE_KEY]) {
                    [self handleAppInboxV2Response:jsonResp isCompleteResponse:NO];
                }
                if (jsonResp[CLTAP_INBOX_MSG_JSON_RESPONSE_KEY]) {
                    [self handleAppInboxResponse:jsonResp];
                }
#endif
                
#if !CLEVERTAP_NO_DISPLAY_UNIT_SUPPORT
                [self handleDisplayUnitResponse:jsonResp source:source];
#endif
                
                [self handleFeatureFlagsResponse:jsonResp];
                [self handleProductConfigResponse:jsonResp];
                
#if !CLEVERTAP_NO_GEOFENCE_SUPPORT
                [self handleGeofencesResponse:jsonResp];
#endif
                
                // Handle PE Variables
                NSDictionary *varsResponse = jsonResp[CLTAP_PE_VARS_RESPONSE_KEY];
                if (varsResponse) {
                    // Do not handle variables if the user is switching. Do not trigger fetch variables callback.
                    if (!self.isUserSwitching) {
                        [[self variables] handleVariablesResponse: jsonResp[CLTAP_PE_VARS_RESPONSE_KEY]];
                    } else {
                        // Log only if variables are received in the response and will not be handled.
                        CleverTapLogDebug(self.config.logLevel, @"%@: PE Variables will not be handled due to user switch", self);
                    }
                }
                
                // Handle Variants
                NSArray *variantsResponse = jsonResp[CLTAP_PE_VARIANTS_RESPONSE_KEY];
                if (variantsResponse) {
                    if (!self.isUserSwitching) {
                        [[self variables] handleVariantsResponse:variantsResponse];
                    }
                    else {
                        CleverTapLogDebug(self.config.logLevel, @"%@: Variants will not be handled due to user switch", self);
                    }
                }
                
                // Handle events/profiles sync data
                @try {
                    NSDictionary *evpr = jsonResp[@"evpr"];
                    if (evpr) {
                        NSDictionary *updates = [self.localDataStore syncWithRemoteData:evpr];
                        if (updates) {
                            if (self.syncDelegate && [self.syncDelegate respondsToSelector:@selector(profileDataUpdated:)]) {
                                [self.syncDelegate profileDataUpdated:updates];
                            }
                            [[NSNotificationCenter defaultCenter] postNotificationName:CleverTapProfileDidChangeNotification object:nil userInfo:updates];
                        }
                    }
                } @catch (NSException *e) {
                    CleverTapLogInternal(self.config.logLevel, @"%@: Failed to process profile data updates: %@", self, e.debugDescription);
                }
                
                // Handle console
                @try {
                    NSArray *consoleMessages = jsonResp[@"console"];
                    if (consoleMessages && [consoleMessages count] > 0) {
                        for (NSUInteger i = 0; i < [consoleMessages count]; ++i) {
                            CleverTapLogDebug(self.config.logLevel, @"%@", consoleMessages[i]);
                        }
                    }
                } @catch (NSException *ex) {
                    // no-op
                }
                
                // Handle arp
                @try {
                    [self processAdditionalRequestParameters:jsonResp];
                } @catch (NSException *ex) {
                    CleverTapLogInternal(self.config.logLevel, @"%@: Failed to handle ARP update: %@", self, ex.debugDescription);
                }

#if !CLEVERTAP_NO_INBOX_SUPPORT
                if (self.needsInboxFetchAfterProfileSend) {
                    self.needsInboxFetchAfterProfileSend = NO;
                    [self _fetchInboxV2WithThrottle:NO completion:nil];
                }
#endif
                
                // Handle dbg_lvl
                @try {
                    if (jsonResp[@"dbg_lvl"] && [jsonResp[@"dbg_lvl"] isKindOfClass:[NSNumber class]]) {
                        [[self class] setDebugLevel:((NSNumber *) jsonResp[@"dbg_lvl"]).intValue];
                        CleverTapLogDebug(self.config.logLevel, @"%@: Debug level set to %@ (set by upstream)", self, jsonResp[@"dbg_lvl"]);
                    }
                } @catch (NSException *ex) {
                    CleverTapLogInternal(self.config.logLevel, @"%@: Failed to set debug level: %@", self, ex.debugDescription);
                }
                
                // good time to make sure we have persisted the local profile if needed
                [self.localDataStore persistLocalProfileIfRequired];
                
                CleverTapLogInternal(self.config.logLevel, @"%@: parseResponse completed successfully", self);
                
                [self handleSendQueueSuccess];
                
            } else {
                CleverTapLogInternal(self.config.logLevel, @"%@: either the JSON response was nil or it wasn't of type NSDictionary", self);
                [self handleSendQueueFail];
            }
        }
        @catch (NSException *e) {
            CleverTapLogInternal(self.config.logLevel, @"%@: Failed to parse the response as a JSON object. Reason: %@", self, e.debugDescription);
            [self handleSendQueueFail];
        }
    } else {
        CleverTapLogInternal(self.config.logLevel, @"%@: Expected a JSON object as the response, but received none", self);
        [self handleSendQueueFail];
    }
}

#pragma mark Profile Handling Private

- (NSString*)_optOutKey {
    NSString *currentGUID = self.deviceInfo.deviceId;
    return  currentGUID ? [NSString stringWithFormat:@"%@:OptOut:%@", self.config.accountId, currentGUID] : nil;
}

- (NSString*)_legacyOptOutKey {
    NSString *currentGUID = self.deviceInfo.deviceId;
    return  currentGUID ? [NSString stringWithFormat:@"OptOut:%@", currentGUID] : nil;
}

- (NSString*)_optOutAllowSystemEventsKey {
    NSString *currentGUID = self.deviceInfo.deviceId;
    return  currentGUID ? [NSString stringWithFormat:@"%@:OptOutAllowSystemEvents:%@", self.config.accountId, currentGUID] : nil;
}

- (void)_setCurrentUserOptOutStateFromStorage {

    NSString *legacyKey = [self _legacyOptOutKey];
    NSString *key = [self _optOutKey];
    if (!key) {
        CleverTapLogInternal(self.config.logLevel, @"Unable to set user optOut state from storage: storage key is nil");
        return;
    }
    BOOL optedOut = NO;
    if (self.config.isDefaultInstance) {
        optedOut = (BOOL) [CTPreferences getIntForKey:key withResetValue:[CTPreferences getIntForKey:legacyKey withResetValue:NO]];
    } else {
        optedOut = (BOOL) [CTPreferences getIntForKey:key withResetValue:NO];
    }
    CleverTapLogInternal(self.config.logLevel, @"Setting user optOut state from storage to: %@ for storageKey: %@", optedOut ? @"YES" : @"NO", key);
    self.currentUserOptedOut = optedOut;
    // Set "allow system events" to the opposite of optout for legacy cases where "allow system events" wont be cached.
    self.currentUserOptedOutAllowSystemEvents = !self.currentUserOptedOut;
    NSString *allowSystemEventsKey = [self _optOutAllowSystemEventsKey];
    if (!allowSystemEventsKey) {
        CleverTapLogInternal(self.config.logLevel, @"Unable to set user optOut-allowSystemEvents state from storage: storage key is nil");
        return;
    }
    self.currentUserOptedOutAllowSystemEvents = !optedOut;
    self.currentUserOptedOutAllowSystemEvents = (BOOL) [CTPreferences getIntForKey:allowSystemEventsKey withResetValue:!optedOut];
    CleverTapLogInternal(self.config.logLevel, @"Setting user optOut-allowSystemEvents state from storage to: %@ for storageKey: %@", self.currentUserOptedOutAllowSystemEvents ? @"YES" : @"NO", allowSystemEventsKey);
}

- (void)cacheGUIDSforProfile:(NSDictionary*)profileEvent {
    
    id<CTIdentityRepo> identityRepo = [CTIdentityRepoFactory getRepoForConfig:_config deviceInfo:_deviceInfo validationResultStack:_validationResultStack];
    
    // cache identifier:guid pairs
    for (NSString *key in profileEvent) {
        @try {
            if ([identityRepo isIdentity:key]) {
                NSString *identifier = [NSString stringWithFormat:@"%@", profileEvent[key]];
                CTLoginInfoProvider *loginInfoProvider = [[CTLoginInfoProvider alloc]initWithDeviceInfo:self.deviceInfo config:self.config];
                [loginInfoProvider cacheGUID:nil forKey:key andIdentifier:identifier];
            }
        } @catch (NSException *e) {
            // no-op
        }
    }
}

- (NSArray *)getConfigIdentifiers {
    // IF DEFAULT INSTANCE, GET KEYS FROM PLIST, ELSE GET FROM SETTER
    if (self.config.isDefaultInstance) {
        // ONLY ADD SUPPORTED KEYS
        NSArray *clevertapIdentifiers = [[NSBundle mainBundle].infoDictionary objectForKey:@"CleverTapIdentifiers"];
        NSPredicate *predicate = [NSPredicate predicateWithFormat:@"self IN %@", CLTAP_ALL_PROFILE_IDENTIFIER_KEYS];
        NSArray *result = [clevertapIdentifiers filteredArrayUsingPredicate:predicate];
        return result;
    }
    else {
        return self.config.identityKeys;
    }
}

- (BOOL)isProcessingLoginUserWithIdentifier:(NSString *)identifier {
    return identifier == nil ? NO : [self.processingLoginUserIdentifier isEqualToString:identifier];
}

- (void)_onUserLogin:(NSDictionary *)properties withCleverTapID:(NSString *)cleverTapID {
    
    // GET IDENTIFIER KEYS FROM CACHE, PLIST OR CONFIG
    if (!properties) return;
    NSString *currentGUID = [self profileGetCleverTapID];
    if (!currentGUID) return;
    
    NSString *cachedGUID;
    BOOL haveIdentifier = NO;
    CTLoginInfoProvider *loginInfoProvider = [[CTLoginInfoProvider alloc]initWithDeviceInfo:self.deviceInfo config:self.config];
    
    // check for valid identifier keys
    // use the first one we find
    id<CTIdentityRepo> identityRepo = [CTIdentityRepoFactory getRepoForConfig:_config deviceInfo:_deviceInfo validationResultStack:_validationResultStack];
    for (NSString *key in properties) {
        @try {
            if ([identityRepo isIdentity:key]) {
                id value = properties[key];
                NSString *identifier = [NSString stringWithFormat:@"%@", properties[key]];
                if ([value isKindOfClass:[NSNumber class]] ||
                    [value isKindOfClass:[NSString class]]) { // NSNumber also covers Boolean
                    identifier = [NSString stringWithFormat:@"%@", value];
                } else {
                    CleverTapLogDebug(self.config.logLevel, @"%@: onUserLogin: Aborting the operation. Non-primitive value for the identifier key = %@", self, key);
                    return;
                }
                if (identifier && [identifier length] > 0) {
                    haveIdentifier = YES;
                    cachedGUID = [loginInfoProvider getGUIDforKey:key andIdentifier:identifier];
                    if (cachedGUID) break;
                }
            }
        } @catch (NSException *e) {
            // no-op
        }
    }
    
    // if no identifier provided or there are no identified users on the device; just push on the current profile
    if (![self.deviceInfo isErrorDeviceID]) {
        if (!haveIdentifier || [loginInfoProvider isAnonymousDevice]) {
            CleverTapLogDebug(self.config.logLevel, @"%@: onUserLogin: either don't have identifier or device is anonymous, associating profile %@ with current user profile", self, properties);
            [self profilePush:properties];
            return;
        }
    }
    // if profile maps to current guid, push on current profile
    if (cachedGUID && [cachedGUID isEqualToString:currentGUID]) {
        CleverTapLogDebug(self.config.logLevel, @"%@: onUserLogin: profile %@ maps to current device id %@, using current user profile", self, properties, currentGUID);
        [self profilePush:properties];
        return;
    }
    // stringify the profile dict to use as a concurrent dupe key
    NSString *profileToString = [properties toJsonString];
    
    // as processing happens async block concurrent onUserLogin requests with the same profile, as our cache is set async
    if ([self isProcessingLoginUserWithIdentifier:profileToString]) {
        CleverTapLogInternal(self.config.logLevel, @"Already processing onUserLogin, will not process for profile: %@", properties);
        return;
    }
    
    // prevent dupes
    self.processingLoginUserIdentifier = profileToString;
    
    [self _asyncSwitchUser:properties withCachedGuid:cachedGUID andCleverTapID:cleverTapID forAction:kOnUserLoginAction];
}

- (void)_asyncSwitchUser:(NSDictionary *)properties withCachedGuid:(NSString *)cachedGUID andCleverTapID:(NSString *)cleverTapID forAction:(NSString*)action  {
    [self.dispatchQueueManager runSerialAsync:^{
        CleverTapLogDebug(self.config.logLevel, @"%@: async switching user with properties:  %@", action, properties);
        
        self.isUserSwitching = YES;
        
        // set OptOut to false for the old user
        self.currentUserOptedOut = NO;
        self.currentUserOptedOutAllowSystemEvents = YES;
        
        // unregister the push token on the current user
        [self pushDeviceTokenWithAction:CleverTapPushTokenUnregister];
        
        // clear any events in the queue
        [self clearQueue];

#if !CLEVERTAP_NO_INAPP_SUPPORT
        // Before the notification below. The content fetch manager drains its pending completions
        // there, and each of those closes an app-launch arbitration window — which displays the
        // winner it was holding. That winner was evaluated for the user being switched away from,
        // and the in-app display path has no identity check, so it would render for the new user.
        [self.inAppEvaluationManager discardAppLaunchedArbitration];
#endif

        [[self delegateManager] notifyDelegatesDeviceIdWillChange];
        
        // clear ARP and other context for the old user
        [self clearUserContext];
        
        [self.sessionManager resetSession];
        
        if (cachedGUID) {
            [self.deviceInfo forceUpdateDeviceID:cachedGUID];
            [self.cryptMigrator migrateCachedUserIfNeeded:cachedGUID];
        } else if (self.config.useCustomCleverTapId){
            [self.deviceInfo forceUpdateCustomDeviceID:cleverTapID];
        } else {
            [self.deviceInfo forceNewDeviceID];
        }
        
        // clear old profile data
        [self.localDataStore changeUser];
        
        [self recordDeviceErrors];
        
        self.isUserSwitching = NO;
        
        [[self delegateManager] notifyDelegatesDeviceIdDidChange:self.deviceInfo.deviceId];
        
        [self _setCurrentUserOptOutStateFromStorage];  // be sure to do this AFTER updating the GUID
        
#if !CLEVERTAP_NO_INBOX_SUPPORT
        [self _resetInbox];
#endif
        
#if !CLEVERTAP_NO_DISPLAY_UNIT_SUPPORT
        [self _resetDisplayUnit];
#endif
        
        [self _resetFeatureFlags];
        
        [self _resetProductConfig];
        
        [self _resetVars];
        // resetSession above closed the session. Open the new user's session before App Launched,
        // otherwise queueEvent: opens it and clears appLaunchProcessed again, so every later
        // recordEvent call keeps re-queueing forever.
        [self.sessionManager createSessionIfNeeded];
        
        // push data on reset profile
        [self recordAppLaunched:action];
        if (properties) {
            [self profilePush:properties];
        }
        [self pushDeviceTokenWithAction:CleverTapPushTokenRegister];
        [self notifyUserProfileInitialized];
    }];
}

- (void)_pushBaseProfile {
    [self.dispatchQueueManager runSerialAsync:^{
        NSMutableDictionary *profile = [[self.localDataStore generateBaseProfile] mutableCopy];
        NSMutableDictionary *event = [[NSMutableDictionary alloc] init];
        event[@"profile"] = profile;
        [self queueEvent:event withType:CleverTapEventTypeProfile];
    }];
}

#pragma mark - Public

#pragma mark Public API's For Multi Instance Implementations

+ (void)handlePushNotification:(NSDictionary*)notification openDeepLinksInForeground:(BOOL)openInForeground {
    CleverTapLogStaticDebug(@"Handling notification: %@", notification);
    NSString *accountId = (NSString *) notification[@"wzrk_acct_id"];
    // route to the right instance
    if (!_instances || [_instances count] <= 0 || !accountId) {
        [[self sharedInstance] _handlePushNotification:notification openDeepLinksInForeground:openInForeground];
        return;
    }
    for (CleverTap *instance in [_instances allValues]) {
        if ([accountId isEqualToString:instance.config.accountId]) {
            [instance _handlePushNotification:notification openDeepLinksInForeground:openInForeground];
            break;
        }
    }
}

#if !defined(CLEVERTAP_TVOS)
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability"
- (void)_handleWillPresentNotification:(UNNotification *)notification
                    withDefaultOptions:(UNNotificationPresentationOptions)defaultOptions
                     completionHandler:(void (^)(UNNotificationPresentationOptions))completionHandler {
    if (@available(iOS 10.0, *)) {
        if ([CTUIUtils runningInsideAppExtension]) {
            completionHandler(defaultOptions);
            return;
        }
        NSDictionary *userInfo = notification.request.content.userInfo;
        if (![self _isCTPushNotification:userInfo]) {
            completionHandler(defaultOptions);
            return;
        }
        BOOL silentInForeground = [userInfo[CLTAP_NOTIFICATION_SILENT_IN_FOREGROUND] boolValue];
        if (silentInForeground) {
            if (@available(iOS 14.0, *)) {
                completionHandler(UNNotificationPresentationOptionList);
            } else {
                completionHandler(UNNotificationPresentationOptionNone);
            }
        } else {
            completionHandler(defaultOptions);
        }
    } else {
        completionHandler(defaultOptions);
    }
}

+ (void)handleWillPresentNotification:(UNNotification *)notification
                   withDefaultOptions:(UNNotificationPresentationOptions)defaultOptions
                    completionHandler:(void (^)(UNNotificationPresentationOptions))completionHandler {
    if (@available(iOS 10.0, *)) {
        if ([CTUIUtils runningInsideAppExtension]) {
            completionHandler(defaultOptions);
            return;
        }
        NSDictionary *userInfo = notification.request.content.userInfo;
        id rawAccountId = userInfo[@"wzrk_acct_id"];
        NSString *accountId = [rawAccountId isKindOfClass:[NSString class]] ? rawAccountId : nil;

        CleverTap *targetInstance = nil;
        if (!_instances || [_instances count] <= 0 || !accountId) {
            targetInstance = [self sharedInstance];
        } else {
            for (CleverTap *instance in [_instances allValues]) {
                if ([accountId isEqualToString:instance.config.accountId]) {
                    targetInstance = instance;
                    break;
                }
            }
        }
        if (!targetInstance) {
            completionHandler(defaultOptions);
            return;
        }
        [targetInstance _handleWillPresentNotification:notification withDefaultOptions:defaultOptions completionHandler:completionHandler];
    } else {
        completionHandler(defaultOptions);
    }
}
#pragma clang diagnostic pop
#endif

+ (void)handleOpenURL:(NSURL*)url {
    if ([CTUIUtils runningInsideAppExtension]){
        CleverTapLogStaticDebug(@"handleOpenUrl is a no-op in an app extension.");
        return;
    }
    CleverTapLogStaticDebug(@"Handling open url: %@", url.absoluteString);
    NSDictionary *args = [CTUriHelper getQueryParameters:url andDecode:YES];
    NSString *accountId = args[@"wzrk_acct_id"];
    // if no accountId, default to the sharedInstance
    if (!accountId) {
        [[self sharedInstance] handleOpenURL:url sourceApplication:nil];
        return;
    }
    for (CleverTap *instance in [_instances allValues]) {
        if ([accountId isEqualToString:instance.config.accountId]) {
            [instance handleOpenURL:url sourceApplication:nil];
            break;
        }
    }
}


#pragma mark - Profile/Event/Session APIs

- (void)notifyApplicationLaunchedWithOptions:launchOptions {
    if ([CTUIUtils runningInsideAppExtension]) {
        CleverTapLogDebug(self.config.logLevel, @"%@: notifyApplicationLaunchedWithOptions is a no-op in an app extension.", self);
        return;
    }
    CleverTapLogInternal(self.config.logLevel, @"%@: Application launched with options: %@", self, launchOptions);
    [self _appEnteredForegroundWithLaunchingOptions:launchOptions];
}


#pragma mark - Device Network Info Reporting Handling
// public
- (void)enableDeviceNetworkInfoReporting:(BOOL)enabled {
    self.enableNetworkInfoReporting = enabled;
    // Radio, metered and lowData are only sent with reporting on, so nothing watches them before that.
    [self.deviceInfo setNetworkInfoUpdatesEnabled:enabled];
    [CTPreferences putInt:enabled forKey:[CTPreferences storageKeyWithSuffix:kNetworkInfoReportingKey config: self.config]];
}

// private
- (void)_setDeviceNetworkInfoReportingFromStorage {
    BOOL enabled = NO;
    if (self.config.isDefaultInstance) {
        enabled = (BOOL) [CTPreferences getIntForKey:[CTPreferences storageKeyWithSuffix:kNetworkInfoReportingKey config: self.config] withResetValue:[CTPreferences getIntForKey:kNetworkInfoReportingKey withResetValue:NO]];
    } else {
        enabled = (BOOL) [CTPreferences getIntForKey:[CTPreferences storageKeyWithSuffix:kNetworkInfoReportingKey config: self.config] withResetValue:NO];
    }
    CleverTapLogInternal(self.config.logLevel, @"%@: Setting device network info reporting state from storage to: %@", self, enabled ? @"YES" : @"NO");
    [self enableDeviceNetworkInfoReporting:enabled];
}


#pragma mark - Profile API

- (void)setOptOut:(BOOL)enabled {
    [self setOptOut:enabled allowSystemEvents:!enabled];
}

- (void)setOptOut:(BOOL)enabled allowSystemEvents:(BOOL)allowSystemEvents {
    [self.dispatchQueueManager runSerialAsync:^{
        CleverTapLogDebug(self.config.logLevel,
                          @"%@: User: %@ OptOut set to: %@, allowSystemEvents set to: %@",
                          self, self.deviceInfo.deviceId,
                          enabled ? @"YES" : @"NO",
                          allowSystemEvents ? @"YES" : @"NO");
        
        // setOptOut = false, allowSystemEvents = false
        BOOL resolvedAllowSystemEvents = !enabled || allowSystemEvents;

        NSDictionary *profile = @{
            CLTAP_OPTOUT: @(enabled),
            CLTAP_ALLOW_SYSTEM_EVENTS: @(resolvedAllowSystemEvents)
        };
        if (enabled) {
            // We set currentUserOptedOut as NO to unblock the profile push when a change in AllowSystemEvents needs to be pushed to profile
            if (self.currentUserOptedOutAllowSystemEvents != resolvedAllowSystemEvents) {
                self.currentUserOptedOut = NO;
            }
            [self profilePush:profile];
            self.currentUserOptedOut = enabled;  // if opting out set this after processing the profile event that updates the server optOut state
            self.currentUserOptedOutAllowSystemEvents = resolvedAllowSystemEvents;
        } else {
            self.currentUserOptedOut = enabled;  // if opting back in set this before processing the profile event that updates the server optOut state
            self.currentUserOptedOutAllowSystemEvents = resolvedAllowSystemEvents;
            [self profilePush:profile];
        }
        NSString *key = [self _optOutKey];
        if (!key) {
            CleverTapLogInternal(self.config.logLevel, @"unable to store user optOut, optOutKey is nil");
            return;
        }
        [CTPreferences putInt:enabled forKey:key];
        
        NSString *allowSystemEventsKey = [self _optOutAllowSystemEventsKey];
        if (!allowSystemEventsKey) {
            CleverTapLogInternal(self.config.logLevel, @"unable to store user optOut-allowSystemEventsKey, optOut-allowSystemEventsKey is nil");
            return;
        }
        [CTPreferences putInt:resolvedAllowSystemEvents forKey:allowSystemEventsKey];
    }];
}

- (void)setOffline:(BOOL)offline {
    _offline = offline;
    if (_offline) {
        CleverTapLogDebug(self.config.logLevel, @"%@: offline is enabled, won't send queue", self);
    } else {
        CleverTapLogDebug(self.config.logLevel, @"%@: offline is disabled, send queue", self);
        [self flushQueue];
    }
}
- (BOOL)offline {
    return _offline;
}
- (void)onUserLogin:(NSDictionary *_Nonnull)properties {
    [self _onUserLogin:properties withCleverTapID:nil];
}

- (void)onUserLogin:(NSDictionary *_Nonnull)properties withCleverTapID:(NSString *_Nonnull)cleverTapID {
    [self _onUserLogin:properties withCleverTapID:cleverTapID];
}

- (void)profilePush:(NSDictionary *)properties {
    [self.dispatchQueueManager runSerialAsync:^{
        [CTProfileBuilder build:properties completionHandler:^(NSDictionary *customFields, NSDictionary *systemFields, NSArray<CTValidationResult*>*errors) {
            NSMutableDictionary *profile = [[self.localDataStore generateBaseProfile] mutableCopy];
            if (systemFields) {
                CleverTapLogInternal(self.config.logLevel, @"%@: Constructed system profile: %@", self, systemFields);
                [profile addEntriesFromDictionary:systemFields];
            }
            if (customFields) {
                CleverTapLogInternal(self.config.logLevel, @"%@: Constructed custom profile: %@", self, customFields);
                [profile addEntriesFromDictionary:customFields];
            }
            [self cacheGUIDSforProfile:profile];

            NSMutableDictionary *event = [[NSMutableDictionary alloc] init];
            event[@"profile"] = profile;
            
            CTFlattenedEventData *flattenedData = [self getFlattenedProfileChanges:profile command: CTProfileOperationUpdate];
            [self queueEvent:event withType:CleverTapEventTypeProfile flattenedEventData:flattenedData];
            
            if (errors) {
                [self.validationResultStack pushValidationResults:errors];
            }
        }];
    }];
}

- (NSString *)profileGetCleverTapID {
    return self.deviceInfo.deviceId;
}

- (id)profileGetLocalValues:(NSString *)propertyName {
    return [self.localDataStore getProfileFieldForKey:propertyName];
}

- (NSString *)getAccountID {
    return self.config.accountId;
}

- (NSString *)profileGetCleverTapAttributionIdentifier {
    return self.deviceInfo.deviceId;
}

- (id)getProperty:(NSString *)propertyName {
    return [self profileGet:propertyName];
}

- (id)profileGet:(NSString *)propertyName {
    if (!self.config.enablePersonalization) {
        return nil;
    }
    return [self.localDataStore getProfileFieldForKey:propertyName];
}

- (void)profileRemoveValueForKey:(NSString *)key {
    [self.dispatchQueueManager runSerialAsync:^{
        [CTProfileBuilder buildRemoveValueForKey:key completionHandler:^(NSDictionary *customFields, NSDictionary *systemFields, NSArray<CTValidationResult*>*errors) {
            if (customFields && [[customFields allKeys] count] > 0) {
                NSMutableDictionary *profile = [[self.localDataStore generateBaseProfile] mutableCopy];
                NSString* _key = [customFields allKeys][0];
                CleverTapLogInternal(self.config.logLevel, @"%@: removing key %@ from profile", self, _key);
                [profile addEntriesFromDictionary:customFields];
                
                NSMutableDictionary *event = [[NSMutableDictionary alloc] init];
                event[@"profile"] = profile;
                
                CTFlattenedEventData *flattenedData = [self getFlattenedProfileChanges:kCLTAP_DELETE_MARKER withKey:_key command:CTProfileOperationDelete]?: CTFlattenedEventData.noData;
                [self queueEvent:event withType:CleverTapEventTypeProfile flattenedEventData:flattenedData];
            }
            if (errors) {
                [self.validationResultStack pushValidationResults:errors];
            }
        }];
    }];
}

- (void)profileSetMultiValues:(NSArray<NSString *> *)values forKey:(NSString *)key {
    [CTProfileBuilder buildSetMultiValues:values forKey:key
                           localDataStore:self.localDataStore
                        completionHandler:^(NSDictionary *customFields, NSArray *updatedMultiValue, NSArray<CTValidationResult*>*errors) {
        [self _handleMultiValueProfilePush:customFields operation:CTProfileOperationSet updatedMultiValue:updatedMultiValue errors:errors];
    }];
}

- (void)profileAddMultiValue:(NSString *)value forKey:(NSString *)key {
    [CTProfileBuilder buildAddMultiValue:value forKey:key
                          localDataStore:self.localDataStore
                       completionHandler:^(NSDictionary *customFields, NSArray *updatedMultiValue, NSArray<CTValidationResult*>*errors) {
        [self _handleMultiValueProfilePush:customFields operation:CTProfileOperationAdd updatedMultiValue:updatedMultiValue errors:errors];
    }];
}

- (void)profileAddMultiValues:(NSArray<NSString *> *)values forKey:(NSString *)key {
    [CTProfileBuilder buildAddMultiValues:values forKey:key
                           localDataStore:self.localDataStore
                        completionHandler:^(NSDictionary *customFields, NSArray *updatedMultiValue, NSArray<CTValidationResult*>*errors) {
        [self _handleMultiValueProfilePush:customFields operation:CTProfileOperationAdd updatedMultiValue:updatedMultiValue errors:errors];
    }];
}

- (void)profileRemoveMultiValue:(NSString *)value forKey:(NSString *)key {
    [CTProfileBuilder buildRemoveMultiValue:value forKey:key
                             localDataStore:self.localDataStore
                          completionHandler:^(NSDictionary *customFields, NSArray *updatedMultiValue, NSArray<CTValidationResult*>*errors) {
        [self _handleMultiValueProfilePush:customFields operation:CTProfileOperationArrayRemove updatedMultiValue:updatedMultiValue errors:errors];
    }];
}

- (void)profileRemoveMultiValues:(NSArray<NSString *> *)values forKey:(NSString *)key {
    [CTProfileBuilder buildRemoveMultiValues:values forKey:key
                              localDataStore:self.localDataStore completionHandler:^(NSDictionary *customFields, NSArray *updatedMultiValue, NSArray<CTValidationResult*>*errors) {
        [self _handleMultiValueProfilePush:customFields operation:CTProfileOperationArrayRemove updatedMultiValue:updatedMultiValue errors:errors];
    }];
}

- (void)profileIncrementValueBy:(NSNumber* _Nonnull)value forKey:(NSString *_Nonnull)key {
    [CTProfileBuilder buildIncrementValueBy:value forKey:key
                             localDataStore:_localDataStore
                          completionHandler:^(NSDictionary *_Nullable operatorDict, NSArray<CTValidationResult *> *_Nullable errors) {
        [self _handleIncrementDecrementProfilePushForKey:key value:value operatorDict:operatorDict operation:CTProfileOperationIncrement errors:errors];
    }];
}

- (void)profileDecrementValueBy:(NSNumber* _Nonnull)value forKey:(NSString *_Nonnull)key {
    [CTProfileBuilder buildDecrementValueBy: value forKey: key
                             localDataStore: _localDataStore
                          completionHandler: ^(NSDictionary *_Nullable operatorDict, NSArray<CTValidationResult *> *_Nullable errors) {
        [self _handleIncrementDecrementProfilePushForKey:key value:value operatorDict:operatorDict operation:CTProfileOperationDecrement errors:errors];
    }];
}


#pragma mark - Private Profile API

- (void)_handleIncrementDecrementProfilePushForKey:(NSString*)key value:(NSNumber *_Nonnull)value operatorDict:(NSDictionary *)operatorDict operation:(CTProfileOperation)operation errors:(NSArray<CTValidationResult*>*)errors {
    if (errors) {
        [self.validationResultStack pushValidationResults:errors];
        return;
    }
    
    if (!operatorDict || (operatorDict && [[operatorDict allKeys] count] == 0)) {
        CleverTapLogInternal(self.config.logLevel, @"Failed to initialise an operator dictionary");
        return;
    }
    
    NSMutableDictionary *profile = [[self.localDataStore generateBaseProfile] mutableCopy];
    [profile addEntriesFromDictionary:operatorDict];
    CleverTapLogInternal(self.config.logLevel, @"Created Increment/ Decrement profile push: %@", operatorDict);
    
    NSMutableDictionary *event = [[NSMutableDictionary alloc] init];
    event[@"profile"] = profile;
    CTFlattenedEventData *flattenedData = [self getFlattenedProfileChanges:value withKey:key command:operation];
    [self queueEvent:event withType:CleverTapEventTypeProfile flattenedEventData:flattenedData];
}

- (void)_handleMultiValueProfilePush:(NSDictionary*)customFields operation:(CTProfileOperation)operation updatedMultiValue:(NSArray*)updatedMultiValue errors:(NSArray<CTValidationResult*>*)errors {
    if (customFields && [[customFields allKeys] count] > 0) {
        NSMutableDictionary *profile = [[self.localDataStore generateBaseProfile] mutableCopy];
        NSString* _key = [customFields allKeys][0];
        CleverTapLogInternal(self.config.logLevel, @"Created multi-value profile push: %@", customFields);
        [profile addEntriesFromDictionary:customFields];
        CTFlattenedEventData *flattenedData;
        if (operation == CTProfileOperationDelete) {
            flattenedData = [self getFlattenedProfileChanges:kCLTAP_DELETE_MARKER withKey:_key command:operation];
        } else {
            flattenedData = [self getFlattenedProfileChanges:updatedMultiValue withKey:_key command:operation];
        }
        NSMutableDictionary *event = [[NSMutableDictionary alloc] init];
        event[@"profile"] = profile;
        [self queueEvent:event withType:CleverTapEventTypeProfile flattenedEventData:flattenedData];
    }
    if (errors) {
        [self.validationResultStack pushValidationResults:errors];
    }
}

- (nullable CTFlattenedEventData *)getFlattenedEventProperties:(NSDictionary *)properties {
    return [CTFlattenedEventData eventProperties:[CTDataFlattener flatten:properties]];
}

- (nullable CTFlattenedEventData *)getFlattenedProfileChanges:(id)originalValues
                                                      withKey:(NSString *)key
                                                      command:(CTProfileOperation)operation {
   
    NSDictionary<NSString *, id> *profileChanges = [self.localDataStore processProfileTree:key value:originalValues command: operation];
    if (!profileChanges) {
        return nil;
    }
    return [CTFlattenedEventData profileChanges:profileChanges];
}
- (nullable CTFlattenedEventData *)getFlattenedProfileChanges:(NSDictionary *)originalValues command:(CTProfileOperation)operation {
    NSDictionary<NSString *, id> *profileChanges = [self.localDataStore processProfileTreeWithJson:originalValues operation:operation];
    if (!profileChanges) {
        return nil;
    }
    return [CTFlattenedEventData profileChanges:profileChanges];
}

#pragma mark - User Action Events API

- (void)recordEvent:(NSString *)event {
    [self.dispatchQueueManager runSerialAsync:^{
        [CTEventBuilder build:event completionHandler:^(NSDictionary *event, NSArray<CTValidationResult*>*errors) {
            if (event) {
                [self queueEvent:event withType:CleverTapEventTypeRaised];
            }
            if (errors) {
                [self.validationResultStack pushValidationResults:errors];
            }
        }];
    }];
}

- (void)recordEvent:(NSString *)event withProps:(NSDictionary *)properties {
    [self.dispatchQueueManager runSerialAsync:^{
        [CTEventBuilder build:event withEventActions:properties completionHandler:^(NSDictionary *event, NSArray<CTValidationResult*>*errors) {
            NSDictionary *evtData = event[CLTAP_EVENT_DATA];
            CTFlattenedEventData *flattenedData = [self getFlattenedEventProperties:evtData];
            if (event) {
                [self queueEvent:event withType:CleverTapEventTypeRaised flattenedEventData:flattenedData];
            }
            if (errors) {
                [self.validationResultStack pushValidationResults:errors];
            }
        }];
    }];
}

- (void)recordChargedEventWithDetails:(NSDictionary *)chargeDetails andItems:(NSArray *)items {
    [self.dispatchQueueManager runSerialAsync:^{
        [CTEventBuilder buildChargedEventWithDetails:chargeDetails andItems:items completionHandler:^(NSDictionary *event, NSArray<CTValidationResult*>*errors) {
            if (event) {
                [self queueEvent:event withType:CleverTapEventTypeRaised];
            }
            if (errors) {
                [self.validationResultStack pushValidationResults:errors];
            }
        }];
    }];
}

- (void)recordErrorWithMessage:(NSString *)message andErrorCode:(int)code {
    [self.dispatchQueueManager runSerialAsync:^{
        NSString *currentVCName = self.currentViewControllerName ? self.currentViewControllerName : @"Unknown";
        // The header marks message as nonnull. A caller can still pass nil.
        // A nil value in the dictionary below raises an exception.
        // This block runs on a background queue. The exception reaches no caller.
        // The app stops instead. The fallback value is the one Location already uses.
        NSString *errorMessage = message ? message : @"Unknown";

        [self recordEvent:@"Error Occurred" withProps:@{
            @"Error Message" : errorMessage,
            @"Error Code" : @(code),
            @"Location" : currentVCName
        }];
    }];
}

- (void)recordScreenView:(NSString *)screenName {
    if ([CTUIUtils runningInsideAppExtension]) {
        CleverTapLogDebug(self.config.logLevel, @"%@: recordScreenView is a no-op in an app extension.", self);
        return;
    }
    self.isAppForeground = YES;
    if (!screenName) {
        self.currentViewControllerName = nil;
        return;
    }
    // skip dupes
    if (self.currentViewControllerName && [self.currentViewControllerName isEqualToString:screenName]) {
        return;
    }
    CleverTapLogInternal(self.config.logLevel, @"%@: screen changed: %@", self, screenName);
    if (self.currentViewControllerName == nil && self.sessionManager.screenCount == 1) {
        self.sessionManager.screenCount--;
    }
    self.currentViewControllerName = screenName;
    self.sessionManager.screenCount++;
    
    [self recordPageEventWithExtras:nil];
}

- (void)recordNotificationViewedEventWithData:(id _Nonnull)notificationData {
    [self _recordPushNotificationEvent:NO forNotification:notificationData];
}

- (void)recordNotificationClickedEventWithData:(id)notificationData {
    [self _recordPushNotificationEvent:YES forNotification:notificationData];
}

- (void)_recordPushNotificationEvent:(BOOL)clicked forNotification:(id)notificationData {
#if !defined(CLEVERTAP_TVOS)
    NSDictionary *notification = [self getNotificationDictionary:notificationData];
    if (notification) {
        [self.dispatchQueueManager runSerialAsync:^{
            [CTEventBuilder buildPushNotificationEvent:clicked forNotification:notification completionHandler:^(NSDictionary *event, NSArray<CTValidationResult*>*errors) {
                if (event) {
                    self.wzrkParams = [event[CLTAP_EVENT_DATA] copy];
                    [self queueEvent:event withType: clicked ? CleverTapEventTypeRaised : CleverTapEventTypeNotificationViewed];
                };
                if (errors) {
                    [self.validationResultStack pushValidationResults:errors];
                }
            }];
        }];
    }
#endif
}

- (NSTimeInterval)eventGetFirstTime:(NSString *)event {
    
    if (!self.config.enablePersonalization) {
        return -1;
    }
    return [self.localDataStore getFirstTimeForEvent:event];
}

- (NSTimeInterval)eventGetLastTime:(NSString *)event {
    
    if (!self.config.enablePersonalization) {
        return -1;
    }
    return [self.localDataStore getLastTimeForEvent:event];
}

- (int)eventGetOccurrences:(NSString *)event {
    
    if (!self.config.enablePersonalization) {
        return -1;
    }
    return [self.localDataStore getOccurrencesForEvent:event];
}

- (NSDictionary *)userGetEventHistory {
    
    if (!self.config.enablePersonalization) {
        return nil;
    }
    return [self.localDataStore getEventHistory];
}

- (CleverTapEventDetail *)eventGetDetail:(NSString *)event {
    
    if (!self.config.enablePersonalization) {
        return nil;
    }
    return [self.localDataStore getEventDetail:event];
}

#pragma mark - User Event Log Methods

- (int)getUserEventLogCount:(NSString *)eventName {
    if (!self.config.enablePersonalization) {
        return -1;
    }
    return [self.localDataStore readUserEventLogCount:eventName];
}

- (CleverTapEventDetail *)getUserEventLog:(NSString *)eventName {
    if (!self.config.enablePersonalization) {
        return nil;
    }
    return [self.localDataStore readUserEventLog:eventName];
}

- (NSDictionary *)getUserEventLogHistory {
    if (!self.config.enablePersonalization) {
        return nil;
    }
    return [self.localDataStore readUserEventLogs];
}

- (int)getUserAppLaunchCount {
    return [self getUserEventLogCount:CLTAP_APP_LAUNCHED_EVENT];
}

- (NSTimeInterval)getUserLastVisitTs {
    return self.userLastVisitTs;
}

#pragma mark - Session API

- (NSTimeInterval)sessionGetTimeElapsed {
    long current = self.sessionManager.sessionId;
    return (int) [[[NSDate alloc] init] timeIntervalSince1970] - current;
}

- (CleverTapUTMDetail *)sessionGetUTMDetails {
    CleverTapUTMDetail *d = [[CleverTapUTMDetail alloc] init];
    d.source = self.sessionManager.source;
    d.medium = self.sessionManager.medium;
    d.campaign = self.sessionManager.campaign;
    return d;
}

- (int)userGetTotalVisits {
    return [self eventGetOccurrences:CLTAP_APP_LAUNCHED_EVENT];
}

- (int)userGetScreenCount {
    return self.sessionManager.screenCount;
}

- (NSTimeInterval)userGetPreviousVisitTime {
    return self.lastAppLaunchedTime;
}


# pragma mark - Push Notifications

- (void)setPushToken:(NSData *)pushToken {
    if ([CTUIUtils runningInsideAppExtension]){
        CleverTapLogDebug(self.config.logLevel, @"%@: setPushToken is a no-op in an app extension.", self);
        return;
    }
    NSString *deviceTokenString = [CTUtils deviceTokenStringFromData:pushToken];
    [self setPushTokenAsString:deviceTokenString];
}

- (void)setPushTokenAsString:(NSString *)pushTokenString {
    if ([CTUIUtils runningInsideAppExtension]){
        CleverTapLogDebug(self.config.logLevel, @"%@: setPushTokenAsString is a no-op in an app extension.", self);
        return;
    }
    if (self.config.analyticsOnly) {
        CleverTapLogDebug(self.config.logLevel,@"%@ is analyticsOnly, not registering APNs device token %@", self, pushTokenString);
        return;
    }
    CleverTapLogDebug(self.config.logLevel, @"%@: registering APNs device token %@", self, pushTokenString);
    [self storeDeviceToken:pushTokenString];
    [self pushDeviceToken:pushTokenString forRegisterAction:CleverTapPushTokenRegister];
}

- (void)handleNotificationWithData:(id)data {
    if ([CTUIUtils runningInsideAppExtension]){
        CleverTapLogDebug(self.config.logLevel, @"%@: handleNotificationWithData is a no-op in an app extension.", self);
        return;
    }
    [self handleNotificationWithData:data openDeepLinksInForeground:NO];
}

- (void)handleNotificationWithData:(id)data openDeepLinksInForeground:(BOOL)openInForeground {
    if ([CTUIUtils runningInsideAppExtension]){
        CleverTapLogDebug(self.config.logLevel, @"%@: handleNotificationWithData is a no-op in an app extension.", self);
        return;
    }
    [self _handlePushNotification:data openDeepLinksInForeground:openInForeground];
}

- (BOOL)isCleverTapNotification:(NSDictionary *)payload {
    return [self _isCTPushNotification:payload];
}


# pragma mark - Referrer Tracking

- (void)handleOpenURL:(NSURL *)url sourceApplication:(NSString *)sourceApplication {
    if ([CTUIUtils runningInsideAppExtension]){
        CleverTapLogDebug(self.config.logLevel, @"%@: handleOpenUrl is a no-op in an app extension.", self);
        return;
    }
    CleverTapLogDebug(self.config.logLevel, @"%@: handling open URL %@", self, url.absoluteString);
    NSString *URLString = [url absoluteString];
    if (URLString != nil) {
        [self _pushDeepLink:URLString withSourceApp:sourceApplication];
    }
}

- (void)pushInstallReferrerSource:(NSString *)source
                           medium:(NSString *)medium
                         campaign:(NSString *)campaign {
    if ([CTUIUtils runningInsideAppExtension]){
        CleverTapLogDebug(self.config.logLevel, @"%@: pushInstallReferrerSource:medium:campaign is a no-op in an app extension.", self);
        return;
    }
    if (!source && !medium && !campaign) return;
    
    @synchronized (self) {
        long installStatus = 0;
        if (self.config.isDefaultInstance) {
            installStatus = [CTPreferences getIntForKey:[CTPreferences storageKeyWithSuffix:@"install_referrer_status" config: self.config] withResetValue:[CTPreferences getIntForKey:@"install_referrer_status" withResetValue:0]];
        } else {
            installStatus = [CTPreferences getIntForKey:[CTPreferences storageKeyWithSuffix:@"install_referrer_status" config: self.config] withResetValue:0];
        }
        if (installStatus == 1) {
            CleverTapLogInternal(self.config.logLevel, @"%@: Install referrer has already been set. Will not overwrite", self);
            return;
        }
        [CTPreferences putInt:1 forKey:[CTPreferences storageKeyWithSuffix:@"install_referrer_status" config: self.config]];
    }
    @try {
        if (source) source = [CTUtils urlEncodeString:source];
        if (medium) medium = [CTUtils urlEncodeString:medium];
        if (campaign) campaign = [CTUtils urlEncodeString:campaign];
        
        NSString *uriStr = @"wzrk://track?install=true";
        
        if (source) uriStr = [uriStr stringByAppendingFormat:@"&utm_source=%@", source];
        if (medium) uriStr = [uriStr stringByAppendingFormat:@"&utm_medium=%@", medium];
        if (campaign) uriStr = [uriStr stringByAppendingFormat:@"&utm_campaign=%@", campaign];
        
        [self _pushDeepLink:uriStr withSourceApp:nil andInstall:true];
    } @catch (NSException *e) {
        // no-op
    }
}


#pragma mark - Admin

- (void)setLibrary:(NSString *)name {
    self.deviceInfo.library = name;
}

// Keys generateAppFields writes itself. Keep in sync with it.
+ (NSSet<NSString *> *)reservedAppFieldKeys {
    static NSSet<NSString *> *keys;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        keys = [NSSet setWithArray:@[
            CLTAP_APP_VERSION, @"Build", CLTAP_SDK_VERSION, @"Model", CLTAP_LATITUDE, CLTAP_LONGITUDE, @"Make",
            CLTAP_OS_VERSION, CLTAP_CARRIER, @"useIP", CLTAP_NETWORK_TYPE, CLTAP_CONNECTED_TO_WIFI, @"metered",
            @"lowData", @"ifaA", @"ifv", [kMultiUserPrefix stringByAppendingString:@"ifv"], @"appex", @"OS",
            @"wdt", @"hgt", @"cc", @"lib", @"locale", @"sslpin", @"proxyDomain", @"spikyProxyDomain", @"wv_init",
            @"dt", @"lowPower", @"thermal", @"darkMode", @"textSize", @"reduceMotion", @"pushStatus", @"batt",
            @"chg", @"ram", @"cpu", @"boldText",
            // Added to af by CTInAppFCManager, which does not replace a value that is already there.
            @"LIAMC"
        ]];
    });
    return keys;
}

- (void)setCustomSdkVersion:(NSString *)name version:(int)version {
    // A custom version with a built-in key's name would be sent as that field whenever the SDK leaves it out.
    if (!name || [[CleverTap reservedAppFieldKeys] containsObject:name]) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Ignoring custom SDK version for reserved app field key %@", self, name);
        return;
    }
    @synchronized ([CleverTap class]) {
        if (!auxiliarySdkVersions) {
            auxiliarySdkVersions = [NSMutableDictionary new];
        }
        auxiliarySdkVersions[name] = @(version);
    }
}

- (void)setLocale:(NSLocale *)locale
{
    _locale = locale;
}

+ (void)setDebugLevel:(int)level {
    [CTLogger setDebugLevel:level];
    if (_defaultInstanceConfig) {
        CleverTap *sharedInstance = [CleverTap sharedInstance];
        if (sharedInstance) {
            sharedInstance.config.logLevel = level;
        }
    }
}

+ (CleverTapLogLevel)getDebugLevel {
    return (CleverTapLogLevel)[CTLogger getDebugLevel];
}

+ (void)changeCredentialsWithAccountID:(NSString *)accountID andToken:(NSString *)token {
    [self _setCredentialsWithAccountID:accountID token:token region:nil];
}

+ (void)changeCredentialsWithAccountID:(NSString *)accountID token:(NSString *)token region:(NSString *)region {
    [self _setCredentialsWithAccountID:accountID token:token region:region];
}

+ (void)setCredentialsWithAccountID:(NSString *)accountID andToken:(NSString *)token {
    [self _setCredentialsWithAccountID:accountID token:token region:nil];
}

+ (void)setCredentialsWithAccountID:(NSString *)accountID token:(NSString *)token region:(NSString *)region {
    [self _setCredentialsWithAccountID:accountID token:token region:region];
}

+ (void)setCredentialsWithAccountID:(NSString *)accountID token:(NSString *)token proxyDomain:(NSString *)proxyDomain {
    [self _setCredentialsWithAccountID:accountID token:token proxyDomain:proxyDomain];
    [_plistInfo setCredentialsWithAccountID:accountID token:token proxyDomain:proxyDomain];
}

+ (void)setCredentialsWithAccountID:(NSString *)accountID token:(NSString *)token proxyDomain:(NSString *)proxyDomain spikyProxyDomain:(NSString *)spikyProxyDomain {
    [self _setCredentialsWithAccountID:accountID token:token proxyDomain:proxyDomain];
    
    NSString *finalSpikyProxyDomain;
    if (spikyProxyDomain != nil && ![spikyProxyDomain isEqualToString:@""]) {
        finalSpikyProxyDomain = [spikyProxyDomain stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (finalSpikyProxyDomain.length <= 0) {
            finalSpikyProxyDomain = nil;
        }
    }
    [_plistInfo setCredentialsWithAccountID:accountID token:token proxyDomain:proxyDomain spikyProxyDomain:finalSpikyProxyDomain];
}

+ (void)setCredentialsWithAccountID:(NSString *)accountID token:(NSString *)token proxyDomain:(NSString *)proxyDomain spikyProxyDomain:(NSString *)spikyProxyDomain handshakeDomain:(NSString *)handshakeDomain {
    [self _setCredentialsWithAccountID:accountID token:token proxyDomain:proxyDomain];
    
    NSString *finalSpikyProxyDomain;
    if (spikyProxyDomain != nil && ![spikyProxyDomain isEqualToString:@""]) {
        finalSpikyProxyDomain = [spikyProxyDomain stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (finalSpikyProxyDomain.length <= 0) {
            finalSpikyProxyDomain = nil;
        }
    }
    [_plistInfo setCredentialsWithAccountID:accountID token:token proxyDomain:proxyDomain spikyProxyDomain:finalSpikyProxyDomain handshakeDomain:handshakeDomain];
}

+ (void)enablePersonalization {
    [self setPersonalizationEnabled:true];
}

+ (void)disablePersonalization {
    [self setPersonalizationEnabled:false];
}

+ (void)setPersonalizationEnabled:(BOOL)enabled {
    [CTPreferences putInt:enabled forKey:kWR_KEY_PERSONALISATION_ENABLED];
}

+ (BOOL)isPersonalizationEnabled {
    return (BOOL) [CTPreferences getIntForKey:kWR_KEY_PERSONALISATION_ENABLED withResetValue:YES];
}

- (void)setLocationForGeofences:(CLLocationCoordinate2D)location withPluginVersion:(NSString *)version {
    if (version) {
        _gfSDKVersion = version;
    }
    _geofenceLocation = YES;
    [self setLocation:location];
}

+ (void)setLocation:(CLLocationCoordinate2D)location {
    [[self sharedInstance] setLocation:location];
}

- (void)setLocation:(CLLocationCoordinate2D)location {
    self.userSetLocation = location;
}

- (void)setGeofenceLocation:(BOOL)geofenceLocation {
    _geofenceLocation = geofenceLocation;
}

- (BOOL)geofenceLocation {
    return _geofenceLocation;
}

#pragma clang diagnostic pop


#pragma mark - Delegates

#pragma mark CleverTap Sync Delegate Implementation

- (void)setSyncDelegate:(id <CleverTapSyncDelegate>)delegate {
    if (delegate && [delegate conformsToProtocol:@protocol(CleverTapSyncDelegate)]) {
        _syncDelegate = delegate;
    } else {
        CleverTapLogDebug(self.config.logLevel, @"%@: CleverTap Sync Delegate does not conform to the CleverTapSyncDelegate protocol", self);
    }
}

- (id<CleverTapSyncDelegate>)syncDelegate {
    return _syncDelegate;
}


#pragma mark  CleverTap URL Delegate Getter and Setter

- (void)setUrlDelegate:(id <CleverTapURLDelegate>)delegate {
    if (delegate && [delegate conformsToProtocol:@protocol(CleverTapURLDelegate)]) {
        _urlDelegate = delegate;
    } else {
        CleverTapLogDebug(self.config.logLevel, @"%@: CleverTap URL Delegate does not conform to the CleverTapURLDelegate protocol", self);
    }
}

- (id<CleverTapURLDelegate>)urlDelegate {
    return _urlDelegate;
}


#pragma mark CleverTap Push Notification Delegate Implementation

- (void)setPushNotificationDelegate:(id<CleverTapPushNotificationDelegate>)delegate {
    if ([CTUIUtils runningInsideAppExtension]){
        CleverTapLogDebug(self.config.logLevel, @"%@: setPushNotificationDelegate is a no-op in an app extension.", self);
        return;
    }
    if (delegate && [delegate conformsToProtocol:@protocol(CleverTapPushNotificationDelegate)]) {
        _pushNotificationDelegate = delegate;
    } else {
        CleverTapLogDebug(self.config.logLevel, @"%@: CleverTap PushNotification Delegate does not conform to the CleverTapPushNotificationDelegate protocol", self);
    }
}

- (id<CleverTapPushNotificationDelegate>)pushNotificationDelegate {
    return _pushNotificationDelegate;
}


#pragma mark CleverTap InApp Notification Delegate Implementation
#if !CLEVERTAP_NO_INAPP_SUPPORT
- (void)setInAppNotificationDelegate:(id <CleverTapInAppNotificationDelegate>)delegate {
    [self.inAppDisplayManager setInAppNotificationDelegate:delegate];
}

- (id<CleverTapInAppNotificationDelegate>)inAppNotificationDelegate {
    return self.inAppDisplayManager.inAppNotificationDelegate;
}

- (void)fetchInApps:(CleverTapFetchInAppsBlock _Nullable)block {
    self.fetchInAppsBlock = block;
    [self queueEvent:@{CLTAP_EVENT_NAME: CLTAP_WZRK_FETCH_EVENT, CLTAP_EVENT_DATA: @{@"t": @5}} withType:CleverTapEventTypeFetch];
}

- (void)fetchInactionInApps:(NSString *)inAppId {
    NSNumber *campaignId = @([inAppId integerValue]);
    CleverTapLogDebug(self.config.logLevel, @"Fetching in-action in-app content for targetId: %@", inAppId);
    NSDictionary *eventData = @{
        @"t": @(6),
        @"tgtId": campaignId
    };
    [self queueEvent:@{CLTAP_EVENT_NAME: CLTAP_WZRK_FETCH_EVENT, CLTAP_EVENT_DATA: eventData} withType:CleverTapEventTypeFetch];
}
#endif

#pragma mark - Event API

- (NSTimeInterval)getFirstTime:(NSString *)event {
    return [self eventGetFirstTime:event];
}

- (NSTimeInterval)getLastTime:(NSString *)event {
    return [self eventGetLastTime:event];
}

- (int)getOccurrences:(NSString *)event {
    return [self eventGetOccurrences:event];
}

- (NSDictionary *)getHistory {
    return [self userGetEventHistory];
}

- (CleverTapEventDetail *)getEventDetail:(NSString *)event {
    return [self eventGetDetail:event];
}

#pragma mark - Session API

- (NSTimeInterval)getTimeElapsed {
    return [self sessionGetTimeElapsed];
}

- (int)getTotalVisits {
    return [self userGetTotalVisits];
}

- (int)getScreenCount {
    return [self userGetScreenCount];
}

- (NSTimeInterval)getPreviousVisitTime {
    return [self userGetPreviousVisitTime];
}

- (CleverTapUTMDetail *)getUTMDetails {
    return [self sessionGetUTMDetails];
}

#if !TARGET_OS_TV
- (BOOL)handleMessage:(NSDictionary<NSString *, id> *_Nonnull)message forWatchSession:(WCSession *_Nonnull)session  {
    NSString *type = [message objectForKey:@"clevertap_type"];
    
    BOOL handled = (type != nil);
    
    if ([type isEqualToString:@"recordEventWithProps"]) {
        [self recordEvent: message[@"event"] withProps: message[@"props"]];
    }
    return handled;
}
#endif

#pragma mark - App Inbox

#if !CLEVERTAP_NO_INBOX_SUPPORT

#pragma mark Public

- (void)initializeInboxWithCallback:(CleverTapInboxSuccessBlock)callback {
    if ([CTUIUtils runningInsideAppExtension]) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Inbox unavailable in app extensions", self);
        self.inboxController = nil;
        return;
    }
    if (_config.analyticsOnly) {
        CleverTapLogDebug(self.config.logLevel, @"%@ is configured as analytics only, Inbox unavailable", self);
        self.inboxController = nil;
        return;
    }
    if (sizeof(void*) == 4) {
        CleverTapLogDebug(self.config.logLevel, @"%@: CleverTap Inbox is not available on 32-bit Architecture", self);
        self.inboxController = nil;
        return;
    }
    [self.dispatchQueueManager runSerialAsync:^{
        if (self.inboxController) {
            [CTUtils runSyncMainQueue: ^{
                callback(self.inboxController.isInitialized);
            }];
            return;
        }
        if (self.deviceInfo.deviceId) {
            self.inboxController = [[CTInboxController alloc] initWithAccountId: [self.config.accountId copy] guid: [self.deviceInfo.deviceId copy] encryptionLevel:self.config.encryptionLevel previousEncryptionLevel:self.config.cryptManager.previousEncryptionLevel encryptionManager:self.config.cryptManager];
            self.inboxController.delegate = self;
            if (!self.inboxViewedDebounceMap) {
                self.inboxViewedDebounceMap = [NSMutableDictionary new];
            }
            if (!self.inboxClickedDebounceMap) {
                self.inboxClickedDebounceMap = [NSMutableDictionary new];
            }
            [CTUtils runSyncMainQueue: ^{
                callback(self.inboxController.isInitialized);
            }];
        }
    }];
}

- (NSSet<NSString *> *)_locallyDeletedV2MessageIds {
    NSArray *retryIds = [[self _retryDeleteEntries] valueForKey:@"wzrk_mid"];
    NSSet *confirmed = [self _confirmedDeleteMessageIds];
    NSMutableSet *deleted = [NSMutableSet setWithArray:retryIds];
    [deleted unionSet:confirmed];
    return deleted;
}

- (NSInteger)getInboxMessageCount {
    if (![self _isInboxInitialized]) {
        return -1;
    }
    return (NSInteger)[self getAllInboxMessages].count;
}

- (NSInteger)getInboxMessageUnreadCount {
    if (![self _isInboxInitialized]) {
        return -1;
    }
    return (NSInteger)[self getUnreadInboxMessages].count;
}

- (NSArray<CleverTapInboxMessage *> * _Nonnull )getAllInboxMessages {
    NSMutableArray *all = [NSMutableArray new];
    if (![self _isInboxInitialized]) {
        return all;
    }
    NSSet *deleted = [self _locallyDeletedV2MessageIds];
    for (NSDictionary *m in self.inboxController.messages) {
        @try {
            NSString *msgId = m[@"_id"];
            if (msgId && [deleted containsObject:msgId]) continue;
            [all addObject:[[CleverTapInboxMessage alloc] initWithJSON:m]];
        } @catch (NSException *e) {
            CleverTapLogDebug(_config.logLevel, @"Error getting inbox message: %@", e.debugDescription);
        }
    }
    return all;
}

- (NSArray<CleverTapInboxMessage *> * _Nonnull )getUnreadInboxMessages {
    NSMutableArray *all = [NSMutableArray new];
    if (![self _isInboxInitialized]) {
        return all;
    }
    NSSet *deleted = [self _locallyDeletedV2MessageIds];
    for (NSDictionary *m in self.inboxController.unreadMessages) {
        @try {
            NSString *msgId = m[@"_id"];
            if (msgId && [deleted containsObject:msgId]) continue;
            [all addObject:[[CleverTapInboxMessage alloc] initWithJSON:m]];
        } @catch (NSException *e) {
            CleverTapLogDebug(_config.logLevel, @"Error getting inbox message: %@", e.debugDescription);
        }
    }
    return all;
}

- (CleverTapInboxMessage * _Nullable)getInboxMessageForId:(NSString * _Nonnull)messageId {
    if (![self _isInboxInitialized]) {
        return nil;
    }
    if ([[self _locallyDeletedV2MessageIds] containsObject:messageId]) {
        return nil;
    }
    NSDictionary *m = [self.inboxController messageForId:messageId];
    return (m != nil) ? [[CleverTapInboxMessage alloc] initWithJSON:m] : nil;
}

- (void)deleteInboxMessage:(CleverTapInboxMessage * _Nonnull)message {
    if (![self _isInboxInitialized]) {
        return;
    }
    NSDictionary *msgJSON = [self.inboxController messageForId:message.messageId];
    if (msgJSON && [self.inboxController isV2MessageId:message.messageId]) {
        [self _sendInboxDeleteForMessage:message];
    } else {
        [self.inboxController deleteMessageWithId:message.messageId];
    }
}

- (void)markReadInboxMessage:(CleverTapInboxMessage * _Nonnull) message {
    if (![self _isInboxInitialized]) {
        return;
    }
    [self _addPendingReadForMessageId:message.messageId];
    [self.inboxController markReadMessageWithId:message.messageId];
}

- (void)recordInboxNotificationViewedEventForID:(NSString * _Nonnull)messageId {
    CleverTapInboxMessage *msg = [self getInboxMessageForId:messageId];
    if (!msg) {
        CleverTapLogDebug(self.config.logLevel,
            @"%@: Inbox: skipping Viewed — message %@ not found or expired", self, messageId);
        return;
    }
    if ([self.inboxController isV2MessageId:messageId] && msg.isRead) {
        CleverTapLogDebug(self.config.logLevel,
            @"%@: Inbox V2: skipping Viewed — message %@ already read", self, messageId);
        return;
    }
    if ([self _isDuplicateInboxEvent:CLTAP_NOTIFICATION_VIEWED_EVENT_NAME forMessageId:messageId]) {
        CleverTapLogDebug(self.config.logLevel,
            @"%@: Inbox: skipping Viewed — duplicate within debounce window for %@", self, messageId);
        return;
    }
    [self recordInboxMessageStateEvent:NO forMessage:msg andQueryParameters:nil];
}

- (void)recordInboxNotificationClickedEventForID:(NSString * _Nonnull)messageId {
    CleverTapInboxMessage *msg = [self getInboxMessageForId:messageId];
    if (!msg) {
        CleverTapLogDebug(self.config.logLevel,
            @"%@: Inbox: skipping Clicked — message %@ not found or expired", self, messageId);
        return;
    }
    if ([self _isDuplicateInboxEvent:CLTAP_NOTIFICATION_CLICKED_EVENT_NAME forMessageId:messageId]) {
        CleverTapLogDebug(self.config.logLevel,
            @"%@: Inbox: skipping Clicked — duplicate within debounce window for %@", self, messageId);
        return;
    }
    [self recordInboxMessageStateEvent:YES forMessage:msg andQueryParameters:nil];
}


- (void)fetchInboxWithCallback:(CleverTapInboxSuccessBlock)callback {
    if (!self.inboxController || !self.inboxController.isInitialized) {
        CleverTapLogDebug(self.config.logLevel,
            @"%@: Inbox refresh skipped — inbox not initialised", self);
        if (callback) callback(NO);
        return;
    }
    if (!self.isInboxV2Enabled) {
        CleverTapLogDebug(self.config.logLevel,
            @"%@: InboxV2 fetch skipped — API not enabled for this account", self);
        if (callback) callback(NO);
        return;
    }
    if (!self.domainFactory.redirectDomain) {
        CleverTapLogDebug(self.config.logLevel,
            @"%@: InboxV2 fetch skipped — redirect domain not available", self);
        if (callback) callback(NO);
        return;
    }

    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (self.lastInboxRefreshTimestamp > 0 &&
        (now - self.lastInboxRefreshTimestamp) < kCTInboxRefreshMinInterval) {
        CleverTapLogDebug(self.config.logLevel,
            @"%@: Inbox refresh throttled — %.0f s remaining",
            self, kCTInboxRefreshMinInterval - (now - self.lastInboxRefreshTimestamp));
        if (callback) callback(NO);
        return;
    }

    [self _fetchInboxV2WithThrottle:YES completion:^(BOOL success) {
        if (callback) callback(success);
    }];
}

- (void)deleteInboxMessageForID:(NSString *)messageId {
    if (![self _isInboxInitialized]) {
        return;
    }
    NSDictionary *msgJSON = [self.inboxController messageForId:messageId];
    if (msgJSON && [self.inboxController isV2MessageId:messageId]) {
        CleverTapInboxMessage *message = [[CleverTapInboxMessage alloc] initWithJSON:msgJSON];
        if (message) [self _sendInboxDeleteForMessage:message];
    } else {
        [self.inboxController deleteMessageWithId:messageId];
    }
}

- (void)deleteInboxMessagesForIDs:(NSArray<NSString *> *_Nonnull)messageIds {
    if (![self _isInboxInitialized]) {
        return;
    }
    NSMutableArray<CleverTapInboxMessage *> *v2Messages = [NSMutableArray new];
    NSMutableArray<NSString *> *legacyIds = [NSMutableArray new];
    for (NSString *msgId in messageIds) {
        NSDictionary *msgJSON = [self.inboxController messageForId:msgId];
        if (msgJSON && [self.inboxController isV2MessageId:msgId]) {
            CleverTapInboxMessage *message = [[CleverTapInboxMessage alloc] initWithJSON:msgJSON];
            if (message) [v2Messages addObject:message];
        } else {
            [legacyIds addObject:msgId];
        }
    }
    if (v2Messages.count > 0) {
        [self _sendInboxDeleteForMessages:v2Messages];
    }
    if (legacyIds.count > 0) {
        [self.inboxController deleteMessagesWithId:legacyIds];
    }
}

- (void)markReadInboxMessageForID:(NSString *)messageId{
    if (![self _isInboxInitialized]) {
        return;
    }
    [self _addPendingReadForMessageId:messageId];
    [self.inboxController markReadMessageWithId:messageId];
}

- (void)markReadInboxMessagesForIDs:(NSArray<NSString *> *_Nonnull)messageIds{
    if (![self _isInboxInitialized]) {
        return;
    }
    if (messageIds != nil && [messageIds count] > 0) {
        for (NSString *msgId in messageIds) {
            [self _addPendingReadForMessageId:msgId];
        }
        [self.inboxController markReadMessagesWithId:messageIds];
    }
    else {
        CleverTapLogStaticDebug(@"App Inbox Message IDs array is null or empty");
    }
}

- (void)registerInboxUpdatedBlock:(CleverTapInboxUpdatedBlock)block {
    if (!_inboxUpdateBlocks) {
        _inboxUpdateBlocks = [NSMutableArray new];
    }
    [_inboxUpdateBlocks addObject:block];
}

- (CleverTapInboxViewController * _Nullable)newInboxViewControllerWithConfig:(CleverTapInboxStyleConfig * _Nullable )config andDelegate:(id<CleverTapInboxViewControllerDelegate> _Nullable )delegate {
    if (![self _isInboxInitialized]) {
        return nil;
    }
    NSArray *messages = [self getAllInboxMessages];
    if (! messages) {
        return nil;
    }
    return [[CleverTapInboxViewController alloc] initWithMessages:messages config:config delegate:delegate analyticsDelegate:self];
}

- (void)dismissAppInbox {
    [CTUtils runSyncMainQueue:^{
        UIApplication *application = [CTUIUtils getSharedApplication];
        UIWindow *window = [[application delegate] window];
        UIViewController *presentedViewcontoller = [[window rootViewController] presentedViewController];
        if ([presentedViewcontoller isKindOfClass:[UINavigationController class]]) {
            UINavigationController *navigationController = (UINavigationController *)[[window rootViewController] presentedViewController];
            if ([navigationController.topViewController isKindOfClass:[CleverTapInboxViewController class]]) {
                [[window rootViewController] dismissViewControllerAnimated:YES completion:nil];
            }
        }
    }];
}

#pragma mark Private

- (void)_initInbox {
    if ([CTUIUtils runningInsideAppExtension]) return;
    if (_config.analyticsOnly) return;
    if (sizeof(void*) == 4) return;

    self.isInboxV2Enabled = YES;
    [self.dispatchQueueManager runSerialAsync:^{
        if (!self.deviceInfo.deviceId) return;
        [self _purgeExpiredConfirmedDeletes];
        [self _flushPendingRetryDeletes];
        [self _fetchInboxV2WithThrottle:NO completion:nil];
    }];
}

- (void)_resetInbox {
    if (self.inboxController && self.inboxController.isInitialized && self.deviceInfo.deviceId) {
        self.inboxController = [[CTInboxController alloc] initWithAccountId: [self.config.accountId copy] guid: [self.deviceInfo.deviceId copy] encryptionLevel:self.config.encryptionLevel previousEncryptionLevel:self.config.cryptManager.previousEncryptionLevel encryptionManager:self.config.cryptManager];
        self.inboxController.delegate = self;
        self.lastInboxRefreshTimestamp = 0;
        if (!self.isInboxV2Enabled) {
            CleverTapLogDebug(self.config.logLevel,
                @"%@: InboxV2 fetch on user login skipped — API not enabled for this account", self);
        } else {
            self.needsInboxFetchAfterProfileSend = YES;
        }
    }
}

- (BOOL)_isInboxInitialized {
    if ([CTUIUtils runningInsideAppExtension]) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Inbox unavailable in app extensions", self);
        return NO;
    }
    if (_config.analyticsOnly) {
        CleverTapLogDebug(self.config.logLevel, @"%@ is configured as analytics only, Inbox unavailable", self);
        return NO;
    }
    
    if (!self.inboxController || !self.inboxController.isInitialized) {
        CleverTapLogDebug(_config.logLevel, @"%@: Inbox not initialized.  Did you call initializeInboxWithCallback: ?", self);
        return NO;
    }
    return YES;
}


#pragma mark CTInboxDelegate

- (void)inboxMessagesDidUpdate {
    CleverTapLogInternal(self.config.logLevel, @"%@: Inbox messages did update: %@", self, [self getAllInboxMessages]);
    for (CleverTapInboxUpdatedBlock block in self.inboxUpdateBlocks) {
        if (block) {
            block();
        }
    }
}


#pragma mark CleverTapInboxViewControllerAnalyticsDelegate

- (void)messageDidShow:(CleverTapInboxMessage *)message {
    CleverTapLogDebug(_config.logLevel, @"%@: inbox message viewed: %@", self, message);
    [self markReadInboxMessage:message];
    [self recordInboxMessageStateEvent:NO forMessage:message andQueryParameters:nil];
}

- (void)messageDidSelect:(CleverTapInboxMessage *_Nonnull)message atIndex:(int)index withButtonIndex:(int)buttonIndex {
    CleverTapLogDebug(_config.logLevel, @"%@: inbox message clicked: %@", self, message);
    [self recordInboxMessageStateEvent:YES forMessage:message andQueryParameters:nil];
    
    CleverTapInboxMessageContent *content = (CleverTapInboxMessageContent*)message.content[index];
    NSURL *ctaURL;
    // no button index, means use the on message click url if any
    if (buttonIndex < 0) {
        if (content.actionHasUrl) {
            if (content.actionUrl && content.actionUrl.length > 0) {
                ctaURL = [NSURL URLWithString:content.actionUrl];
            }
        }
    }
    // button index so find the corresponding action link if any
    else {
        if (content.actionHasLinks) {
            NSDictionary *customExtras = [content customDataForLinkAtIndex:buttonIndex];
            if (customExtras && customExtras.count > 0) return;
            NSString *linkUrl = [content urlForLinkAtIndex:buttonIndex];
            if (linkUrl && linkUrl.length > 0) {
                ctaURL = [NSURL URLWithString:linkUrl];
            }
        }
    }
    
    if (ctaURL && ![ctaURL.absoluteString isEqual: @""]) {
#if !CLEVERTAP_NO_INBOX_SUPPORT
        if (self.urlDelegate && [self.urlDelegate respondsToSelector: @selector(shouldHandleCleverTapURL:forChannel:)] && ![self.urlDelegate shouldHandleCleverTapURL:ctaURL forChannel:CleverTapAppInbox]) {
            return;
        }
        [CTUtils runSyncMainQueue:^{
            [self openURL:ctaURL forModule:@"Inbox message"];
        }];
#endif
    }
}

- (void)messageDidSelectForPushPermission:(BOOL)fallbackToSettings {
    CleverTapLogDebug(self.config.logLevel, @"%@: App Inbox Campaign Push Primer Accepted:", self);
#if !CLEVERTAP_NO_INAPP_SUPPORT
    [self.pushPrimerManager promptForOSPushNotificationWithFallbackToSettings:fallbackToSettings withCompletionBlock:nil];
#endif
}

- (void)inboxViewControllerDidRequestRefreshWithCallback:(CleverTapInboxSuccessBlock)callback {
    [self fetchInboxWithCallback:callback];
}

- (BOOL)inboxViewControllerIsInboxV2Enabled {
    return self.isInboxV2Enabled;
}

- (NSArray<CleverTapInboxMessage *> *)inboxViewControllerGetMessages {
    return [self getAllInboxMessages];
}

- (void)recordInboxMessageStateEvent:(BOOL)clicked
                          forMessage:(CleverTapInboxMessage *)message andQueryParameters:(NSDictionary *)params {
    
    [self.dispatchQueueManager runSerialAsync:^{
        BOOL isV2Message = [self.inboxController isV2MessageId:message.messageId];
        [CTEventBuilder buildInboxMessageStateEvent:clicked forMessage:message isV2Message:isV2Message andQueryParameters:params completionHandler:^(NSDictionary *event, NSArray<CTValidationResult*>*errors) {
            if (event) {
                if (clicked) {
                    self.wzrkParams = [event[CLTAP_EVENT_DATA] copy];
                }
                [self queueEvent:event withType:CleverTapEventTypeRaised];
            };
            if (errors) {
                [self.validationResultStack pushValidationResults:errors];
            }
        }];
    }];
}


#pragma mark Inbox V2 private

- (void)handleAppInboxV2Response:(NSDictionary *)jsonResp isCompleteResponse:(BOOL)isCompleteResponse {
    [self handleAppInboxV2Response:jsonResp isCompleteResponse:isCompleteResponse completion:nil];
}

- (void)handleAppInboxV2Response:(NSDictionary *)jsonResp
              isCompleteResponse:(BOOL)isCompleteResponse
                      completion:(void (^ _Nullable)(void))completion {
    NSArray *inboxV2JSON = jsonResp[CLTAP_INBOX_V2_RESPONSE_KEY];
    if (!inboxV2JSON) {
        if (completion) completion();
        return;
    }
    if (self.isUserSwitching) {
        CleverTapLogDebug(self.config.logLevel,
            @"%@: InboxV2 response skipped — user switching in progress", self);
        if (completion) completion();
        return;
    }

    [self _purgeExpiredConfirmedDeletes];

    NSSet *retryDeleteIds   = [NSSet setWithArray:[[self _retryDeleteEntries] valueForKey:@"wzrk_mid"]];
    NSSet *confirmedDeletes = [self _confirmedDeleteMessageIds];
    NSSet *pendingReads     = [self _pendingReadMessageIds];

    NSMutableSet *responseIds = [NSMutableSet setWithCapacity:inboxV2JSON.count];
    NSMutableArray *filtered = [NSMutableArray arrayWithCapacity:inboxV2JSON.count];
    for (NSDictionary *msg in inboxV2JSON) {
        NSString *msgId = msg[@"_id"];
        if (msgId) [responseIds addObject:msgId];

        if ([retryDeleteIds containsObject:msgId]) continue;
        if ([confirmedDeletes containsObject:msgId]) continue;

        if ([pendingReads containsObject:msgId]) {
            NSMutableDictionary *m = [msg mutableCopy];
            m[@"isRead"] = @YES;
            [filtered addObject:m];
        } else {
            [filtered addObject:msg];
        }
    }

    // Cleanup retry deletes whose messages are now absent from server response.
    for (NSString *deletedId in retryDeleteIds) {
        if (![responseIds containsObject:deletedId]) {
            [self _removeRetryDeleteForMessageId:deletedId];
        }
    }

    // Cleanup pending reads confirmed by server (server returned isRead=true).
    for (NSDictionary *msg in inboxV2JSON) {
        NSString *msgId = msg[@"_id"];
        if (msgId && [pendingReads containsObject:msgId] && [msg[@"isRead"] boolValue]) {
            [self _removePendingReadForMessageId:msgId];
        }
    }

    NSSet *capturedResponseIds = [responseIds copy];
    NSArray *capturedFiltered = [filtered copy];

    [self initializeInboxWithCallback:^(BOOL success) {
        if (!success) {
            if (completion) completion();
            return;
        }
        [self.dispatchQueueManager runSerialAsync:^{
            [self.inboxController performExpiryPurge];
            [self.inboxController addV2MessageIds:[capturedResponseIds allObjects]];
            if (isCompleteResponse) {
                [self.inboxController deleteAbsentPersistentV2MessagesFromResponseIds:capturedResponseIds];
            }
            if (capturedFiltered.count > 0) {
                [self.inboxController updateMessages:capturedFiltered completion:^{
                    if (completion) completion();
                }];
            } else {
                if (completion) completion();
            }
        }];
    }];
}

- (void)_fetchInboxV2WithThrottle:(BOOL)shouldThrottle completion:(CleverTapInboxSuccessBlock)completion {
    if (_config.analyticsOnly) {
        CleverTapLogDebug(self.config.logLevel,
            @"%@ is configured as analytics only, InboxV2 fetch skipped", self);
        if (completion) completion(NO);
        return;
    }
    if (!self.domainFactory.redirectDomain) {
        CleverTapLogDebug(self.config.logLevel,
            @"%@: InboxV2 fetch skipped — redirect domain not available", self);
        if (completion) completion(NO);
        return;
    }

    NSString *domain = self.domainFactory.redirectDomain;

    NSDictionary *meta = [self batchHeaderForQueue:CTQueueTypeUndefined];
    NSDictionary *fetchEvent = @{
        @"type": @"event",
        @"evtName": CLTAP_WZRK_FETCH_EVENT,
        @"evtData": @{@"t": @(kCTInboxFetchTypeInboxV2)}
    };
    NSArray *params = @[meta, fetchEvent];

    NSString *fetchEndpoint = [NSString stringWithFormat:@"https://%@/inbox/v2/getMessages?os=iOS&t=%@&z=%@",
                               domain, self.deviceInfo.sdkVersion, self.config.accountId];
    fetchEndpoint = [fetchEndpoint stringByAppendingFormat:@"&ts=%d", (int)[[[NSDate alloc] init] timeIntervalSince1970]];

    CTRequest *request = [CTRequestFactory inboxV2FetchRequestWithConfig:self.config
                                                                  params:params
                                                                     url:fetchEndpoint];
    __weak typeof(self) weakSelf = self;
    [request onResponse:^(NSData * _Nullable data, NSURLResponse * _Nullable response) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        NSInteger statusCode = 0;
        if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
            statusCode = ((NSHTTPURLResponse *)response).statusCode;
        }
        strongSelf.isInboxV2Enabled = (statusCode == 200);
        if (statusCode == 403) {
            CleverTapLogDebug(strongSelf.config.logLevel,
                @"%@: InboxV2 API not enabled for this account (403) — disabling for this session", strongSelf);
            if (completion) completion(NO);
            return;
        }
        if (shouldThrottle) {
            strongSelf.lastInboxRefreshTimestamp = [[NSDate date] timeIntervalSince1970];
        }
        if (data) {
            id jsonResp = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil];
            if (jsonResp && [jsonResp isKindOfClass:[NSDictionary class]]) {
                CleverTapLogDebug(strongSelf.config.logLevel,
                    @"%@: InboxV2 fetch response received — response: %@", strongSelf, jsonResp);
                [strongSelf.dispatchQueueManager runSerialAsync:^{
                    // Fire completion only after the messages are updated, so the pull to refresh
                    // callback reloads the table with the updated messages.
                    [strongSelf handleAppInboxV2Response:jsonResp isCompleteResponse:YES completion:^{
                        if (completion) {
                            [CTUtils runAsyncMainQueue:^{
                                completion(YES);
                            }];
                        }
                    }];
                }];
            } else {
                CleverTapLogDebug(strongSelf.config.logLevel,
                    @"%@: InboxV2 fetch failed — could not parse response, status: %ld", strongSelf, (long)statusCode);
                if (completion) completion(NO);
            }
        } else {
            CleverTapLogDebug(strongSelf.config.logLevel,
                @"%@: InboxV2 fetch failed — no data, status: %ld", strongSelf, (long)statusCode);
            if (completion) completion(NO);
        }
    }];
    [request onError:^(NSError * _Nullable error) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        CleverTapLogDebug(strongSelf.config.logLevel,
            @"%@: InboxV2 fetch failed — error: %@", strongSelf, error.localizedDescription);
        if (completion) completion(NO);
    }];
    NSString *fetchJsonBody = [CTUtils jsonObjectToString:params];
    CleverTapLogDebug(self.config.logLevel, @"%@: Sending %@ to servers at %@", self, fetchJsonBody, fetchEndpoint);
    [self.requestSender send:request];
}

- (BOOL)_isDuplicateInboxEvent:(NSString *)eventName forMessageId:(NSString *)messageId {
    if (!messageId || !eventName) return NO;

    NSTimeInterval nowMs = [[NSDate date] timeIntervalSince1970] * 1000.0;
    BOOL isViewed = [eventName isEqualToString:CLTAP_NOTIFICATION_VIEWED_EVENT_NAME];
    NSTimeInterval intervalMs = isViewed ? 2000.0 : 5000.0;

    @synchronized(self) {
        NSMutableDictionary *map = isViewed ? self.inboxViewedDebounceMap : self.inboxClickedDebounceMap;
        if (!map) return NO;

        NSNumber *lastFired = map[messageId];
        if (lastFired && (nowMs - lastFired.doubleValue) < intervalMs) {
            return YES;
        }
        map[messageId] = @(nowMs);
    }
    return NO;
}

- (void)_sendInboxDeleteForMessage:(CleverTapInboxMessage *)message {
    [self _sendInboxDeleteForMessages:@[message]];
}

- (void)_sendInboxDeleteForMessages:(NSArray<CleverTapInboxMessage *> *)messages {
    if (!self.isInboxV2Enabled) {
        CleverTapLogDebug(self.config.logLevel,
            @"%@: Inbox: deleteMessages skipped — InboxV2 API not enabled for this account", self);
        return;
    }
    if (!self.domainFactory.redirectDomain) {
        CleverTapLogDebug(self.config.logLevel,
            @"%@: Inbox: deleteMessages skipped — redirect domain not available", self);
        return;
    }

    NSString *domain = self.domainFactory.redirectDomain;
    NSDictionary *meta = [self batchHeaderForQueue:CTQueueTypeUndefined];

    NSMutableArray *messageEntries = [NSMutableArray arrayWithCapacity:messages.count];
    NSMutableArray *retryEntries = [NSMutableArray arrayWithCapacity:messages.count];

    for (CleverTapInboxMessage *message in messages) {
        if (!message.messageId || !message.campaignId) {
            CleverTapLogDebug(self.config.logLevel,
                @"%@: Inbox: skipping message in batch — missing messageId or campaignId", self);
            continue;
        }
        NSString *pivot = message.json[CLTAP_NOTIFICATION_PIVOT] ?: CLTAP_NOTIFICATION_PIVOT_DEFAULT;
        NSTimeInterval ttl = (NSTimeInterval)message.expires;

        [messageEntries addObject:@{
            @"wzrk_mid": message.messageId,
            @"wzrk_id": message.campaignId,
            CLTAP_NOTIFICATION_PIVOT: pivot
        }];
        NSDictionary *retryEntry = @{
            @"wzrk_mid": message.messageId,
            @"wzrk_id": message.campaignId,
            CLTAP_NOTIFICATION_PIVOT: pivot,
            @"ttl": @(ttl)
        };
        [retryEntries addObject:retryEntry];
        [self _addRetryDeleteEntry:retryEntry];
    }

    if (messageEntries.count == 0) return;

    NSArray *params = @[meta, @{@"type": @"deleteMessages", @"messages": messageEntries}];

    NSString *deleteEndpoint = [NSString stringWithFormat:@"https://%@/inbox/v2/deleteMessages?os=iOS&t=%@&z=%@",
                                domain, self.deviceInfo.sdkVersion, self.config.accountId];
    deleteEndpoint = [deleteEndpoint stringByAppendingFormat:@"&ts=%d", (int)[[[NSDate alloc] init] timeIntervalSince1970]];

    CTRequest *request = [CTRequestFactory inboxV2DeleteMessagesRequestWithConfig:self.config
                                                                           params:params
                                                                              url:deleteEndpoint];
    __weak typeof(self) weakSelf = self;
    [request onResponse:^(NSData *data, NSURLResponse *response) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        NSInteger statusCode = 0;
        if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
            statusCode = ((NSHTTPURLResponse *)response).statusCode;
        }
        strongSelf.isInboxV2Enabled = (statusCode == 200);
        if (statusCode == 403) {
            CleverTapLogDebug(strongSelf.config.logLevel,
                @"%@: InboxV2 API not enabled for this account (403) — disabling for this session", strongSelf);
            return;
        }
        if (statusCode == 200) {
            for (NSDictionary *entry in retryEntries) {
                NSString *messageId = entry[@"wzrk_mid"];
                NSTimeInterval entryTtl = [entry[@"ttl"] doubleValue];
                [strongSelf _removeRetryDeleteForMessageId:messageId];
                [strongSelf _addConfirmedDeleteForMessageId:messageId ttl:entryTtl];
                [strongSelf.inboxController removeV2MessageId:messageId];
            }
            CleverTapLogDebug(strongSelf.config.logLevel,
                @"%@: Inbox: deleteMessages confirmed — %lu message(s)", strongSelf, (unsigned long)retryEntries.count);
        } else {
            CleverTapLogDebug(strongSelf.config.logLevel,
                @"%@: Inbox: deleteMessages not confirmed — status: %ld, will retry on next launch",
                strongSelf, (long)statusCode);
        }
    }];
    [request onError:^(NSError *error) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        CleverTapLogDebug(strongSelf.config.logLevel,
            @"%@: Inbox: deleteMessages failed — error: %@, will retry on next launch",
            strongSelf, error.localizedDescription);
    }];
    NSString *deleteJsonBody = [CTUtils jsonObjectToString:params];
    CleverTapLogDebug(self.config.logLevel, @"%@: Sending %@ to servers at %@", self, deleteJsonBody, deleteEndpoint);
    [self.requestSender send:request];
}

#pragma mark Inbox Pending Actions (R-15)

- (NSString *)_pendingReadsKey {
    return [NSString stringWithFormat:@"%@%@_%@",
            CLTAP_INBOX_PENDING_READS_KEY_PREFIX,
            self.config.accountId,
            self.deviceInfo.deviceId ?: @""];
}

- (NSSet<NSString *> *)_pendingReadMessageIds {
    NSArray *stored = [CTPreferences getObjectForKey:[self _pendingReadsKey]];
    return stored ? [NSSet setWithArray:stored] : [NSSet set];
}

- (void)_addPendingReadForMessageId:(NSString *)messageId {
    if (!messageId) return;
    NSString *key = [self _pendingReadsKey];
    NSArray *existing = [CTPreferences getObjectForKey:key] ?: @[];
    NSMutableArray *updated = [existing mutableCopy];
    if (![updated containsObject:messageId]) {
        [updated addObject:messageId];
        [CTPreferences putObject:updated forKey:key];
    }
}

- (void)_removePendingReadForMessageId:(NSString *)messageId {
    if (!messageId) return;
    NSString *key = [self _pendingReadsKey];
    NSArray *existing = [CTPreferences getObjectForKey:key];
    if (!existing) return;
    NSMutableArray *updated = [existing mutableCopy];
    [updated removeObject:messageId];
    [CTPreferences putObject:updated forKey:key];
}

#if !CLEVERTAP_NO_INBOX_SUPPORT
- (void)_removePendingInboxReadsForSentBatch:(NSArray *)batch {
    for (NSDictionary *event in batch) {
        if (![event[CLTAP_EVENT_NAME] isEqualToString:CLTAP_NOTIFICATION_VIEWED_EVENT_NAME]) continue;
        NSString *msgId = event[CLTAP_EVENT_DATA][@"wzrk_mid"];
        if (msgId) {
            [self _removePendingReadForMessageId:msgId];
        }
    }
}
#endif

// MARK: Confirmed deletes (got 200 from backend; filter until TTL passes)

- (NSString *)_confirmedDeletesKey {
    return [NSString stringWithFormat:@"%@%@_%@",
            CLTAP_INBOX_CONFIRMED_DELETES_KEY_PREFIX,
            self.config.accountId,
            self.deviceInfo.deviceId ?: @""];
}

- (NSSet<NSString *> *)_confirmedDeleteMessageIds {
    NSDictionary *stored = [CTPreferences getObjectForKey:[self _confirmedDeletesKey]];
    return stored ? [NSSet setWithArray:stored.allKeys] : [NSSet set];
}

- (void)_addConfirmedDeleteForMessageId:(NSString *)messageId ttl:(NSTimeInterval)ttl {
    if (!messageId) return;
    NSString *key = [self _confirmedDeletesKey];
    NSMutableDictionary *existing = [[CTPreferences getObjectForKey:key] mutableCopy] ?: [NSMutableDictionary new];
    NSTimeInterval expiresAt = ttl > 0 ? ttl : ([[NSDate date] timeIntervalSince1970] + kCTInboxConfirmedDeleteFallbackTTL);
    existing[messageId] = @(expiresAt);
    [CTPreferences putObject:existing forKey:key];
}

- (void)_purgeExpiredConfirmedDeletes {
    NSString *key = [self _confirmedDeletesKey];
    NSDictionary *stored = [CTPreferences getObjectForKey:key];
    if (!stored) return;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    NSMutableDictionary *pruned = [stored mutableCopy];
    for (NSString *messageId in stored) {
        NSTimeInterval expiresAt = [stored[messageId] doubleValue];
        if (expiresAt > 0 && now >= expiresAt) {
            [pruned removeObjectForKey:messageId];
        }
    }
    [CTPreferences putObject:pruned forKey:key];
}

// MARK: Retry deletes (no 200 yet; retried on next app launch)

- (NSString *)_retryDeletesKey {
    return [NSString stringWithFormat:@"%@%@_%@",
            CLTAP_INBOX_RETRY_DELETES_KEY_PREFIX,
            self.config.accountId,
            self.deviceInfo.deviceId ?: @""];
}

- (NSArray<NSDictionary *> *)_retryDeleteEntries {
    return [CTPreferences getObjectForKey:[self _retryDeletesKey]] ?: @[];
}

- (void)_addRetryDeleteEntry:(NSDictionary *)entry {
    if (!entry[@"wzrk_mid"]) return;
    NSString *key = [self _retryDeletesKey];
    NSArray *existing = [CTPreferences getObjectForKey:key] ?: @[];
    for (NSDictionary *e in existing) {
        if ([e[@"wzrk_mid"] isEqualToString:entry[@"wzrk_mid"]]) return;
    }
    [CTPreferences putObject:[existing arrayByAddingObject:entry] forKey:key];
}

- (void)_removeRetryDeleteForMessageId:(NSString *)messageId {
    if (!messageId) return;
    NSString *key = [self _retryDeletesKey];
    NSArray *existing = [CTPreferences getObjectForKey:key];
    if (!existing) return;
    NSArray *updated = [existing filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock:^BOOL(NSDictionary *e, NSDictionary *_) {
            return ![e[@"wzrk_mid"] isEqualToString:messageId];
        }]];
    [CTPreferences putObject:updated forKey:key];
}

- (void)_flushPendingRetryDeletes {
    if (!self.isInboxV2Enabled) return;
    if (!self.domainFactory.redirectDomain) return;

    NSArray<NSDictionary *> *entries = [self _retryDeleteEntries];
    if (entries.count == 0) return;

    CleverTapLogDebug(self.config.logLevel,
        @"%@: Inbox: retrying %lu pending delete(s) in single request", self, (unsigned long)entries.count);

    NSString *domain = self.domainFactory.redirectDomain;
    NSDictionary *meta = [self batchHeaderForQueue:CTQueueTypeUndefined];

    NSMutableArray *messageEntries = [NSMutableArray arrayWithCapacity:entries.count];
    for (NSDictionary *entry in entries) {
        [messageEntries addObject:@{
            @"wzrk_mid": entry[@"wzrk_mid"],
            @"wzrk_id": entry[@"wzrk_id"],
            CLTAP_NOTIFICATION_PIVOT: entry[CLTAP_NOTIFICATION_PIVOT] ?: CLTAP_NOTIFICATION_PIVOT_DEFAULT
        }];
    }

    NSArray *params = @[meta, @{@"type": @"deleteMessages", @"messages": messageEntries}];

    NSString *endpoint = [NSString stringWithFormat:@"https://%@/inbox/v2/deleteMessages?os=iOS&t=%@&z=%@",
                          domain, self.deviceInfo.sdkVersion, self.config.accountId];
    endpoint = [endpoint stringByAppendingFormat:@"&ts=%d", (int)[[[NSDate alloc] init] timeIntervalSince1970]];

    CTRequest *request = [CTRequestFactory inboxV2DeleteMessagesRequestWithConfig:self.config
                                                                           params:params
                                                                              url:endpoint];
    __weak typeof(self) weakSelf = self;
    [request onResponse:^(NSData *data, NSURLResponse *response) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        NSInteger statusCode = [response isKindOfClass:[NSHTTPURLResponse class]]
            ? ((NSHTTPURLResponse *)response).statusCode : 0;
        strongSelf.isInboxV2Enabled = (statusCode == 200);
        if (statusCode == 403) {
            CleverTapLogDebug(strongSelf.config.logLevel,
                @"%@: InboxV2 API not enabled for this account (403) — disabling for this session", strongSelf);
            return;
        }
        if (statusCode == 200) {
            for (NSDictionary *entry in entries) {
                NSString *messageId = entry[@"wzrk_mid"];
                NSTimeInterval entryTtl = [entry[@"ttl"] doubleValue];
                [strongSelf _removeRetryDeleteForMessageId:messageId];
                [strongSelf _addConfirmedDeleteForMessageId:messageId ttl:entryTtl];
                [strongSelf.inboxController removeV2MessageId:messageId];
            }
            CleverTapLogDebug(strongSelf.config.logLevel,
                @"%@: Inbox: retry deleteMessages confirmed — %lu message(s)", strongSelf, (unsigned long)entries.count);
        } else {
            CleverTapLogDebug(strongSelf.config.logLevel,
                @"%@: Inbox: retry deleteMessages not confirmed — status: %ld", strongSelf, (long)statusCode);
        }
    }];
    [request onError:^(NSError *error) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        CleverTapLogDebug(strongSelf.config.logLevel,
            @"%@: Inbox: retry deleteMessages failed — error: %@", strongSelf, error.localizedDescription);
    }];
    NSString *retryJsonBody = [CTUtils jsonObjectToString:params];
    CleverTapLogDebug(self.config.logLevel, @"%@: Sending %@ to servers at %@", self, retryJsonBody, endpoint);
    [self.requestSender send:request];
}

#pragma mark Inbox Message private

- (BOOL)didHandleInboxMessageTestFromPushNotificaton:(NSDictionary*)notification {
#if !CLEVERTAP_NO_INBOX_SUPPORT
    if ([CTUIUtils runningInsideAppExtension]) {
        return NO;
    }
    
    if (!notification || [notification count] <= 0 || !notification[@"wzrk_inbox"]) return NO;
    
    @try {
        CleverTapLogDebug(self.config.logLevel, @"%@: Received inbox message from push payload: %@", self, notification);
        
        NSDictionary *msg;
        id data = notification[@"wzrk_inbox"];
        if ([data isKindOfClass:[NSString class]]) {
            NSString *jsonString = (NSString*)data;
            msg = [NSJSONSerialization
                   JSONObjectWithData:[jsonString dataUsingEncoding:NSUTF8StringEncoding]
                   options:0
                   error:nil];
            
        } else if ([data isKindOfClass:[NSDictionary class]]) {
            msg = (NSDictionary*)data;
        }
        
        if (!msg) {
            CleverTapLogDebug(self.config.logLevel, @"%@: Unable to decode inbox message from push payload: %@", self, notification);
        }
        
        NSDate *now = [NSDate date];
        NSTimeInterval nowEpochSeconds = [now timeIntervalSince1970];
        NSInteger epochTime = nowEpochSeconds;
        NSString *nowEpoch = [NSString stringWithFormat:@"%li", (long)epochTime];
        
        NSDate *expireDate = [now dateByAddingTimeInterval:(24 * 60 * 60)];
        NSTimeInterval expireEpochSeconds = [expireDate timeIntervalSince1970];
        NSInteger expireTime = (long)expireEpochSeconds;
        
        NSMutableDictionary *message = [NSMutableDictionary dictionary];
        [message setObject:nowEpoch forKey:@"_id"];
        [message setObject:[NSNumber numberWithLong:expireTime] forKey:@"wzrk_ttl"];
        [message addEntriesFromDictionary:msg ?: @{}];
        
        NSMutableArray<NSDictionary*> *inboxMsg = [NSMutableArray new];
        [inboxMsg addObject:message];
        
        if (inboxMsg) {
            float delay = self.isAppForeground ? 0.5 : 2.0;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t) (delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                @try {
                    [self initializeInboxWithCallback:^(BOOL success) {
                        if (success) {
                            [self.dispatchQueueManager runSerialAsync:^{
                                [self.inboxController updateMessages:inboxMsg];
                            }];
                        }
                    }];
                } @catch (NSException *e) {
                    CleverTapLogDebug(self.config.logLevel, @"%@: Failed to display the inbox message from payload: %@", self, e.debugDescription);
                }
            });
        } else {
            CleverTapLogDebug(self.config.logLevel, @"%@: Failed to parse the inbox message as JSON", self);
            return YES;
        }
        
    } @catch (NSException *e) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Failed to display the inbox message from payload: %@", self, e.debugDescription);
        return YES;
    }
    
#endif
    return YES;
}

#endif  //!CLEVERTAP_NO_INBOX_SUPPORT

#pragma mark - Display Units

#if !CLEVERTAP_NO_DISPLAY_UNIT_SUPPORT

- (void)fetchNativeDisplayMeta {
    // The same two conditions that decide whether Native Display is set up at all. See the call to
    // initializeNativeDisplaySupport in initWithConfig:andCleverTapID:. Native Display is not set
    // up in either case. Nothing would hold the reply.
    if (_config.analyticsOnly || [CTUIUtils runningInsideAppExtension]) {
        CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Native Display metadata fetch skipped. This instance does not run Native Display.", self);
        return;
    }

    CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Fetching Native Display metadata with wzrk_fetch t %ld", self, (long)kCTNdFetchTypeMeta);
    [self queueEvent:@{CLTAP_EVENT_NAME: CLTAP_WZRK_FETCH_EVENT,
                       CLTAP_EVENT_DATA: @{@"t": @(kCTNdFetchTypeMeta)}}
            withType:CleverTapEventTypeFetch];
}

- (void)initializeDisplayUnitWithCallback:(CleverTapDisplayUnitSuccessBlock)callback {
    [self.dispatchQueueManager runSerialAsync:^{
        id<CleverTapDisplayUnitCache> cache = self.displayUnitCache;
        if (cache) {
            [CTUtils runSyncMainQueue: ^{
                callback(YES);
            }];
            return;
        }
        if (self.deviceInfo.deviceId) {
            self.displayUnitCache = [[CTDisplayUnitController alloc] initWithAccountId: [self.config.accountId copy] guid: [self.deviceInfo.deviceId copy]];
            [CTUtils runSyncMainQueue: ^{
                callback(YES);
            }];
        }
    }];
}

- (void)_resetDisplayUnit {
    [self.displayUnitCache reset];
}

- (NSArray<CleverTapDisplayUnit *> *)_parseDisplayUnitsFromJSONArray:(NSArray *)jsonArray {
    NSMutableArray<CleverTapDisplayUnit *> *units = [NSMutableArray new];
    for (id obj in jsonArray) {
        if (![obj isKindOfClass:[NSDictionary class]]) continue;
        CleverTapDisplayUnit *unit = [[CleverTapDisplayUnit alloc] initWithJSON:(NSDictionary *)obj];
        if (unit) {
            [units addObject:unit];
        }
    }
    return units;
}

- (void)_notifyDisplayUnitsUpdated {
    if (self.displayUnitDelegate && [self.displayUnitDelegate respondsToSelector:@selector(displayUnitsUpdated:)]) {
        // delegate signature is _Nonnull; coalesce a nullable cache result to an empty array.
        [self.displayUnitDelegate displayUnitsUpdated:[self.displayUnitCache getAllDisplayUnits] ?: @[]];
    }
}

- (void)setDisplayUnitDelegate:(id<CleverTapDisplayUnitDelegate>)delegate {
    if ([CTUIUtils runningInsideAppExtension]){
        CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: setDisplayUnitDelegate is a no-op in an app extension.", self);
        return;
    }
    if (delegate && [delegate conformsToProtocol:@protocol(CleverTapDisplayUnitDelegate)]) {
        _displayUnitDelegate = delegate;
    } else {
        CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: CleverTap Display Unit Delegate does not conform to the CleverTapDisplayUnitDelegate protocol", self);
    }
}

- (id<CleverTapDisplayUnitDelegate>)displayUnitDelegate {
    return _displayUnitDelegate;
}

- (BOOL)didHandleDisplayUnitTestFromPushNotificaton:(NSDictionary*)notification {
#if !CLEVERTAP_NO_DISPLAY_UNIT_SUPPORT
    if ([CTUIUtils runningInsideAppExtension]) {
        return NO;
    }
    
    if (!notification || [notification count] <= 0 || !notification[@"wzrk_adunit"]) return NO;
    
    @try {
        CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Received display unit from push payload: %@", self, notification);
        
        NSString *jsonString = notification[@"wzrk_adunit"];

        NSDictionary *displayUnitDict = [NSJSONSerialization JSONObjectWithData:[jsonString dataUsingEncoding:NSUTF8StringEncoding]
                                                                        options:0
                                                                          error:nil];

        NSArray<CleverTapDisplayUnit *> *displayUnits = displayUnitDict
            ? [self _parseDisplayUnitsFromJSONArray:@[displayUnitDict]]
            : @[];

        if (displayUnits.count > 0) {
            float delay = self.isAppForeground ? 0.5 : 2.0;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t) (delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                @try {
                    [self initializeDisplayUnitWithCallback:^(BOOL success) {
                        if (success) {
                            [self.displayUnitCache updateDisplayUnits:displayUnits];
                            [self _notifyDisplayUnitsUpdated];
                        }
                    }];
                } @catch (NSException *e) {
                    CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Failed to initialize the display unit from payload: %@", self, e.debugDescription);
                }
            });
        } else {
            CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Failed to parse the display unit as JSON", self);
            return YES;
        }
        
    } @catch (NSException *e) {
        CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Failed to initialize the display unit from payload: %@", self, e.debugDescription);
        return YES;
    }
    
#endif
    return YES;
}


#pragma mark Display Unit Public

- (NSArray<CleverTapDisplayUnit *>*)getAllDisplayUnits {
    if (!self.displayUnitCache) {
        CleverTapLogInternal(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Failed to get all Display Units", self);
        return nil;
    }
    return [self.displayUnitCache getAllDisplayUnits];
}

- (CleverTapDisplayUnit *_Nullable)getDisplayUnitForID:(NSString *)unitID {
    if (!self.displayUnitCache) {
        CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Failed to get Display Unit for ID %@, nothing found in the cache", self, unitID);
        return nil;
    }
    return [self.displayUnitCache getDisplayUnitForID:unitID];
}

/**
 Adds one display to the Native Display counts.

 Every call counts, including two calls for the same unit in one session. There is no check for
 repeats, on purpose. The app's call is the only sign we have that a unit was shown. A check for
 repeats would make the totals too low.

 A view is always recorded for the session. Two counts are a separate question. They are the ones
 the SDK sends to the server. Only a campaign inside the frequency caps adds to those. See
 @c nativeDisplayCountsTowardCaps:forCampaignId: below.
 */
- (void)countNativeDisplayView:(CleverTapDisplayUnit *)displayUnit {
    if (!self.ndFCManager) return;

    if (!displayUnit) {
        // The app reported a view for an ID the cache no longer holds. A later response can drop a
        // unit from the cache. The app may still hold the old ID on screen.
        CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: A view was reported for a Native Display unit that is not in the cache. The view was not counted.", self);
        return;
    }

    NSString *campaignId = [CTNdFCManager campaignIdFrom:displayUnit.json];
    if (campaignId.length == 0) {
        CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Native Display unit %@ has no ti, so it cannot be counted", self, displayUnit.unitID);
        return;
    }

    [self.ndFCManager checkUpdateDailyLimits];
    [self.ndFCManager didShowCampaign:campaignId
                       storeTimestamp:[self nativeDisplayNeedsTimestamps:displayUnit.json forCampaignId:campaignId]
                     countsTowardCaps:[self nativeDisplayCountsTowardCaps:displayUnit.json forCampaignId:campaignId]];
    self.appReportedANativeDisplayView = YES;
}

/**
 Whether this campaign's impression times are worth saving on disk.

 Saved times have one reader: matching @c frequencyLimits and @c occurrenceLimits. A campaign that
 sets neither kind of limit is never checked, so it can skip the write. See @c CTImpressionManager
 @c recordImpression:storeTimestamp: for why the write is worth skipping.

 One small gap: if content is shown before its rule arrives, those views leave no times behind, so a
 limit that starts applying later begins with no history. It only affects those few views.
 */
- (BOOL)nativeDisplayNeedsTimestamps:(NSDictionary *)unitJSON forCampaignId:(NSString *)campaignId {
    return [self nativeDisplayHasLimits:unitJSON]
        || [self nativeDisplayHasLimits:[self nativeDisplayRuleFor:campaignId]];
}

- (BOOL)nativeDisplayHasLimits:(NSDictionary *)source {
    NSArray *frequencyLimits = source[CLTAP_INAPP_FC_LIMITS];
    NSArray *occurrenceLimits = source[CLTAP_INAPP_OCCURRENCE_LIMITS];
    return ([frequencyLimits isKindOfClass:[NSArray class]] && frequencyLimits.count > 0)
        || ([occurrenceLimits isKindOfClass:[NSArray class]] && occurrenceLimits.count > 0);
}

/// This campaign's entry in @c adUnit_notifs_ss, or nil when the server sent no rule for it.
- (NSDictionary *)nativeDisplayRuleFor:(NSString *)campaignId {
    for (id rule in [self.ndStore serverSideNativeDisplays]) {
        if (![rule isKindOfClass:[NSDictionary class]]) continue;
        if ([campaignId isEqualToString:[CTNdFCManager campaignIdFrom:rule]]) return rule;
    }
    return nil;
}

/**
 Whether this campaign is an exception to the two account limits.

 The flag is @c excludeGlobalFCaps. The unit's own content is read first. App-Launched units carry the
 flag there. The campaign's rule in @c adUnit_notifs_ss is read next. Units for event-triggered
 campaigns carry no cap settings, and their rule is the only place the flag arrives.
 */
- (BOOL)nativeDisplayExcludesGlobalCaps:(NSDictionary *)unitJSON forCampaignId:(NSString *)campaignId {
    id flag = unitJSON[CLTAP_INAPP_EXCLUDE_GLOBAL_CAPS];
    if (flag) return [flag boolValue];
    return [[self nativeDisplayRuleFor:campaignId][CLTAP_INAPP_EXCLUDE_GLOBAL_CAPS] boolValue];
}

/**
 Whether this unit takes part in the Native Display frequency caps.

 @c isNdFcapEnabled says whether it does. A unit that arrives without the flag is not part of this
 feature. It is still shown. No cap is applied to it. No count moves for it.

 Three places ask this question. The delivery gate asks before it applies the session caps. The
 App-Launched trim asks before it spends a slot of the daily budget. The counting step asks before it
 adds a view to the counts the server reads. One helper keeps the three answers the same. Three
 separate reads could give different answers. A unit would then be capped in one place and ignored
 in another.

 The flag is read from the unit's own content. The server puts it there on every campaign it sends.
 */
- (BOOL)nativeDisplayTakesPartInCaps:(NSDictionary *)unitJSON {
    return [unitJSON[CLTAP_ND_IS_FCAP_ENABLED] boolValue];
}

/**
 Whether a view of this unit is added to the two counts the SDK sends to the server.

 Those counts are @c ndmp for the account and @c ndtlc for the campaign. The server reads them as the
 number of views a cap has already used up. It then decides what to send next. A view that no cap
 applies to must not use up one of those. Otherwise a campaign that does have a cap gets less room
 than it was given.

 Two things have to be true. The unit has to take part in the caps. The campaign must also not be an
 exception to the account caps. @c excludeGlobalFCaps says whether it is.
 */
- (BOOL)nativeDisplayCountsTowardCaps:(NSDictionary *)unitJSON forCampaignId:(NSString *)campaignId {
    if (![self nativeDisplayTakesPartInCaps:unitJSON]) return NO;
    return ![self nativeDisplayExcludesGlobalCaps:unitJSON forCampaignId:campaignId];
}

- (void)setDisplayUnitCache:(nullable id<CleverTapDisplayUnitCache>)cache {
    _displayUnitCache = cache;
}

- (void)recordDisplayUnitViewedEventForID:(NSString *)unitID {
    // get the display unit data via the active cache
    CleverTapDisplayUnit *displayUnit = [self getDisplayUnitForID:unitID];

    // This call is the only sign that a display unit was really shown. The SDK does not draw it.
    // Runs on the serial queue for two reasons. The counts are written to disk. The call comes
    // from the app's own UI code.
    [self.dispatchQueueManager runSerialAsync:^{
        [self countNativeDisplayView:displayUnit];
    }];
#if !defined(CLEVERTAP_TVOS)
    [self.dispatchQueueManager runSerialAsync:^{
        [CTEventBuilder buildDisplayViewStateEvent:NO forDisplayUnit:displayUnit andQueryParameters:nil completionHandler:^(NSDictionary *event, NSArray<CTValidationResult*>*errors) {
            if (event) {
                self.wzrkParams = [event[CLTAP_EVENT_DATA] copy];
                [self queueEvent:event withType:CleverTapEventTypeRaised];
            };
            if (errors) {
                [self.validationResultStack pushValidationResults:errors];
            }
        }];
    }];
#endif
}

- (void)recordDisplayUnitClickedEventForID:(NSString *)unitID {
    // get the display unit data
    CleverTapDisplayUnit *displayUnit = [self getDisplayUnitForID:unitID];
#if !defined(CLEVERTAP_TVOS)
    [self.dispatchQueueManager runSerialAsync:^{
        [CTEventBuilder buildDisplayViewStateEvent:YES forDisplayUnit:displayUnit andQueryParameters:nil completionHandler:^(NSDictionary *event, NSArray<CTValidationResult*>*errors) {
            if (event) {
                self.wzrkParams = [event[CLTAP_EVENT_DATA] copy];
                [self queueEvent:event withType:CleverTapEventTypeRaised];
            };
            if (errors) {
                [self.validationResultStack pushValidationResults:errors];
            }
        }];
    }];
#endif
}

- (void)recordDisplayUnitElementClickedEventForID:(NSString *)unitID
                             additionalProperties:(NSDictionary *)additionalProperties {
    CleverTapDisplayUnit *displayUnit = [self getDisplayUnitForID:unitID];
    if (!displayUnit) {
        CleverTapLogInfo(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: No Display Unit found for ID %@, Clicked event will have no campaign attribution", self, unitID);
    }
    // Build params: additionalProperties first (which should carry wzrk_element_id
    // and other wzrk_* attribution fields from BE-injected action metadata).
    // buildDisplayViewStateEvent: then layers the cached unit wzrk_* on top so
    // server-controlled attribution wins over any same-named caller key.
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    NSDictionary *sanitized = [self ct_sanitizedDisplayUnitProperties:additionalProperties];
    if (sanitized) {
        [params addEntriesFromDictionary:sanitized];
    }
#if !defined(CLEVERTAP_TVOS)
    [self.dispatchQueueManager runSerialAsync:^{
        [CTEventBuilder buildDisplayViewStateEvent:YES
                                   forDisplayUnit:displayUnit
                               andQueryParameters:params
                                completionHandler:^(NSDictionary *event,
                                                    NSArray<CTValidationResult*> *errors) {
            if (event) {
                self.wzrkParams = [self ct_filteredWzrkFields:event[CLTAP_EVENT_DATA]];
                [self queueEvent:event withType:CleverTapEventTypeRaised];
            }
            if (errors) {
                [self.validationResultStack pushValidationResults:errors];
            }
        }];
    }];
#endif
}

- (void)recordDisplayUnitElementViewedEventForID:(NSString *)unitID additionalProperties:(NSDictionary *)additionalProperties {
    CleverTapDisplayUnit *displayUnit = [self getDisplayUnitForID:unitID];
    if (!displayUnit) {
        CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: No Display Unit found for ID %@, Viewed event will have no campaign attribution", self, unitID);
    }
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    NSDictionary *sanitized = [self ct_sanitizedDisplayUnitProperties:additionalProperties];
    if (sanitized) {
        [params addEntriesFromDictionary:sanitized];
    }
#if !defined(CLEVERTAP_TVOS)
    [self.dispatchQueueManager runSerialAsync:^{
        [CTEventBuilder buildDisplayViewStateEvent:NO
                                   forDisplayUnit:displayUnit
                               andQueryParameters:params
                                completionHandler:^(NSDictionary *event,
                                                    NSArray<CTValidationResult*> *errors) {
            if (event) {
                [self queueEvent:event withType:CleverTapEventTypeRaised];
            }
            if (errors) {
                [self.validationResultStack pushValidationResults:errors];
            }
        }];
    }];
#endif
}

/// Drop entries with non-string keys, empty keys, @c nil values, and @c NSNull
/// values from a caller-supplied dict. Caller-supplied @c wzrk_* keys are
/// retained — server attribution wins at merge time (cached unit @c wzrk_*
/// is layered on top by @c buildDisplayViewStateEvent:), so novel caller
/// @c wzrk_* keys pass through while same-named ones get overwritten.
- (nullable NSDictionary *)ct_sanitizedDisplayUnitProperties:(nullable NSDictionary *)props {
    if (props.count == 0) return nil;
    NSMutableDictionary *out = [NSMutableDictionary dictionaryWithCapacity:props.count];
    // Only the key is collected. The value may hold user data, so it is never logged.
    NSMutableArray<NSString *> *droppedKeys = [NSMutableArray array];
    for (NSString *key in props) {
        if (![key isKindOfClass:[NSString class]]) {
            [droppedKeys addObject:[NSString stringWithFormat:@"<key of type %@>", NSStringFromClass([key class])]];
            continue;
        }
        if (key.length == 0) {
            [droppedKeys addObject:@"<empty key>"];
            continue;
        }
        id value = props[key];
        if (value == nil || value == [NSNull null]) {
            [droppedKeys addObject:key];
            continue;
        }
        out[key] = value;
    }
    if (droppedKeys.count > 0) {
        CleverTapLogDebug(self.config.logLevel, CLTAP_ND_LOG_PREFIX @" %@: Property dropped - invalid key or null value: %@", self, [droppedKeys componentsJoinedByString:@", "]);
    }
    return out.count > 0 ? [out copy] : nil;
}

/// Project only @c wzrk_* fields back out of the merged event data — so the
/// existing @c wzrkParams contract (used for batch-header attachment as
/// @c wzrk_ref) is unchanged; caller-supplied non-wzrk extras must not ride
/// on subsequent batch headers.
- (NSDictionary *)ct_filteredWzrkFields:(NSDictionary *)merged {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *k in merged) {
        if ([CTUtils doesString:k startWith:CLTAP_WZRK_PREFIX]) {
            out[k] = merged[k];
        }
    }
    return [out copy];
}

#endif


#pragma mark - Feature Flags

// run off main
- (void) _initFeatureFlags {
    if (_config.analyticsOnly) {
        CleverTapLogDebug(self.config.logLevel, @"%@ is configured as analytics only, Feature Flag unavailable", self);
        return;
    }
    self.featureFlags = [[CleverTapFeatureFlags alloc] initWithPrivateDelegate:self];
    [self.dispatchQueueManager runSerialAsync:^{
        if (self.featureFlagsController) {
            return;
        }
        if (self.deviceInfo.deviceId) {
            self.featureFlagsController = [[CTFeatureFlagsController alloc] initWithConfig: self.config guid:[self.deviceInfo.deviceId copy] delegate:self];
        }
        [self fetchFeatureFlags];
    }];
}

// run off main
- (void)_resetFeatureFlags {
    if (self.featureFlagsController && self.featureFlagsController.isInitialized && self.deviceInfo.deviceId) {
        self.featureFlagsController = [[CTFeatureFlagsController alloc] initWithConfig: self.config guid:[self.deviceInfo.deviceId copy] delegate:self];
        [self fetchFeatureFlags];
    }
}

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
- (void)setFeatureFlagsDelegate:(id<CleverTapFeatureFlagsDelegate>)delegate {
    if (delegate && [delegate conformsToProtocol:@protocol(CleverTapFeatureFlagsDelegate)]) {
        _featureFlagsDelegate = delegate;
    } else {
        CleverTapLogDebug(self.config.logLevel, @"%@: CleverTap Feature Flags Delegate does not conform to the CleverTapFeatureFlagsDelegate protocol", self);
    }
}

- (id<CleverTapFeatureFlagsDelegate>)featureFlagsDelegate {
    return _featureFlagsDelegate;
}

- (void)featureFlagsDidUpdate {
    if (self.featureFlagsDelegate && [self.featureFlagsDelegate respondsToSelector:@selector(ctFeatureFlagsUpdated)]) {
        [self.featureFlagsDelegate ctFeatureFlagsUpdated];
    }
}
#pragma clang diagnostic pop

- (void)fetchFeatureFlags {
    [self queueEvent:@{CLTAP_EVENT_NAME: CLTAP_WZRK_FETCH_EVENT, CLTAP_EVENT_DATA: @{@"t": @1}} withType:CleverTapEventTypeFetch];
}

- (BOOL)getFeatureFlag:(NSString* _Nonnull)key withDefaultValue:(BOOL)defaultValue {
    if (self.featureFlagsController && self.featureFlagsController.isInitialized) {
        return [self.featureFlagsController get:key withDefaultValue: defaultValue];
    }
    CleverTapLogDebug(self.config.logLevel, @"%@: CleverTap Feature Flags not initialized", self);
    return defaultValue;
}


#pragma mark - Product Config

// run off main
- (void) _initProductConfig {
    if (_config.analyticsOnly) {
        CleverTapLogDebug(self.config.logLevel, @"%@ is configured as analytics only, Product Config unavailable", self);
        return;
    }
    self.productConfig = [[CleverTapProductConfig alloc]  initWithConfig: self.config privateDelegate:self];
    [self.dispatchQueueManager runSerialAsync:^{
        if (self.productConfigController) {
            return;
        }
        if (self.deviceInfo.deviceId) {
            self.productConfigController = [[CTProductConfigController alloc] initWithConfig: self.config guid:[self.deviceInfo.deviceId copy] delegate:self];
        }
    }];
}

// run off main
- (void)_resetProductConfig {
    if (self.productConfigController && self.productConfigController.isInitialized && self.deviceInfo.deviceId) {
        [self.productConfig resetProductConfigSettings];
        self.productConfig = [[CleverTapProductConfig alloc]  initWithConfig: self.config privateDelegate:self];
        self.productConfigController = [[CTProductConfigController alloc] initWithConfig: self.config guid:[self.deviceInfo.deviceId copy] delegate:self];
    }
}

// run off main
- (void)_resetVars {
    /// Clear content for current user
    /// Content for new user will be loaded in `recordAppLaunched:` using `CTVarCache.loadDiffs`
    [[self variables] clearUserContent];
}

- (NSDictionary *)_setProductConfig:(NSDictionary *)arp {
    if (arp) {
        NSMutableDictionary *configOptions = [NSMutableDictionary new];
        configOptions[@"rc_n"] = arp[@"rc_n"];
        configOptions[@"rc_w"] = arp[@"rc_w"];
        return [configOptions mutableCopy];
    }
    return nil;
}

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
- (void)setProductConfigDelegate:(id<CleverTapProductConfigDelegate>)delegate {
    if (delegate && [delegate conformsToProtocol:@protocol(CleverTapProductConfigDelegate)]) {
        _productConfigDelegate = delegate;
    } else {
        CleverTapLogDebug(self.config.logLevel, @"%@: CleverTap Product Config Delegate does not conform to the CleverTapProductConfigDelegate protocol", self);
    }
}

- (id<CleverTapProductConfigDelegate>)productConfigDelegate {
    return _productConfigDelegate;
}

- (void)productConfigDidFetch {
    if (self.productConfigDelegate && [self.productConfigDelegate respondsToSelector:@selector(ctProductConfigFetched)]) {
        [self.productConfigDelegate ctProductConfigFetched];
    }
}

- (void)productConfigDidActivate {
    if (self.productConfigDelegate && [self.productConfigDelegate respondsToSelector:@selector(ctProductConfigActivated)]) {
        [self.productConfigDelegate ctProductConfigActivated];
    }
}

- (void)productConfigDidInitialize {
    if (self.productConfigDelegate && [self.productConfigDelegate respondsToSelector:@selector(ctProductConfigInitialized)]) {
        [self.productConfigDelegate ctProductConfigInitialized];
    }
}
#pragma clang diagnostic pop

- (void)fetchProductConfig {
    [self queueEvent:@{CLTAP_EVENT_NAME: CLTAP_WZRK_FETCH_EVENT, CLTAP_EVENT_DATA: @{@"t": @0}} withType:CleverTapEventTypeFetch];
}

- (void)activateProductConfig {
    if (self.productConfigController && self.productConfigController.isInitialized) {
        [self.productConfigController activate];
    }
}

- (void)fetchAndActivateProductConfig {
    if (self.productConfigController && self.productConfigController.isInitialized) {
        [self.productConfigController fetchAndActivate];
    }
}

- (void)resetProductConfig {
    if (self.productConfigController && self.productConfigController.isInitialized) {
        [self.productConfigController reset];
    }
}

- (void)setDefaultsProductConfig:(NSDictionary<NSString *,NSObject *> *)defaults {
    if (self.productConfigController && self.productConfigController.isInitialized) {
        [self.productConfigController setDefaults:defaults];
    }
}

- (void)setDefaultsFromPlistFileNameProductConfig:(NSString *)fileName {
    if (self.productConfigController && self.productConfigController.isInitialized) {
        [self.productConfigController setDefaultsFromPlistFileName:fileName];
    }
}

- (CleverTapConfigValue *_Nullable)getProductConfig:(NSString* _Nonnull)key {
    if (self.productConfigController && self.productConfigController.isInitialized) {
        return [self.productConfigController get:key];
    }
    CleverTapLogDebug(self.config.logLevel, @"%@: CleverTap Product Config not initialized", self);
    return nil;
}

#pragma mark - Geofence Public APIs

- (void)didFailToRegisterForGeofencesWithError:(NSError *)error {
    CTValidationResult *result = [[CTValidationResult alloc] init];
    [result setErrorCode:(int)error.code];
    [result setErrorDesc:error.localizedDescription];
    [self.validationResultStack pushValidationResult:result];
}

- (void)recordGeofenceEnteredEvent:(NSDictionary *_Nonnull)geofenceDetails {
    [self _buildGeofenceStateEvent:YES forGeofenceDetails:geofenceDetails];
}

- (void)recordGeofenceExitedEvent:(NSDictionary *_Nonnull)geofenceDetails {
    [self _buildGeofenceStateEvent:NO forGeofenceDetails:geofenceDetails];
}

- (void)_buildGeofenceStateEvent:(BOOL)entered forGeofenceDetails:(NSDictionary *_Nonnull)geofenceDetails {
#if !defined(CLEVERTAP_TVOS)
    [self.dispatchQueueManager runSerialAsync:^{
        [CTEventBuilder buildGeofenceStateEvent:entered forGeofenceDetails:geofenceDetails completionHandler:^(NSDictionary *event, NSArray<CTValidationResult*>*errors) {
            if (event) {
                [self queueEvent:event withType:CleverTapEventTypeRaised];
            };
            if (errors) {
                [self.validationResultStack pushValidationResults:errors];
            }
        }];
    }];
#endif
}

#pragma mark - Signed Call Public APIs

- (void)recordSignedCallEvent:(int)eventRawValue forCallDetails:(NSDictionary *)calldetails {
#if !defined(CLEVERTAP_TVOS)
    [self.dispatchQueueManager runSerialAsync:^{
        [CTEventBuilder buildSignedCallEvent: eventRawValue forCallDetails:calldetails completionHandler:^(NSDictionary * _Nullable event, NSArray<CTValidationResult *> * _Nullable errors) {
            if (event) {
                [self queueEvent:event withType:CleverTapEventTypeRaised];
            };
            if (errors) {
                [self.validationResultStack pushValidationResults:errors];
            }
        }];
    }];
#endif
}

- (void)setDomainDelegate:(id<CleverTapDomainDelegate>)delegate {
    if ([CTUIUtils runningInsideAppExtension]){
        CleverTapLogDebug(self.config.logLevel, @"%@: setDomainDelegate is a no-op in an app extension.", self);
        return;
    }
    if (delegate && [delegate conformsToProtocol:@protocol(CleverTapDomainDelegate)]) {
        _domainDelegate = delegate;
        [self.domainFactory setDomainDelegate:delegate];
    } else {
        CleverTapLogDebug(self.config.logLevel, @"%@: CleverTap Domain Delegate does not conform to the CleverTapDomainDelegate protocol", self);
    }
}

- (NSString *)signedCallDomain {
    return self.domainFactory.signedCallDomain;
}

- (NSString *)getDomainString {
    return [self.domainFactory domainString];
}

#pragma mark - Push Permission

#if !CLEVERTAP_NO_INAPP_SUPPORT

- (void)setPushPermissionDelegate:(id<CleverTapPushPermissionDelegate>)delegate {
    [self.pushPrimerManager setPushPermissionDelegate:delegate];
}

- (id<CleverTapPushPermissionDelegate>)pushPermissionDelegate {
    return self.pushPrimerManager.pushPermissionDelegate;
}

- (void)promptPushPrimer:(NSDictionary *_Nonnull)json {
    [self.pushPrimerManager promptPushPrimer:json];
}

- (void)promptForPushPermission:(BOOL)isFallbackToSettings {
    [self.pushPrimerManager promptForOSPushNotificationWithFallbackToSettings:isFallbackToSettings withCompletionBlock:nil];
}

- (void)getNotificationPermissionStatusWithCompletionHandler:(void (^)(UNAuthorizationStatus))completion {
    [self.pushPrimerManager getNotificationPermissionStatusWithCompletionHandler:completion];
}

- (void)notifyPushPermissionResponse:(BOOL)accepted {
    CleverTapLogInternal(self.config.logLevel, @"%@: Push Permission Response: %s", self, (accepted ? "accepted" : "denied"));
    if (self.pushPermissionDelegate && [self.pushPermissionDelegate respondsToSelector:@selector(onPushPermissionResponse:)]) {
        [self.pushPermissionDelegate onPushPermissionResponse:accepted];
    }
}
#endif

#pragma mark - Utility

+ (BOOL)isValidCleverTapId:(NSString *_Nullable)cleverTapID {
    return [CTUtils isValidCleverTapId:cleverTapID];
}

- (void)dedupeSSEvaluationIds {
    if ([CTPreferences getIntForKey:CLTAP_INAPP_EVAL_DEDUPED_FLAG withResetValue:0]) return;

    // CTPreferences has no key-enumeration API, so read the raw defaults snapshot once
    // to find candidate keys. Scope it so the full dictionaryRepresentation (which materializes EVERY value) is freed before the loop.
    NSArray<NSString *> *allKeys;
    @autoreleasepool {
        allKeys = [[[[NSUserDefaults standardUserDefaults] dictionaryRepresentation] allKeys] copy];
    }

    // Storage keys are "<accountId>:<suffix>:<deviceId>", so match the colon-delimited
    NSString *evalKeySegment = [NSString stringWithFormat:@":%@:", CLTAP_INAPP_SS_EVAL_STORAGE_KEY];
    for (NSString *fullKey in allKeys) {
        if (![fullKey hasPrefix:CLTAP_PREFS_PREFIX]) continue;
        if ([fullKey rangeOfString:evalKeySegment].location == NSNotFound) continue;

        @autoreleasepool {
            // CTPreferences re-applies CLTAP_PREFS_PREFIX, so strip it before passing in.
            NSString *key = [fullKey substringFromIndex:CLTAP_PREFS_PREFIX.length];
            id value = [CTPreferences getObjectForKey:key];
            if (![value isKindOfClass:[NSArray class]]) continue;
            NSUInteger count = [(NSArray *)value count];

            // NSOrderedSet preserves first-seen order, matching the FIFO drain
            // (removeObjectsInRange) in CTInAppEvaluationManager onBatchSent.
            // Dedupe is lossless since the server parses inapps_eval into a HashSet, so
            // duplicate ids carry no signal (no extra in-app, no extra impression).
            NSArray *deduped = [[NSOrderedSet orderedSetWithArray:value] array];
            if (deduped.count == count) continue;
            [CTPreferences putObject:deduped forKey:key];
            CleverTapLogStaticDebug(@"inapps_eval dedupe: key %@ compacted to %lu",
                                    fullKey, (unsigned long)deduped.count);
        }
    }

    [CTPreferences putInt:1 forKey:CLTAP_INAPP_EVAL_DEDUPED_FLAG];
}

#pragma mark - Sync PE and Custom Templates

- (void)syncVariables {
    [self syncVariables:NO];
}

- (void)syncVariables:(BOOL)isProduction {
    NSDictionary *varsPayload = [[self variables] varsPayload];
    [self syncWithBlock:^(BOOL success) {
        NSDictionary *meta = [self batchHeaderForQueue:CTQueueTypeUndefined];
        CTRequest *ctRequest = [CTRequestFactory syncVarsRequestWithConfig:self.config params:@[meta, varsPayload] domain:self.domainFactory.redirectDomain];
        [self syncRequest:ctRequest logMessage:@"Vars sync"];
    } methodName:NSStringFromSelector(_cmd) isProduction:isProduction];
}

#if !CLEVERTAP_NO_INAPP_SUPPORT
- (void)syncCustomTemplates {
    [self syncCustomTemplates:NO];
}

- (void)syncCustomTemplates:(BOOL)isProduction {
    NSDictionary *syncPayload = [[self customTemplatesManager] syncPayload];
    [self syncWithBlock:^(BOOL success) {
        NSDictionary *meta = [self batchHeaderForQueue:CTQueueTypeUndefined];
        CTRequest *ctRequest = [CTRequestFactory syncTemplatesRequestWithConfig:self.config params:@[meta, syncPayload] domain:self.domainFactory.redirectDomain];
        [self syncRequest:ctRequest logMessage:@"Define Custom Templates"];
    } methodName:NSStringFromSelector(_cmd) isProduction:isProduction];
}
#endif

- (void)syncWithBlock:(void(^)(BOOL success))syncBlock methodName:(NSString *)methodName isProduction:(BOOL)isProduction {
    if (isProduction) {
#if DEBUG
        CleverTapLogInfo(_config.logLevel, @"%@: Calling %@ with isProduction:YES from Debug configuration/build. Do not use isProduction:YES in this case", self, methodName);
#else
        CleverTapLogInfo(_config.logLevel, @"%@: Calling %@ with isProduction:YES from Release configuration/build. Do not release this build and use with caution", self, methodName);
#endif
        [self.domainFactory runSerialAsyncEnsureHandshake:syncBlock];
    } else {
#if DEBUG
        [self.domainFactory runSerialAsyncEnsureHandshake:syncBlock];
#else
        CleverTapLogInfo(_config.logLevel, @"%@: %@ can only be called from Debug configurations/builds", self, methodName);
#endif
    }
}

- (void)syncRequest:(CTRequest *)request logMessage:(NSString *)logMessage {
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    [request onResponse:^(NSData * _Nullable data, NSURLResponse * _Nullable response) {
        [self handleSyncOnResponse:data response:response logMessage:logMessage];
        dispatch_semaphore_signal(semaphore);
    }];
    [request onError:^(NSError * _Nullable error) {
        CleverTapLogDebug(self->_config.logLevel, @"%@: Error %@: %@", self, logMessage, error.debugDescription);
        dispatch_semaphore_signal(semaphore);
    }];
    [self.requestSender send:request];
    dispatch_semaphore_wait(semaphore, DISPATCH_TIME_FOREVER);
}

- (void)handleSyncOnResponse:(NSData * _Nullable)data response:(NSURLResponse * _Nullable)response
                     logMessage:(NSString *)logMessage {
    if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
        NSHTTPURLResponse *httpResponse = (NSHTTPURLResponse *)response;
        if (httpResponse.statusCode == HTTP_OK) {
            CleverTapLogDebug(self->_config.logLevel, @"%@: %@ successful.", self, logMessage);
        }
        else if (httpResponse.statusCode == HTTP_UNAUTHORIZED) {
            CleverTapLogDebug(self->_config.logLevel, @"%@: Unauthorized access from a non-test profile. Please mark this profile as a test profile from the CleverTap dashboard.", self);
        }
    }
    CT_TRY
    id jsonResp = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil];
    if (jsonResp[@"error"]) {
        CleverTapLogDebug(self->_config.logLevel, @"%@: %@ error: %@", self, logMessage, jsonResp[@"error"]);
    }
    CT_END_TRY
}

#pragma mark - Product Experiences

- (void)onVariablesChanged:(CleverTapVariablesChangedBlock _Nonnull )block {
    [[self variables] onVariablesChanged:block];
}

- (void)onceVariablesChanged:(CleverTapVariablesChangedBlock _Nonnull )block {
    [[self variables] onceVariablesChanged:block];
}

- (void)fetchVariables:(CleverTapFetchVariablesBlock)block {
    [[self variables] setFetchVariablesBlock:block];
    [self queueEvent:@{CLTAP_EVENT_NAME: CLTAP_WZRK_FETCH_EVENT, CLTAP_EVENT_DATA: @{@"t": @4}} withType:CleverTapEventTypeFetch];
}

- (CTVar * _Nullable)getVariable:(NSString * _Nonnull)name {
    CTVar *var = [[self.variables varCache] getVariable:name];
    if (!var) {
        CleverTapLogDebug(self.config.logLevel, @"%@: Variable with name: %@ not found.", self, name);
    }
    return var;
}

- (id _Nullable)getVariableValue:(NSString * _Nonnull)name {
    return [[self.variables varCache] getMergedValue:name];
}

- (NSArray<NSDictionary<NSString *, id> *> *)variants
{
    CT_TRY
    NSArray *variants = [self.variables.varCache variantsCopy];
    if (variants) {
        return variants;
    }
    CT_END_TRY
    return [NSArray array];
}

- (void)onVariablesChangedAndNoDownloadsPending:(CleverTapVariablesChangedBlock _Nonnull )block {
    [[self variables] onVariablesChangedAndNoDownloadsPending:block];
}

- (void)onceVariablesChangedAndNoDownloadsPending:(CleverTapVariablesChangedBlock _Nonnull )block {
    [[self variables] onceVariablesChangedAndNoDownloadsPending:block];
}

#pragma mark - PE Vars

- (CTVar *)defineVar:(NSString *)name {
    return [self.variables define:name with:nil kind:nil];
}

- (CTVar *)defineVar:(NSString *)name withInt:(int)defaultValue {
    return [self.variables define:name with:[NSNumber numberWithInt:defaultValue] kind:CT_KIND_INT];
}

- (CTVar *)defineVar:(NSString *)name withFloat:(float)defaultValue {
    return [self.variables define:name with:[NSNumber numberWithFloat:defaultValue] kind:CT_KIND_FLOAT];
}

- (CTVar *)defineVar:(NSString *)name withDouble:(double)defaultValue {
    return [self.variables define:name
                         with:[NSNumber numberWithDouble:defaultValue]
                         kind:CT_KIND_FLOAT];
}

- (CTVar *)defineVar:(NSString *)name withCGFloat:(CGFloat)defaultValue {
    return [self.variables define:name
                         with:[NSNumber numberWithDouble:defaultValue]
                         kind:CT_KIND_FLOAT];
}

- (CTVar *)defineVar:(NSString *)name withShort:(short)defaultValue {
    return [self.variables define:name
                         with:[NSNumber numberWithShort:defaultValue]
                         kind:CT_KIND_INT];
}

- (CTVar *)defineVar:(NSString *)name withChar:(char)defaultValue {
    return [self.variables define:name
                         with:[NSNumber numberWithChar:defaultValue]
                         kind:CT_KIND_INT];
}

- (CTVar *)defineVar:(NSString *)name withBool:(BOOL)defaultValue {
    return [self.variables define:name
                         with:[NSNumber numberWithBool:defaultValue]
                         kind:CT_KIND_BOOLEAN];
}

- (CTVar *)defineVar:(NSString *)name withInteger:(NSInteger)defaultValue {
    return [self.variables define:name
                         with:[NSNumber numberWithInteger:defaultValue]
                         kind:CT_KIND_INT];
}

- (CTVar *)defineVar:(NSString *)name withLong:(long)defaultValue {
    return [self.variables define:name
                         with:[NSNumber numberWithLong:defaultValue]
                         kind:CT_KIND_INT];
}

- (CTVar *)defineVar:(NSString *)name withLongLong:(long long)defaultValue {
    return [self.variables define:name
                         with:[NSNumber numberWithLongLong:defaultValue]
                         kind:CT_KIND_INT];
}

- (CTVar *)defineVar:(NSString *)name withUnsignedChar:(unsigned char)defaultValue {
    return [self.variables define:name
                         with:[NSNumber numberWithUnsignedChar:defaultValue]
                         kind:CT_KIND_INT];
}

- (CTVar *)defineVar:(NSString *)name withUnsignedInt:(unsigned int)defaultValue {
    return [self.variables define:name
                         with:[NSNumber numberWithUnsignedInt:defaultValue]
                         kind:CT_KIND_INT];
}

- (CTVar *)defineVar:(NSString *)name withUnsignedInteger:(NSUInteger)defaultValue
{
    return [self.variables define:name
                         with:[NSNumber numberWithUnsignedInteger:defaultValue]
                         kind:CT_KIND_INT];
}

- (CTVar *)defineVar:(NSString *)name withUnsignedLong:(unsigned long)defaultValue {
    return [self.variables define:name
                         with:[NSNumber numberWithUnsignedLong:defaultValue]
                         kind:CT_KIND_INT];
}

- (CTVar *)defineVar:(NSString *)name withUnsignedLongLong:(unsigned long long)defaultValue {
    return [self.variables define:name
                         with:[NSNumber numberWithUnsignedLongLong:defaultValue]
                         kind:CT_KIND_INT];
}

- (CTVar *)defineVar:(NSString *)name withUnsignedShort:(unsigned short)defaultValue {
    return [self.variables define:name
                         with:[NSNumber numberWithUnsignedShort:defaultValue]
                         kind:CT_KIND_INT];
}

- (CTVar *)defineVar:(NSString *)name withString:(NSString *)defaultValue {
    return [self.variables define:name with:defaultValue kind:CT_KIND_STRING];
}

- (CTVar *)defineVar:(NSString *)name withNumber:(NSNumber *)defaultValue {
    return [self.variables define:name with:defaultValue kind:CT_KIND_FLOAT];
}

- (CTVar *)defineVar:(NSString *)name withDictionary:(NSDictionary *)defaultValue {
    return [self.variables define:name with:defaultValue kind:CT_KIND_DICTIONARY];
}

- (CTVar *)defineFileVar:(NSString *)name {
    return [self.variables define:name with:nil kind:CT_KIND_FILE];
}

#pragma mark - CTContentFetchManagerDelegate

#if !defined(CLEVERTAP_TVOS)

- (NSDictionary *)contentFetchManagerGetBatchHeader:(CTContentFetchManager *)manager {
    return [self batchHeaderForQueue:CTQueueTypeUndefined];
}

- (void)contentFetchManager:(CTContentFetchManager *)manager didReceiveResponse:(NSData *)data {
    [self parseResponse:data responseEncrypted:NO source:CTResponseSourceContentFetch];
}

- (void)contentFetchManager:(CTContentFetchManager *)manager addMetadataToEvent:(NSMutableDictionary *)event ofType:(CleverTapEventType)eventType {
    [self addEventMeta:eventType mutableEvent:event];
}

- (void)contentFetchManager:(CTContentFetchManager *)manager didFailWithError:(NSError *)error {
    CleverTapLogDebug(self.config.logLevel, @"%@: Content fetch failed with error: %@", self, error);
}

#endif

@end
