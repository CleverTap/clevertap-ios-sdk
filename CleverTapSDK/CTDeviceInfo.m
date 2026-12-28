#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>
#import <sys/utsname.h>
#import <stdatomic.h>

#import "CleverTap.h"
#import "CTConstants.h"
#import "CTPreferences.h"
#import "CTUtils.h"
#import "CTDeviceInfo.h"
#import "CTValidationResult.h"
#import "CleverTapBuildInfo.h"
#import "CleverTapInstanceConfig.h"
#import "CleverTapInstanceConfigPrivate.h"
#import "CTUIUtils.h"
#if __has_include(<CleverTapSDK/CleverTapSDK-Swift.h>)
#import <CleverTapSDK/CleverTapSDK-Swift.h>
#else
#import "CleverTapSDK-Swift.h"
#endif

#if !CLEVERTAP_NO_REACHABILITY_SUPPORT
#import <SystemConfiguration/SystemConfiguration.h>
#import <CoreTelephony/CTTelephonyNetworkInfo.h>
#import <CoreTelephony/CTCarrier.h>
#endif

NSString *const kCLTAP_DEVICE_ID_TAG = @"deviceId";
NSString *const kCLTAP_FALLBACK_DEVICE_ID_TAG = @"fallbackDeviceId";
NSString *const kCLTAP_ERROR_PROFILE_PREFIX = @"-i";

static NSRecursiveLock *deviceIDLock;
static NSString *_idfv;
static NSString *_sdkVersion;
static NSString *_appVersion;
static NSString *_bundleId;
static NSString *_build;
static NSString *_osVersion;
static NSString *_model;
static NSString *_carrier;
static NSString *_countryCode;
static NSString *_timeZone;
static NSString *_deviceWidth;
static NSString *_deviceHeight;
static NSLocale *_systemLocale;
static NSNumber *_deviceType;
static NSNumber *_ramTier;
static NSNumber *_cpuCount;

#if !CLEVERTAP_NO_REACHABILITY_SUPPORT
// Weak box for the reachability callback, so a callback after dealloc finds nil.
@interface CTReachabilityTarget : NSObject
@property (nonatomic, weak) CTDeviceInfo *deviceInfo;
@end

@implementation CTReachabilityTarget
@end

// Shared, since one per instance made observers get each radio change twice.
static CTTelephonyNetworkInfo *_networkInfo;
// Last state any instance saw, so a new instance doesn't report offline until its own first read.
static atomic_bool _lastKnownWifi;
static atomic_bool _lastKnownIsOnline;
static atomic_bool _lastKnownIsSet;
#endif

@interface CTDeviceInfo () {
#if !CLEVERTAP_NO_REACHABILITY_SUPPORT
    SCNetworkReachabilityRef _reachability;
    dispatch_queue_t _reachabilityQueue;
    BOOL _networkInfoUpdatesEnabled;
#endif
}

@property (nonatomic, strong) CleverTapInstanceConfig *config;

@property (strong, readwrite) NSString *deviceId;
@property (strong, readwrite) NSString *fallbackDeviceId;
@property (strong, readwrite) NSString *vendorIdentifier;
@property (strong, readwrite) NSMutableArray *validationErrors;
@property (atomic, strong, readwrite) NSNumber *darkMode;
@property (atomic, strong, readwrite) NSString *textSize;
@property (atomic, strong, readwrite) NSNumber *reduceMotion;
@property (atomic, strong, readwrite) NSNumber *pushStatus;
@property (atomic, strong, readwrite) NSNumber *batteryLevelBand;
@property (atomic, strong, readwrite) NSNumber *charging;
@property (atomic, strong, readwrite) NSNumber *boldText;
// Written on the reachability queue, read from the SDK queues.
@property (atomic, assign, readwrite) BOOL wifi;
@property (atomic, assign, readwrite) BOOL wifiKnown;
@property (atomic, assign, readwrite) BOOL isOnline;
// Updated when the radio technology changes.
@property (atomic, copy) NSString *currentRadio;

@end

@implementation CTDeviceInfo

@synthesize deviceId =_deviceId;
@synthesize validationErrors =_validationErrors;

#if !CLEVERTAP_NO_REACHABILITY_SUPPORT
static const char *backgroundQueueLabel = "com.clevertap.deviceInfo.backgroundQueue";
#endif

+ (void)initialize {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        _idfv = [self getIDFV];
        deviceIDLock = [NSRecursiveLock new];
    });
}

#if !CLEVERTAP_NO_REACHABILITY_SUPPORT
static void CleverTapReachabilityHandler(SCNetworkReachabilityRef target, SCNetworkReachabilityFlags flags, void *info) {
    CTReachabilityTarget *reachabilityTarget = (__bridge CTReachabilityTarget *)info;
    [reachabilityTarget.deviceInfo handleReachabilityUpdate:flags];
}

- (void)handleReachabilityUpdate:(SCNetworkReachabilityFlags)flags {
    BOOL wifi = (flags & kSCNetworkReachabilityFlagsReachable) && !(flags & kSCNetworkReachabilityFlagsIsWWAN);
    BOOL isOnline = [[self class] isOnlineForFlags:flags];
    self.wifi = wifi;
    self.isOnline = isOnline;
    self.wifiKnown = YES;
    atomic_store(&_lastKnownWifi, wifi);
    atomic_store(&_lastKnownIsOnline, isOnline);
    atomic_store(&_lastKnownIsSet, true);
    CleverTapLogStaticInternal(@"Updating wifi to: %@ and isOnline to %@", @(wifi), @(isOnline));
}

+ (BOOL)isOnlineForFlags:(SCNetworkReachabilityFlags)flags {
    BOOL isReachable = (flags & kSCNetworkReachabilityFlagsReachable) != 0;
    BOOL needsConnection = (flags & kSCNetworkReachabilityFlagsConnectionRequired) != 0;

    // Check if it is a WWAN connection (e.g., cellular)
    BOOL isWWAN = (flags & kSCNetworkReachabilityFlagsIsWWAN) != 0;
    // Determine if the device is online based on the flags
    if (isReachable && !needsConnection) {
        if (isWWAN) {
            // Device is online via WWAN (cellular)
            return YES;
        } else {
            // Device is online via Wi-Fi or other wired connection
            return YES;
        }
    }
    return NO;
}
#endif

- (instancetype)initWithConfig:(CleverTapInstanceConfig *)config andCleverTapID:(NSString *)cleverTapID {
    if (self = [super init]) {
        _config = config;
        _validationErrors = [NSMutableArray new];

#if !CLEVERTAP_NO_REACHABILITY_SUPPORT
        NSString *domain = config.proxyDomain ? config.proxyDomain : kCTApiDomain;
        const char *domainURL = [domain cStringUsingEncoding:NSASCIIStringEncoding];
        _reachabilityQueue = dispatch_queue_create(backgroundQueueLabel, DISPATCH_QUEUE_SERIAL);
        // reachability callback
        if (domainURL && (_reachability = SCNetworkReachabilityCreateWithName(NULL, domainURL)) != NULL) {
            CTReachabilityTarget *reachabilityTarget = [CTReachabilityTarget new];
            reachabilityTarget.deviceInfo = self;
            // The reachability object retains the target and releases it when freed.
            SCNetworkReachabilityContext context = {0, (__bridge void*)reachabilityTarget, CFRetain, CFRelease, NULL};
            if (SCNetworkReachabilitySetCallback(_reachability, CleverTapReachabilityHandler, &context)) {
                if (!SCNetworkReachabilitySetDispatchQueue(_reachability, _reachabilityQueue)) {
                    SCNetworkReachabilitySetCallback(_reachability, NULL, NULL);
                } else {
                    // Start from the last known state, so a new instance isn't offline until its first read.
                    self.wifi = atomic_load(&_lastKnownWifi);
                    self.isOnline = atomic_load(&_lastKnownIsOnline);
                    self.wifiKnown = atomic_load(&_lastKnownIsSet);
                    __weak CTDeviceInfo *weakSelf = self;
                    SCNetworkReachabilityRef reachability = (SCNetworkReachabilityRef)CFRetain(_reachability);
                    dispatch_async(_reachabilityQueue, ^{
                        SCNetworkReachabilityFlags flags;
                        if (SCNetworkReachabilityGetFlags(reachability, &flags)) {
                            [weakSelf handleReachabilityUpdate:flags];
                        }
                        CFRelease(reachability);
                    });
                }
            }
        }
        static dispatch_once_t networkInfoOnceToken;
        dispatch_once(&networkInfoOnceToken, ^{
            _networkInfo = [CTTelephonyNetworkInfo new];
        });
#endif
        [self initDeviceID:cleverTapID];
#if !CLEVERTAP_TVOS
        // Posted only while the app has battery monitoring on, so batt and chg stay current between
        // foregrounds. Removed in dealloc.
        for (NSNotificationName name in @[UIDeviceBatteryLevelDidChangeNotification, UIDeviceBatteryStateDidChangeNotification]) {
            [[NSNotificationCenter defaultCenter] addObserver:self
                                                     selector:@selector(batteryDidChange:)
                                                         name:name
                                                       object:nil];
        }
#endif
        // Start early so it usually lands before the first App Launched.
        if (![CTUIUtils runningInsideAppExtension]) {
            [self refreshPushStatus];
        }
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
#if !CLEVERTAP_NO_REACHABILITY_SUPPORT
    // Give back this instance's hold on the shared network cost monitor.
    if (_networkInfoUpdatesEnabled) {
        [[CTNetworkCostMonitor shared] stop];
    }
    if (_reachability) {
        SCNetworkReachabilitySetCallback(_reachability, NULL, NULL);
        SCNetworkReachabilitySetDispatchQueue(_reachability, NULL);
        CFRelease(_reachability);
        _reachability = NULL;
    }
#endif
}

- (NSString *)description {
    return [NSString stringWithFormat:@"CleverTap.DeviceInfo.%@", self.config.accountId];
}

- (NSString *)deviceId {
    return [self getDeviceID] ? [self getDeviceID] : self.fallbackDeviceId;
}

- (void)setDeviceId:(NSString *)deviceId {
    _deviceId = deviceId;
}

- (BOOL)isErrorDeviceID {
    return [self.deviceId hasPrefix:kCLTAP_ERROR_PROFILE_PREFIX];
}

+ (NSString *)getIDFV {
    NSString *identifier = [[[UIDevice currentDevice] identifierForVendor] UUIDString];
    if (identifier && ![identifier isEqualToString:@"00000000-0000-0000-0000-000000000000"]) {
        identifier = [[identifier stringByReplacingOccurrencesOfString:@"-" withString:@""] lowercaseString];
    } else {
        identifier = nil;
    }
    return identifier;
}

+ (NSString *)getPlatformName {
    struct utsname systemInfo;
    uname(&systemInfo);
    if (uname(&systemInfo) == EXIT_SUCCESS) {
        return @(systemInfo.machine);
    }
    return @"";
}

- (void)initDeviceID:(NSString *)cleverTapID {
    @try {
        [deviceIDLock lock];
        
        _idfv = _idfv ? _idfv : [[self class] getIDFV];
        if (!self.config.disableIDFV && _idfv && [_idfv length] > 5) {
            self.vendorIdentifier = _idfv;
        }
        CleverTapLogInfo(self.config.logLevel, @"%s", !self.config.disableIDFV ? "CleverTap IDFV usage enabled" : "CleverTap IDFV usage disabled");
        
        // set the fallbackdeviceId on launch, in the event this instance had a fallbackid on last close
        self.fallbackDeviceId = [self getStoredFallbackDeviceID];
        
        if (!self.config.useCustomCleverTapId && cleverTapID != nil) {
            NSString *errorString = [NSString stringWithFormat:@"%@: CleverTapUseCustomId has not been specified in the Info.plist/instance configuration. Custom CleverTap ID: %@ will not be used.", self, cleverTapID];
            CleverTapLogInfo(self.config.logLevel, @"%@", errorString);
            [self recordDeviceError:errorString];
        }
        
        // Is the device ID already present?
        NSString *existingDeviceID = [self getDeviceID];
        if (existingDeviceID) {
            if (self.config.useCustomCleverTapId && cleverTapID && ![[existingDeviceID substringFromIndex:2] isEqualToString:cleverTapID]) {
                NSString *errorString = [NSString stringWithFormat:@"%@: CleverTap ID: %@ already exists. Unable to set custom CleverTap ID: %@", self,  existingDeviceID, cleverTapID];
                CleverTapLogInfo(self.config.logLevel, @"%@", errorString);
                [self recordDeviceError:errorString];
            }
            self.deviceId = existingDeviceID;
            return;
        }
        
        if (self.config.useCustomCleverTapId) {
            [self forceUpdateCustomDeviceID:cleverTapID];
            return;
        }
        
        if (self.vendorIdentifier) {
            [self forceUpdateDeviceID:[NSString stringWithFormat:@"-v%@", self.vendorIdentifier]];
            return;
        }
        
        // Nothing? Generate one
        [self forceNewDeviceID];
        
    } @finally {
        [deviceIDLock unlock];
    }
}

- (NSString *)deviceIdStorageKey {
    return [NSString stringWithFormat:@"%@:%@", self.config.accountId, kCLTAP_DEVICE_ID_TAG];
}

- (NSString *)fallbackDeviceIdStorageKey {
    return [NSString stringWithFormat:@"%@:%@", self.config.accountId, kCLTAP_FALLBACK_DEVICE_ID_TAG];
}

- (NSString *)getDeviceID {
    NSString *deviceID;
    @try {
        [deviceIDLock lock];
        // Try to get the device ID from persistent storage
        // if default instance try legacy key first
        if (self.config.isDefaultInstance) {
            deviceID = [CTPreferences getStringForKey:kCLTAP_DEVICE_ID_TAG withResetValue:nil];
            if (deviceID
                && [[deviceID stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] isEqualToString:@""]) {
                deviceID = nil;
            }
            
            if (deviceID) {
                [self forceUpdateDeviceID:deviceID];
            }
        }
        
        if (!deviceID) {
            deviceID = [CTPreferences getStringForKey:[self deviceIdStorageKey] withResetValue:nil];
        }
        
        if (deviceID
            && [[deviceID stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] isEqualToString:@""]) {
            deviceID = nil;
        }
        return deviceID;
    } @finally {
        [deviceIDLock unlock];
    }
}

- (void)forceNewDeviceID {
    [self forceUpdateDeviceID:[self generateGUID]];
}

- (NSString *)generateGUID {
    NSString *guid = [[NSUUID UUID] UUIDString];
    guid = [guid stringByReplacingOccurrencesOfString:@"-" withString:@""];
    guid = [NSString stringWithFormat:@"-%@", guid];
    return [guid lowercaseString];
}

- (NSString *)generateFallbackGUID {
    NSString *guid = [[NSUUID UUID] UUIDString];
    guid = [guid stringByReplacingOccurrencesOfString:@"-" withString:@""];
    guid = [NSString stringWithFormat:@"%@%@", kCLTAP_ERROR_PROFILE_PREFIX ,guid];
    return [guid lowercaseString];
}

- (void)forceUpdateDeviceID:(NSString *)newDeviceID {
    @try {
        [deviceIDLock lock];
        // deviceId getter uses the value from CTPreferences,
        // persist first and then set the property, so KVO works
        [CTPreferences putString:newDeviceID forKey:[self deviceIdStorageKey]];
        self.deviceId = newDeviceID;
    } @finally {
        [deviceIDLock unlock];
    }
}

- (NSString *)getStoredFallbackDeviceID {
    NSString *fallbackdeviceID;
    NSString *storageKey = [NSString stringWithFormat:@"%@:%@", self.config.accountId, kCLTAP_FALLBACK_DEVICE_ID_TAG];
    fallbackdeviceID = [CTPreferences getStringForKey:storageKey withResetValue:nil];
    if (fallbackdeviceID
        && [[fallbackdeviceID stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] isEqualToString:@""]) {
        fallbackdeviceID = nil;
    }
    return fallbackdeviceID;
}
- (NSString *)findOrCreateFallbackDeviceID {
    NSString *fallbackDeviceID = [self getStoredFallbackDeviceID];
    if (!fallbackDeviceID) {
        fallbackDeviceID = [self generateFallbackGUID];
        [CTPreferences putString:fallbackDeviceID forKey:[self fallbackDeviceIdStorageKey]];
    }
    return fallbackDeviceID;
}

- (void)forceUpdateCustomDeviceID:(NSString *)cleverTapID {
    if ([CTUtils isValidCleverTapId:cleverTapID]) {
        [self forceUpdateDeviceID:[NSString stringWithFormat:@"-h%@", cleverTapID]];
        CleverTapLogInfo(self.config.logLevel, @"%@: Updating CleverTap ID to custom CleverTap ID: %@", self, cleverTapID);
    } else {
        // clear the guid for current user
        [self forceRemoveDeviceID];
        if (!self.fallbackDeviceId) {
            self.fallbackDeviceId = [self findOrCreateFallbackDeviceID];
        }
        NSString *errorString = [NSString stringWithFormat:@"%@: Attempted to set invalid custom CleverTap ID: %@, falling back to default error CleverTap ID: %@", self, cleverTapID, self.fallbackDeviceId];
        CleverTapLogInfo(self.config.logLevel, @"%@", errorString);
        [self recordDeviceError:errorString];
    }
}

- (void)forceRemoveDeviceID {
    self.deviceId = nil;
    [CTPreferences removeObjectForKey:[self deviceIdStorageKey]];
}

- (void)recordDeviceError: (NSString *)errorString {
    CTValidationResult *error = [[CTValidationResult alloc] init];
    [error setErrorCode:CTValidationErrorCustomID];
    [error setErrorDesc:[NSString stringWithFormat:@"%@", errorString]];
    @synchronized (_validationErrors) {
        [_validationErrors addObject:error];
    }
}

- (void)setValidationErrors:(NSMutableArray *)validationErrors {
    _validationErrors = validationErrors;
}

- (NSMutableArray *)validationErrors {
    @synchronized (_validationErrors) {
        NSMutableArray *errors = [NSMutableArray arrayWithArray:_validationErrors];
        [_validationErrors removeAllObjects];
        return errors;
    }
}

- (NSString *)sdkVersion {
    if (!_sdkVersion) {
        _sdkVersion = WR_SDK_REVISION;
    }
    return _sdkVersion;
}

- (NSString *)appVersion {
    if (!_appVersion) {
        _appVersion = [NSBundle mainBundle].infoDictionary[@"CFBundleShortVersionString"];
    }
    return _appVersion;
}

- (NSString *)bundleId {
    if (!_bundleId) {
        _bundleId = [NSBundle mainBundle].infoDictionary[@"CFBundleIdentifier"];
    }
    return _bundleId;
}

- (NSString *)appBuild {
    if (!_build) {
        _build = [NSBundle mainBundle].infoDictionary[@"CFBundleVersion"];
    }
    return _build;
}

- (NSString *)osName {
#if TARGET_OS_TV
    return @"tvOS";
#else
    return @"iOS";
#endif
}

- (NSString *)osVersion {
    if (!_osVersion) {
        _osVersion = [[UIDevice currentDevice] systemVersion];
    }
    return _osVersion;
}

- (NSString *)manufacturer {
    return @"Apple";
}

- (NSString *)model {
    @synchronized (self) {
        if (!_model) {
            _model = [[self class] getPlatformName];
        }
    }
    return _model;
}

- (NSString *)deviceWidth {
    if (!_deviceWidth) {
        float scale = [[UIScreen mainScreen] scale];
        float ppi = scale * ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad ? 132 : 163);
        float width = ([[UIScreen mainScreen] bounds].size.width * scale);
        float rWidth = width / ppi;
        _deviceWidth = [NSString stringWithFormat:@"%.2f", [CTUtils toTwoPlaces:rWidth]];
    }
    return _deviceWidth;
}

- (NSString *)deviceHeight {
    if (!_deviceHeight) {
        float scale = [[UIScreen mainScreen] scale];
        float ppi = scale * ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad ? 132 : 163);
        float height = ([[UIScreen mainScreen] bounds].size.height * scale);
        float rHeight = height / ppi;
        _deviceHeight = [NSString stringWithFormat:@"%.2f", [CTUtils toTwoPlaces:rHeight]];
    }
    return _deviceHeight;
}

- (NSString *)timeZone {
    if (!_timeZone) {
        _timeZone = [NSTimeZone localTimeZone].name;
    }
    return _timeZone;
}

- (NSNumber *)deviceType {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        switch ([[UIDevice currentDevice] userInterfaceIdiom]) {
            case UIUserInterfaceIdiomPhone:
                _deviceType = @1;
                break;
            case UIUserInterfaceIdiomPad:
                _deviceType = @2;
                break;
            case UIUserInterfaceIdiomTV:
                _deviceType = @3;
                break;
            default:
                _deviceType = @0;
                break;
        }
    });
    return _deviceType;
}

- (BOOL)lowPowerModeEnabled {
    return [[NSProcessInfo processInfo] isLowPowerModeEnabled];
}

- (NSNumber *)thermalState {
    return @([[NSProcessInfo processInfo] thermalState]);
}

- (void)refreshDisplaySettings {
    // Trait collections and accessibility state are UIKit reads, so they must happen on the main thread.
    if (![NSThread isMainThread]) {
        [CTUtils runAsyncMainQueue:^{
            [self refreshDisplaySettings];
        }];
        return;
    }

#if !CLEVERTAP_TVOS
    // UIDevice has no battery API on tvOS.
    [self refreshBattery];
#endif
    self.boldText = @(UIAccessibilityIsBoldTextEnabled());
    self.reduceMotion = @(UIAccessibilityIsReduceMotionEnabled());

    // The key window follows an app's own light or dark override. Without one yet, use the window scene's
    // traits, so the first App Launched still carries the values. UIScreen.mainScreen is deprecated in iOS 26.
    UIWindow *keyWindow = [CTUIUtils getKeyWindow];
    UITraitCollection *traits = keyWindow ? keyWindow.traitCollection : [[self class] windowSceneForTraits].traitCollection;
    self.darkMode = [[self class] darkModeForInterfaceStyle:traits.userInterfaceStyle];
    self.textSize = [[self class] textSizeForContentSizeCategory:traits.preferredContentSizeCategory];
}

// The foreground active window scene, else any window scene. nil in an app extension.
+ (UIWindowScene *)windowSceneForTraits {
    UIWindowScene *fallback;
    for (UIScene *scene in [CTUIUtils getSharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        if (scene.activationState == UISceneActivationStateForegroundActive) return (UIWindowScene *)scene;
        if (!fallback) fallback = (UIWindowScene *)scene;
    }
    return fallback;
}

+ (NSNumber *)darkModeForInterfaceStyle:(UIUserInterfaceStyle)style {
    if (style == UIUserInterfaceStyleUnspecified) return nil;
    // Box as BOOL so it serializes as true/false, not 0/1.
    return @((BOOL)(style == UIUserInterfaceStyleDark));
}

#if !CLEVERTAP_TVOS
- (void)batteryDidChange:(NSNotification *)notification {
    // UIDevice is read on the main thread.
    if ([NSThread isMainThread]) {
        [self refreshBattery];
        return;
    }
    __weak CTDeviceInfo *weakSelf = self;
    [CTUtils runAsyncMainQueue:^{
        [weakSelf refreshBattery];
    }];
}

- (void)refreshBattery {
    UIDevice *device = [UIDevice currentDevice];
    // Monitoring is an app-wide switch, so only read when the app has turned it on.
    if (!device.isBatteryMonitoringEnabled) {
        self.batteryLevelBand = nil;
        self.charging = nil;
        return;
    }
    self.batteryLevelBand = [[self class] batteryBandForLevel:device.batteryLevel];
    UIDeviceBatteryState state = device.batteryState;
    self.charging = (state == UIDeviceBatteryStateUnknown) ? nil
        : @((BOOL)(state == UIDeviceBatteryStateCharging || state == UIDeviceBatteryStateFull));
}
#endif

+ (NSNumber *)batteryBandForLevel:(float)level {
    // 0 to 1, or -1 when unknown.
    if (level < 0 || level > 1) return nil;
    long percent = lroundf(level * 100);
    return @((percent / 10) * 10);
}

- (NSNumber *)ramTier {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        _ramTier = [[self class] ramTierForBytes:[NSProcessInfo processInfo].physicalMemory];
    });
    return _ramTier;
}

+ (NSNumber *)ramTierForBytes:(unsigned long long)bytes {
    // Rounds up, so 7.5 GB is the 8 GB tier. 16 means 16 or more.
    double gigabytes = (double)bytes / (1024.0 * 1024.0 * 1024.0);
    for (NSNumber *tier in @[@1, @2, @3, @4, @6, @8, @12]) {
        if (gigabytes <= tier.doubleValue) return tier;
    }
    return @16;
}

- (NSNumber *)cpuCount {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        _cpuCount = @([NSProcessInfo processInfo].processorCount);
    });
    return _cpuCount;
}

- (NSNumber *)metered {
#if !CLEVERTAP_TVOS
    return [CTNetworkCostMonitor shared].metered;
#else
    return nil;
#endif
}

- (NSNumber *)lowData {
#if !CLEVERTAP_TVOS
    return [CTNetworkCostMonitor shared].lowData;
#else
    return nil;
#endif
}

- (void)refreshPushStatus {
    // Keeps the last value while pending, since App Launched can be built before this read lands.
    // Completes on a system background queue, so pushStatus is atomic.
    [[UNUserNotificationCenter currentNotificationCenter] getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
        self.pushStatus = @(settings.authorizationStatus);
    }];
}

+ (NSString *)textSizeForContentSizeCategory:(UIContentSizeCategory)category {
    static NSDictionary<UIContentSizeCategory, NSString *> *textSizes;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        textSizes = @{
            UIContentSizeCategoryExtraSmall: @"xs",
            UIContentSizeCategorySmall: @"s",
            UIContentSizeCategoryMedium: @"m",
            UIContentSizeCategoryLarge: @"l",
            UIContentSizeCategoryExtraLarge: @"xl",
            UIContentSizeCategoryExtraExtraLarge: @"xxl",
            UIContentSizeCategoryExtraExtraExtraLarge: @"xxxl",
            UIContentSizeCategoryAccessibilityMedium: @"ax1",
            UIContentSizeCategoryAccessibilityLarge: @"ax2",
            UIContentSizeCategoryAccessibilityExtraLarge: @"ax3",
            UIContentSizeCategoryAccessibilityExtraExtraLarge: @"ax4",
            UIContentSizeCategoryAccessibilityExtraExtraExtraLarge: @"ax5"
        };
    });
    return category ? textSizes[category] : nil;
}

#if !CLEVERTAP_NO_REACHABILITY_SUPPORT

- (NSString *)carrier {
    if (!_carrier) {
        if (@available(iOS 16.0, *)) {
            // CTCarrier is deprecated above iOS version 16 with no replacements so carrierName will be empty.
            _carrier = @"";
        } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            _carrier = [self getCarrier].carrierName ?: @"";
#pragma clang diagnostic pop
        }
    }
    return _carrier;
}

- (NSString *)countryCode {
    if (!_countryCode) {
        if (@available(iOS 16.0, *)) {
            // CTCarrier is deprecated above iOS version 16 with no replacements so used NSLocale to get isoCountryCode.
            NSLocale *currentLocale = [NSLocale currentLocale];
            _countryCode = [currentLocale objectForKey:NSLocaleCountryCode];
        } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            _countryCode =  [self getCarrier].isoCountryCode ?: @"";
#pragma clang diagnostic pop
        }
    }
    return _countryCode;
}

- (NSString *)radio {
    // nil until the read started by setNetworkInfoUpdatesEnabled: lands. No telephony read on the caller's thread.
    return self.currentRadio;
}

// One serial queue for every radio read, for all instances. They share one CTTelephonyNetworkInfo, and
// no caller's thread waits on it.
+ (dispatch_queue_t)radioQueue {
    static dispatch_queue_t queue;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        queue = dispatch_queue_create("com.clevertap.deviceInfo.radioQueue", DISPATCH_QUEUE_SERIAL);
    });
    return queue;
}

- (void)radioAccessTechnologyDidChange:(NSNotification *)notification {
    __weak CTDeviceInfo *weakSelf = self;
    dispatch_async([[self class] radioQueue], ^{
        [weakSelf updateRadio];
    });
}

// Runs on radioQueue.
- (void)updateRadio {
    NSString *radio = [self getCurrentRadioAccessTechnology] ?: @"";
    self.currentRadio = radio;
    CleverTapLogStaticInternal(@"Updated radio to %@", radio);
}

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
- (CTCarrier *)getCarrier {
    if (@available(iOS 12.0, *)) {
        NSString *providerKey = _networkInfo.serviceSubscriberCellularProviders.allKeys.lastObject;
        return _networkInfo.serviceSubscriberCellularProviders[providerKey];
    } else {
        
        return _networkInfo.subscriberCellularProvider;
    }
}
#pragma clang diagnostic pop

- (NSString *)getCurrentRadioAccessTechnology {
    __block NSString *radioValue;
    if (@available(iOS 12, *)) {
        NSDictionary *radioDict = _networkInfo.serviceCurrentRadioAccessTechnology;
        [radioDict enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSString *value, BOOL * _Nonnull stop) {
            if (value && [value hasPrefix:@"CTRadioAccessTechnology"]) {
                radioValue = [NSString stringWithString:[value substringFromIndex:23]];
            }
        }];
    } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        NSString *radio = _networkInfo.currentRadioAccessTechnology;
#pragma clang diagnostic pop
        if (radio && [radio hasPrefix:@"CTRadioAccessTechnology"]) {
            radioValue = [radio substringFromIndex:23];
        }
    }
    return radioValue;
}
#endif

- (void)setNetworkInfoUpdatesEnabled:(BOOL)enabled {
    // tvOS has no radio and no network cost monitor, so there is nothing to watch.
#if !CLEVERTAP_NO_REACHABILITY_SUPPORT
    @synchronized (self) {
        if (enabled == _networkInfoUpdatesEnabled) return;
        _networkInfoUpdatesEnabled = enabled;
        if (enabled) {
            // Keeps radio current, e.g. LTE to 5G. Clear the cached value first, since it was not
            // updated while the listener was off. Removed in dealloc.
            self.currentRadio = nil;
            [[NSNotificationCenter defaultCenter] addObserver:self
                                                     selector:@selector(radioAccessTechnologyDidChange:)
                                                         name:CTServiceRadioAccessTechnologyDidChangeNotification
                                                       object:nil];
            // First read off the caller's thread, which is the main thread at app launch.
            __weak CTDeviceInfo *weakSelf = self;
            dispatch_async([[self class] radioQueue], ^{
                [weakSelf updateRadio];
            });
            [[CTNetworkCostMonitor shared] start];
        } else {
            [[NSNotificationCenter defaultCenter] removeObserver:self
                                                            name:CTServiceRadioAccessTechnologyDidChangeNotification
                                                          object:nil];
            [[CTNetworkCostMonitor shared] stop];
        }
    }
#endif
}

- (NSLocale *)systemLocale {
    if (!_systemLocale) {
        NSLocale *currentLocale = [NSLocale currentLocale];
        
        NSString *language = [[NSLocale preferredLanguages] firstObject];
        if (!language || [language  isEqualToString:@""] ){
            language = @"xx";
        }
        
        NSString *country = [currentLocale objectForKey:NSLocaleCountryCode];
        if (!country || [country  isEqualToString:@""]){
            country = @"XX";
        }
        
        NSString *currentLocaleString = [NSString stringWithFormat:@"%@_%@",
                                         language,country];
        _systemLocale = [[NSLocale alloc] initWithLocaleIdentifier:currentLocaleString];
    }
    return _systemLocale;
}

@end
