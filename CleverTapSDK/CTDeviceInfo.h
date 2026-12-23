#import <Foundation/Foundation.h>

@class CleverTapInstanceConfig;
@class CTValidationResult;

@interface CTDeviceInfo : NSObject

@property (strong, readonly) NSString *sdkVersion;
@property (strong, readonly) NSString *appVersion;
@property (strong, readonly) NSString *appBuild;
@property (strong, readonly) NSString *bundleId;
@property (strong, readonly) NSString *osName;
@property (strong, readonly) NSString *osVersion;
@property (strong, readonly) NSString *manufacturer;
@property (atomic, readonly) NSString *model;
@property (strong, readonly) NSString *carrier;
@property (strong, readonly) NSString *countryCode;
@property (strong, readonly) NSString *timeZone;
@property (strong, readonly) NSString *radio;
@property (strong, readonly) NSString *vendorIdentifier;
@property (strong, readonly) NSString *deviceWidth;
@property (strong, readonly) NSString *deviceHeight;
@property (atomic, readonly) NSString *deviceId;
@property (atomic, readonly) NSString *fallbackDeviceId;
@property (atomic, readwrite) NSString *library;
@property (assign, readonly) BOOL wifi;
// NO until the first reachability result, so wifi is left out of af until then. Always NO on tvOS.
@property (assign, readonly) BOOL wifiKnown;
@property (assign, readonly) BOOL isOnline;
@property (assign, readonly) BOOL enableFileProtection;
@property (strong, readonly) NSMutableArray<CTValidationResult*>* validationErrors;
@property (strong, readonly) NSLocale *systemLocale;
// 1 iPhone, 2 iPad, 3 Apple TV, 0 anything else.
@property (strong, readonly) NSNumber *deviceType;
@property (assign, readonly) BOOL lowPowerModeEnabled;
// NSProcessInfoThermalState raw value, 0 to 3.
@property (strong, readonly) NSNumber *thermalState;
// Set by refreshDisplaySettings, nil until then.
@property (atomic, strong, readonly) NSNumber *darkMode;
@property (atomic, strong, readonly) NSString *textSize;
@property (atomic, strong, readonly) NSNumber *reduceMotion;
// Raw UNAuthorizationStatus (0 not asked, 1 denied, 2 allowed, 3 provisional, 4 ephemeral), nil until read.
@property (atomic, strong, readonly) NSNumber *pushStatus;
// Battery in 10% steps and charging state. nil unless the app has turned on battery monitoring.
@property (atomic, strong, readonly) NSNumber *batteryLevelBand;
@property (atomic, strong, readonly) NSNumber *charging;
// Bold Text, set by refreshDisplaySettings.
@property (atomic, strong, readonly) NSNumber *boldText;
// RAM tier in GB (1, 2, 3, 4, 6, 8, 12 or 16 and up) and CPU core count.
@property (strong, readonly) NSNumber *ramTier;
@property (strong, readonly) NSNumber *cpuCount;
// Cellular or hotspot, and Low Data Mode. nil while unknown, only sent with network info reporting on.
@property (strong, readonly) NSNumber *metered;
@property (strong, readonly) NSNumber *lowData;

- (instancetype)initWithConfig:(CleverTapInstanceConfig *)config andCleverTapID:(NSString *)cleverTapID;
- (void)forceUpdateDeviceID:(NSString *)newDeviceID;
- (void)forceNewDeviceID;
- (void)forceUpdateCustomDeviceID:(NSString *)cleverTapID;
- (BOOL)isErrorDeviceID;
- (void)refreshDisplaySettings;
- (void)refreshPushStatus;
// Radio, metered and lowData are only sent with network info reporting on, so they are only watched then.
- (void)setNetworkInfoUpdatesEnabled:(BOOL)enabled;
@end
