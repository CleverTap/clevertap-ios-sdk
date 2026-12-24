//
//  CTDeviceInfoTest.m
//  CleverTapSDKTests
//
//  Created by Aishwarya Nanna on 17/02/23.
//  Copyright © 2023 CleverTap. All rights reserved.
//

#import <XCTest/XCTest.h>
#import <SystemConfiguration/SystemConfiguration.h>
#import <CoreTelephony/CTTelephonyNetworkInfo.h>
#import <UserNotifications/UserNotifications.h>
#import <OCMock/OCMock.h>
#import <stdatomic.h>
#import "CTDeviceInfo.h"
#import "CTConstants.h"
#import "CTUIUtils.h"
#import "CleverTapInstanceConfig.h"
#if __has_include(<CleverTapSDK/CleverTapSDK-Swift.h>)
#import <CleverTapSDK/CleverTapSDK-Swift.h>
#else
#import "CleverTapSDK-Swift.h"
#endif

@interface CTDeviceInfo (Tests)
+ (NSString *)textSizeForContentSizeCategory:(UIContentSizeCategory)category;
+ (NSNumber *)darkModeForInterfaceStyle:(UIUserInterfaceStyle)style;
+ (NSNumber *)batteryBandForLevel:(float)level;
+ (NSNumber *)ramTierForBytes:(unsigned long long)bytes;
+ (BOOL)isOnlineForFlags:(SCNetworkReachabilityFlags)flags;
- (void)handleReachabilityUpdate:(SCNetworkReachabilityFlags)flags;
- (void)updateRadio;
+ (dispatch_queue_t)radioQueue;
- (NSString *)getCurrentRadioAccessTechnology;
@end

// Stands in for the system's answer: tells the test when a reachability update arrives, and passes on the
// flags the test chose, so the result does not depend on the host's network.
static void (^reachabilityProbe)(void);
static SCNetworkReachabilityFlags reachabilityProbeFlags;
// When set, updates are dropped, so the instance keeps the state it started from.
static BOOL reachabilityProbeDropsUpdates;

@interface CTReachabilityProbeDeviceInfo : CTDeviceInfo
@end

@implementation CTReachabilityProbeDeviceInfo
- (void)handleReachabilityUpdate:(SCNetworkReachabilityFlags)flags {
    if (reachabilityProbeDropsUpdates) return;
    [super handleReachabilityUpdate:reachabilityProbeFlags];
    if (reachabilityProbe) reachabilityProbe();
}
@end

// Stands in for UIApplication, so a test controls which scenes are connected.
@interface CTFakeSceneApplication : NSObject
@property (nonatomic, strong) NSSet<UIScene *> *connectedScenes;
@end

@implementation CTFakeSceneApplication
@end

@interface CTDeviceInfoTest : XCTestCase
@property (nonatomic, strong) CTDeviceInfo *classObject;
@end

@implementation CTDeviceInfoTest

- (void)setUp {
    self.classObject = [[CTDeviceInfo alloc] init];
}

- (void)tearDown {
    // Put teardown code here. This method is called after the invocation of each test method in the class.
}

- (void)test_initWithConfig{
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount" accountToken:@"testToken"];
    _classObject = [_classObject initWithConfig:config andCleverTapID:@"testAccount"];
    
    XCTAssertNotNil([_classObject deviceId]);
}

- (void)test_forceUpdateDeviceID{
    [_classObject forceUpdateDeviceID:@"test_device_id"];
    
    XCTAssertNotNil([_classObject deviceId]);
    XCTAssertEqualObjects([_classObject deviceId], @"test_device_id");
}

- (void)test_forceNewDeviceID{
    [_classObject forceNewDeviceID];
    
    XCTAssertNotNil([_classObject deviceId]);
    XCTAssertEqual([[[_classObject deviceId] componentsSeparatedByString:@"-"] count], 2);
    XCTAssertTrue([[_classObject deviceId] hasPrefix:@"-"]);
}

- (void)test_forceUpdateCustomDeviceID{
    [_classObject forceUpdateCustomDeviceID:@"test_custom_ctID"];
    
    XCTAssertNotNil([_classObject deviceId]);
    XCTAssertEqualObjects([_classObject deviceId], @"-htest_custom_ctID");
    XCTAssertTrue([[_classObject deviceId] hasPrefix:@"-h"]);
}

- (void)test_forceUpdateCustomDeviceID_withInvalidCTid{
    [_classObject forceUpdateCustomDeviceID:@"#test_custom_ctID"];
    
    XCTAssertNotNil([_classObject deviceId]);
    XCTAssertNotNil([_classObject fallbackDeviceId]);
    XCTAssertEqualObjects([_classObject deviceId], [_classObject fallbackDeviceId]);
}

- (void)test_isErrorDeviceID_withErrorID{
    [_classObject forceUpdateDeviceID:@"-itest_error_device_id"];
    
    XCTAssertNotNil([_classObject deviceId]);
    XCTAssertTrue([_classObject isErrorDeviceID]);
}

- (void)test_isErrorDeviceID_withoutErrorID{
    [_classObject forceUpdateDeviceID:@"test_error_device_id"];
    
    XCTAssertNotNil([_classObject deviceId]);
    XCTAssertFalse([_classObject isErrorDeviceID]);
}

- (void)test_textSizeForContentSizeCategory{
    XCTAssertEqualObjects([CTDeviceInfo textSizeForContentSizeCategory:UIContentSizeCategoryExtraSmall], @"xs");
    XCTAssertEqualObjects([CTDeviceInfo textSizeForContentSizeCategory:UIContentSizeCategoryLarge], @"l");
    XCTAssertEqualObjects([CTDeviceInfo textSizeForContentSizeCategory:UIContentSizeCategoryExtraExtraExtraLarge], @"xxxl");
    XCTAssertEqualObjects([CTDeviceInfo textSizeForContentSizeCategory:UIContentSizeCategoryAccessibilityMedium], @"ax1");
    XCTAssertEqualObjects([CTDeviceInfo textSizeForContentSizeCategory:UIContentSizeCategoryAccessibilityExtraExtraExtraLarge], @"ax5");
    XCTAssertNil([CTDeviceInfo textSizeForContentSizeCategory:UIContentSizeCategoryUnspecified]);
    XCTAssertNil([CTDeviceInfo textSizeForContentSizeCategory:nil]);
}

- (void)test_refreshDisplaySettings_fromBackgroundQueue_readsOnMainThread{
    // Stub the key window so the test doesn't depend on the host's windows.
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 10, 10)];
    window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    __block BOOL readOnMainThread = NO;
    id mockUIUtils = OCMClassMock([CTUIUtils class]);
    [self addTeardownBlock:^{
        [mockUIUtils stopMocking];
    }];
    OCMStub([mockUIUtils getKeyWindow]).andDo(^(NSInvocation *invocation) {
        readOnMainThread = [NSThread isMainThread];
        __unsafe_unretained UIWindow *keyWindow = window;
        [invocation setReturnValue:&keyWindow];
    });

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        [self.classObject refreshDisplaySettings];
    });
    NSPredicate *refreshed = [NSPredicate predicateWithBlock:^BOOL(CTDeviceInfo *deviceInfo, NSDictionary *bindings) {
        return deviceInfo.reduceMotion != nil;
    }];
    [self waitForExpectations:@[[self expectationForPredicate:refreshed evaluatedWithObject:_classObject handler:nil]] timeout:2.0];

    XCTAssertTrue(readOnMainThread);
    XCTAssertEqualObjects([_classObject darkMode], @YES);
    XCTAssertNotNil([_classObject textSize]);
}

// A window scene with the given state and traits.
- (id)windowSceneWithState:(UISceneActivationState)state style:(UIUserInterfaceStyle)style size:(UIContentSizeCategory)size {
    id traits = OCMClassMock([UITraitCollection class]);
    OCMStub([traits userInterfaceStyle]).andReturn(style);
    OCMStub([traits preferredContentSizeCategory]).andReturn(size);
    id scene = OCMClassMock([UIWindowScene class]);
    OCMStub([scene activationState]).andReturn(state);
    OCMStub([scene traitCollection]).andReturn(traits);
    [self addTeardownBlock:^{
        [scene stopMocking];
        [traits stopMocking];
    }];
    return scene;
}

- (void)test_refreshDisplaySettings_withoutAKeyWindow_readsTheForegroundSceneTraits{
    // BaseTestCase mocks UIApplication for the whole run, so the test brings its own app and scenes.
    id background = [self windowSceneWithState:UISceneActivationStateBackground style:UIUserInterfaceStyleLight size:UIContentSizeCategorySmall];
    id foreground = [self windowSceneWithState:UISceneActivationStateForegroundActive style:UIUserInterfaceStyleDark size:UIContentSizeCategoryExtraLarge];
    CTFakeSceneApplication *application = [CTFakeSceneApplication new];
    application.connectedScenes = [NSSet setWithObjects:background, foreground, nil];
    id mockUIUtils = OCMClassMock([CTUIUtils class]);
    [self addTeardownBlock:^{
        [mockUIUtils stopMocking];
    }];
    OCMStub([mockUIUtils getKeyWindow]).andReturn(nil);
    OCMStub([mockUIUtils getSharedApplication]).andReturn(application);

    [_classObject refreshDisplaySettings];

    XCTAssertEqualObjects([_classObject reduceMotion], @(UIAccessibilityIsReduceMotionEnabled()));
    XCTAssertEqualObjects([_classObject darkMode], @YES);
    XCTAssertEqualObjects([_classObject textSize], @"xl");
}

- (void)test_refreshDisplaySettings_withoutAKeyWindow_fallsBackToABackgroundScene{
    id background = [self windowSceneWithState:UISceneActivationStateBackground style:UIUserInterfaceStyleLight size:UIContentSizeCategorySmall];
    CTFakeSceneApplication *application = [CTFakeSceneApplication new];
    application.connectedScenes = [NSSet setWithObject:background];
    id mockUIUtils = OCMClassMock([CTUIUtils class]);
    [self addTeardownBlock:^{
        [mockUIUtils stopMocking];
    }];
    OCMStub([mockUIUtils getKeyWindow]).andReturn(nil);
    OCMStub([mockUIUtils getSharedApplication]).andReturn(application);

    [_classObject refreshDisplaySettings];

    XCTAssertEqualObjects([_classObject darkMode], @NO);
    XCTAssertEqualObjects([_classObject textSize], @"s");
}

- (void)test_batteryBandForLevel_roundsDownToTenPercentSteps{
    XCTAssertEqualObjects([CTDeviceInfo batteryBandForLevel:0.47f], @40);
    XCTAssertEqualObjects([CTDeviceInfo batteryBandForLevel:0.0f], @0);
    XCTAssertEqualObjects([CTDeviceInfo batteryBandForLevel:0.09f], @0);
    XCTAssertEqualObjects([CTDeviceInfo batteryBandForLevel:0.999f], @100);
    XCTAssertEqualObjects([CTDeviceInfo batteryBandForLevel:1.0f], @100);
    XCTAssertNil([CTDeviceInfo batteryBandForLevel:-1.0f]);
}

- (void)test_ramTierForBytes_roundsUpToTheNextTier{
    unsigned long long gigabyte = 1024ULL * 1024ULL * 1024ULL;
    XCTAssertEqualObjects([CTDeviceInfo ramTierForBytes:gigabyte / 2], @1);
    XCTAssertEqualObjects([CTDeviceInfo ramTierForBytes:3 * gigabyte], @3);
    XCTAssertEqualObjects([CTDeviceInfo ramTierForBytes:(unsigned long long)(5.6 * gigabyte)], @6);
    XCTAssertEqualObjects([CTDeviceInfo ramTierForBytes:(unsigned long long)(7.5 * gigabyte)], @8);
    XCTAssertEqualObjects([CTDeviceInfo ramTierForBytes:(unsigned long long)(11.2 * gigabyte)], @12);
    XCTAssertEqualObjects([CTDeviceInfo ramTierForBytes:24 * gigabyte], @16);
}

- (void)test_ramTierAndCpuCount_comeFromProcessInfo{
    XCTAssertEqualObjects([_classObject cpuCount], @([NSProcessInfo processInfo].processorCount));
    XCTAssertEqualObjects([_classObject ramTier], [CTDeviceInfo ramTierForBytes:[NSProcessInfo processInfo].physicalMemory]);
}

- (void)test_refreshDisplaySettings_readsBoldText{
    [_classObject refreshDisplaySettings];

    XCTAssertEqualObjects([_classObject boldText], @(UIAccessibilityIsBoldTextEnabled()));
    XCTAssertEqual(CFGetTypeID((__bridge CFTypeRef)[_classObject boldText]), CFBooleanGetTypeID());
}

// The simulator's battery is always unknown, so these mock the device.
- (void)test_refreshDisplaySettings_leavesBatteryOutAndNeverTurnsOnMonitoring{
    id device = OCMClassMock([UIDevice class]);
    id deviceClass = OCMClassMock([UIDevice class]);
    [self addTeardownBlock:^{
        [deviceClass stopMocking];
    }];
    OCMStub([deviceClass currentDevice]).andReturn(device);
    OCMStub([device isBatteryMonitoringEnabled]).andReturn(NO);
    OCMReject([device setBatteryMonitoringEnabled:YES]);

    [_classObject refreshDisplaySettings];

    XCTAssertNil([_classObject batteryLevelBand]);
    XCTAssertNil([_classObject charging]);
    OCMVerifyAll(device);
}

- (void)test_refreshDisplaySettings_readsBatteryWhenTheAppMonitorsIt{
    id device = OCMClassMock([UIDevice class]);
    id deviceClass = OCMClassMock([UIDevice class]);
    [self addTeardownBlock:^{
        [deviceClass stopMocking];
    }];
    OCMStub([deviceClass currentDevice]).andReturn(device);
    OCMStub([device isBatteryMonitoringEnabled]).andReturn(YES);
    OCMStub([device batteryLevel]).andReturn(0.47f);
    OCMStub([device batteryState]).andReturn(UIDeviceBatteryStateCharging);

    [_classObject refreshDisplaySettings];

    XCTAssertEqualObjects([_classObject batteryLevelBand], @40);
    XCTAssertEqualObjects([_classObject charging], @YES);
}

- (void)test_batteryChangeNotification_refreshesBatteryWithoutAForeground{
    id device = OCMClassMock([UIDevice class]);
    id deviceClass = OCMClassMock([UIDevice class]);
    [self addTeardownBlock:^{
        [deviceClass stopMocking];
    }];
    OCMStub([deviceClass currentDevice]).andReturn(device);
    OCMStub([device isBatteryMonitoringEnabled]).andReturn(YES);
    OCMStub([device batteryLevel]).andReturn(0.47f);
    OCMStub([device batteryState]).andReturn(UIDeviceBatteryStateUnplugged);
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount" accountToken:@"testToken"];
    CTDeviceInfo *deviceInfo = [[CTDeviceInfo alloc] initWithConfig:config andCleverTapID:nil];
    XCTAssertNil([deviceInfo batteryLevelBand]);

    [[NSNotificationCenter defaultCenter] postNotificationName:UIDeviceBatteryLevelDidChangeNotification object:nil];

    XCTAssertEqualObjects([deviceInfo batteryLevelBand], @40);
    XCTAssertEqualObjects([deviceInfo charging], @NO);
}

- (void)test_darkModeForInterfaceStyle{
    NSNumber *dark = [CTDeviceInfo darkModeForInterfaceStyle:UIUserInterfaceStyleDark];
    NSNumber *light = [CTDeviceInfo darkModeForInterfaceStyle:UIUserInterfaceStyleLight];
    XCTAssertEqualObjects(dark, @YES);
    XCTAssertEqualObjects(light, @NO);
    XCTAssertNil([CTDeviceInfo darkModeForInterfaceStyle:UIUserInterfaceStyleUnspecified]);

    // JSON writes only CFBoolean numbers as true/false.
    XCTAssertEqual(CFGetTypeID((__bridge CFTypeRef)dark), CFBooleanGetTypeID());
    XCTAssertEqual(CFGetTypeID((__bridge CFTypeRef)light), CFBooleanGetTypeID());
}

- (void)test_deviceType_matchesIdiom{
    NSNumber *expected = [[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad ? @2 : @1;
    XCTAssertEqualObjects([_classObject deviceType], expected);
}

- (void)test_handleReachabilityUpdate_setsWifiAndOnline{
    [_classObject handleReachabilityUpdate:kSCNetworkReachabilityFlagsReachable];
    XCTAssertTrue([_classObject wifi]);
    XCTAssertTrue([_classObject isOnline]);

    [_classObject handleReachabilityUpdate:kSCNetworkReachabilityFlagsReachable | kSCNetworkReachabilityFlagsIsWWAN];
    XCTAssertFalse([_classObject wifi]);
    XCTAssertTrue([_classObject isOnline]);

    [_classObject handleReachabilityUpdate:kSCNetworkReachabilityFlagsReachable | kSCNetworkReachabilityFlagsConnectionRequired];
    XCTAssertTrue([_classObject wifi]);
    XCTAssertFalse([_classObject isOnline]);

    [_classObject handleReachabilityUpdate:0];
    XCTAssertFalse([_classObject wifi]);
    XCTAssertFalse([_classObject isOnline]);
}

- (void)test_reachabilityState_isPerInstance{
    CTDeviceInfo *other = [[CTDeviceInfo alloc] init];
    [_classObject handleReachabilityUpdate:kSCNetworkReachabilityFlagsReachable];
    [other handleReachabilityUpdate:0];

    XCTAssertTrue([_classObject wifi]);
    XCTAssertTrue([_classObject isOnline]);
    XCTAssertFalse([other wifi]);
    XCTAssertFalse([other isOnline]);
}

- (void)test_dealloc_withReachability_doesNotCrash{
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount" accountToken:@"testToken"];
    @autoreleasepool {
        CTDeviceInfo *deviceInfo = [[CTDeviceInfo alloc] initWithConfig:config andCleverTapID:nil];
        XCTAssertNotNil(deviceInfo);
    }
    // A new instance after the first is freed still gets working reachability.
    CTDeviceInfo *deviceInfo = [[CTDeviceInfo alloc] initWithConfig:config andCleverTapID:nil];
    [deviceInfo handleReachabilityUpdate:kSCNetworkReachabilityFlagsReachable];
    XCTAssertTrue([deviceInfo isOnline]);
}

- (void)test_initWithConfig_readsOnlineStateWithoutWaitingForAChange{
    [self addTeardownBlock:^{ reachabilityProbe = nil; }];
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount" accountToken:@"testToken"];

    // Online and offline, so the offline case can't pass on the default NO alone.
    for (NSNumber *flags in @[@(kSCNetworkReachabilityFlagsReachable), @0]) {
        XCTestExpectation *initialRead = [self expectationWithDescription:@"Initial reachability read."];
        // A real network change during the test would call it again.
        initialRead.assertForOverFulfill = NO;
        reachabilityProbeFlags = (SCNetworkReachabilityFlags)flags.unsignedIntValue;
        reachabilityProbe = ^{ [initialRead fulfill]; };

        // Nothing changes the network here, so only the read at init can deliver an update.
        CTDeviceInfo *deviceInfo = [[CTReachabilityProbeDeviceInfo alloc] initWithConfig:config andCleverTapID:nil];
        [self waitForExpectations:@[initialRead] timeout:5.0];
        reachabilityProbe = nil;

        BOOL online = flags.unsignedIntValue != 0;
        XCTAssertEqual([deviceInfo isOnline], online);
        XCTAssertEqual([deviceInfo wifi], online);
    }
}

- (void)test_initWithConfig_startsThePushStatusRead{
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount" accountToken:@"testToken"];
    CTDeviceInfo *deviceInfo = [[CTDeviceInfo alloc] initWithConfig:config andCleverTapID:nil];

    NSPredicate *cached = [NSPredicate predicateWithBlock:^BOOL(CTDeviceInfo *info, NSDictionary *bindings) {
        return info.pushStatus != nil;
    }];
    [self waitForExpectations:@[[self expectationForPredicate:cached evaluatedWithObject:deviceInfo handler:nil]] timeout:2.0];
}

// Radio reads run on one serial queue. Waiting for it to empty means every read asked for so far is done.
- (void)waitForRadioReads {
    dispatch_sync([CTDeviceInfo radioQueue], ^{});
}

- (void)test_radio_updatesOnRadioAccessTechnologyChange{
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount" accountToken:@"testToken"];
    CTDeviceInfo *deviceInfo = [[CTDeviceInfo alloc] initWithConfig:config andCleverTapID:nil];
    [deviceInfo setNetworkInfoUpdatesEnabled:YES];
    [self waitForRadioReads];
    [deviceInfo setValue:@"stale" forKey:@"currentRadio"];
    XCTAssertEqualObjects([deviceInfo radio], @"stale");

    [[NSNotificationCenter defaultCenter] postNotificationName:CTServiceRadioAccessTechnologyDidChangeNotification object:nil];
    [self waitForRadioReads];
    XCTAssertNotEqualObjects([deviceInfo radio], @"stale");
}

- (void)test_radio_ignoresRadioChanges_untilRadioUpdatesAreEnabled{
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount" accountToken:@"testToken"];
    CTDeviceInfo *deviceInfo = [[CTDeviceInfo alloc] initWithConfig:config andCleverTapID:nil];
    [deviceInfo setValue:@"stale" forKey:@"currentRadio"];

    [[NSNotificationCenter defaultCenter] postNotificationName:CTServiceRadioAccessTechnologyDidChangeNotification object:nil];
    [self waitForRadioReads];
    XCTAssertEqualObjects([deviceInfo radio], @"stale");
}

- (void)test_radio_ignoresRadioChanges_afterRadioUpdatesAreDisabled{
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount" accountToken:@"testToken"];
    CTDeviceInfo *deviceInfo = [[CTDeviceInfo alloc] initWithConfig:config andCleverTapID:nil];
    [deviceInfo setNetworkInfoUpdatesEnabled:YES];
    [self waitForRadioReads];
    [deviceInfo setNetworkInfoUpdatesEnabled:NO];
    [deviceInfo setValue:@"stale" forKey:@"currentRadio"];

    [[NSNotificationCenter defaultCenter] postNotificationName:CTServiceRadioAccessTechnologyDidChangeNotification object:nil];
    [self waitForRadioReads];
    XCTAssertEqualObjects([deviceInfo radio], @"stale");
}

- (void)test_setNetworkInfoUpdatesEnabled_readsRadioAgainWhenTurnedOn{
    __block NSString *systemRadio = @"LTE";
    id deviceInfo = OCMPartialMock([[CTDeviceInfo alloc] init]);
    [self addTeardownBlock:^{ [deviceInfo stopMocking]; }];
    OCMStub([deviceInfo getCurrentRadioAccessTechnology]).andDo(^(NSInvocation *invocation) {
        __unsafe_unretained NSString *radio = systemRadio;
        [invocation setReturnValue:&radio];
    });

    [deviceInfo setNetworkInfoUpdatesEnabled:YES];
    [self waitForRadioReads];
    XCTAssertEqualObjects([deviceInfo radio], @"LTE");

    // Changes while off are not heard, so only a new read on turning it back on can see NR.
    [deviceInfo setNetworkInfoUpdatesEnabled:NO];
    systemRadio = @"NR";
    [deviceInfo setNetworkInfoUpdatesEnabled:YES];
    [self waitForRadioReads];
    XCTAssertEqualObjects([deviceInfo radio], @"NR");
    [deviceInfo setNetworkInfoUpdatesEnabled:NO];
}

- (void)test_refreshPushStatus_keepsTheLastValueWhileTheReadIsPending{
    // The read never completes here, so the test sees the pending state. App Launched is built in
    // this window, and a nil would drop the field from it.
    id center = OCMPartialMock([UNUserNotificationCenter currentNotificationCenter]);
    [self addTeardownBlock:^{ [center stopMocking]; }];
    OCMStub([center getNotificationSettingsWithCompletionHandler:[OCMArg any]]);
    [_classObject setValue:@(UNAuthorizationStatusDenied) forKey:@"pushStatus"];

    [_classObject refreshPushStatus];

    XCTAssertEqualObjects([_classObject pushStatus], @(UNAuthorizationStatusDenied));
}

- (void)test_refreshPushStatus_matchesSystemStatus{
    XCTAssertNil([_classObject pushStatus]);

    XCTestExpectation *expectation = [self expectationWithDescription:@"System push status read."];
    __block UNAuthorizationStatus systemStatus;
    [[UNUserNotificationCenter currentNotificationCenter] getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
        systemStatus = settings.authorizationStatus;
        [expectation fulfill];
    }];
    [self waitForExpectationsWithTimeout:2.0 handler:nil];

    [_classObject refreshPushStatus];
    NSPredicate *cached = [NSPredicate predicateWithBlock:^BOOL(CTDeviceInfo *deviceInfo, NSDictionary *bindings) {
        return deviceInfo.pushStatus != nil;
    }];
    [self waitForExpectations:@[[self expectationForPredicate:cached evaluatedWithObject:_classObject handler:nil]] timeout:2.0];
    XCTAssertEqualObjects([_classObject pushStatus], @(systemStatus));
}

- (void)test_initWithConfig_startsFromTheLastKnownOnlineState{
    CTDeviceInfo *first = [[CTDeviceInfo alloc] init];
    reachabilityProbeDropsUpdates = YES;
    [self addTeardownBlock:^{
        reachabilityProbeDropsUpdates = NO;
        [first handleReachabilityUpdate:0];
    }];
    [first handleReachabilityUpdate:kSCNetworkReachabilityFlagsReachable];

    // Its own updates are dropped, so the state seen here can only be the one it started from.
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount" accountToken:@"testToken"];
    CTDeviceInfo *second = [[CTReachabilityProbeDeviceInfo alloc] initWithConfig:config andCleverTapID:nil];
    XCTAssertTrue([second isOnline]);
    XCTAssertTrue([second wifi]);
    XCTAssertTrue([second wifiKnown]);
}

- (void)test_initWithConfig_staysOfflineWhenItCanNotWatchReachability{
    CTDeviceInfo *first = [[CTDeviceInfo alloc] init];
    [self addTeardownBlock:^{ [first handleReachabilityUpdate:0]; }];
    [first handleReachabilityUpdate:kSCNetworkReachabilityFlagsReachable];

    // A proxy domain that is not ASCII gets no reachability object, so no update would ever correct a
    // state copied from another instance.
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testAccount"
                                                                            accountToken:@"testToken"
                                                                             proxyDomain:@"ex\u00e4mple.com"];
    CTDeviceInfo *second = [[CTDeviceInfo alloc] initWithConfig:config andCleverTapID:nil];
    XCTAssertFalse([second isOnline]);
    XCTAssertFalse([second wifi]);
    XCTAssertFalse([second wifiKnown]);
}

- (void)test_wifiKnown_isSetByTheFirstReachabilityUpdate{
    CTDeviceInfo *deviceInfo = [[CTDeviceInfo alloc] init];
    XCTAssertFalse([deviceInfo wifiKnown]);

    [deviceInfo handleReachabilityUpdate:0];
    XCTAssertTrue([deviceInfo wifiKnown]);
    XCTAssertFalse([deviceInfo wifi]);
}

- (void)test_setNetworkInfoUpdatesEnabled_twice_listensOnlyOnce{
    __block atomic_int updates = 0;
    id deviceInfo = OCMPartialMock([[CTDeviceInfo alloc] init]);
    [self addTeardownBlock:^{ [deviceInfo stopMocking]; }];
    OCMStub([deviceInfo updateRadio]).andDo(^(NSInvocation *invocation) { atomic_fetch_add(&updates, 1); });

    [deviceInfo setNetworkInfoUpdatesEnabled:YES];
    [deviceInfo setNetworkInfoUpdatesEnabled:YES];
    [[NSNotificationCenter defaultCenter] postNotificationName:CTServiceRadioAccessTechnologyDidChangeNotification object:nil];
    [self waitForRadioReads];

    // One first read and one for the change, however many times it is turned on.
    XCTAssertEqual(atomic_load(&updates), 2);
    [deviceInfo setNetworkInfoUpdatesEnabled:NO];
}

- (void)test_radio_doesNotReadOnTheCallingThread{
    id deviceInfo = OCMPartialMock([[CTDeviceInfo alloc] init]);
    [self addTeardownBlock:^{ [deviceInfo stopMocking]; }];
    OCMReject([deviceInfo getCurrentRadioAccessTechnology]);

    XCTAssertNil([deviceInfo radio]);
    OCMVerifyAll(deviceInfo);
}

- (void)test_setNetworkInfoUpdatesEnabled_readsRadioOffTheMainThread{
    XCTestExpectation *read = [self expectationWithDescription:@"First radio read."];
    __block BOOL readOnMain = YES;
    id deviceInfo = OCMPartialMock([[CTDeviceInfo alloc] init]);
    [self addTeardownBlock:^{ [deviceInfo setNetworkInfoUpdatesEnabled:NO]; [deviceInfo stopMocking]; }];
    OCMStub([deviceInfo getCurrentRadioAccessTechnology]).andDo(^(NSInvocation *invocation) {
        readOnMain = [NSThread isMainThread];
        __unsafe_unretained NSString *value = @"LTE";
        [invocation setReturnValue:&value];
        [read fulfill];
    });

    [deviceInfo setNetworkInfoUpdatesEnabled:YES];
    [self waitForExpectations:@[read] timeout:5.0];

    XCTAssertFalse(readOnMain);
    [self waitForRadioReads];
    XCTAssertEqualObjects([deviceInfo radio], @"LTE");
}

#pragma mark - Network cost monitor

- (NSInteger)networkCostMonitorUsers {
    return [[[CTNetworkCostMonitor shared] valueForKey:@"userCount"] integerValue];
}

- (void)test_setNetworkInfoUpdatesEnabled_holdsTheNetworkCostMonitorOncePerInstance{
    NSInteger before = [self networkCostMonitorUsers];
    CTDeviceInfo *deviceInfo = [[CTDeviceInfo alloc] init];

    [deviceInfo setNetworkInfoUpdatesEnabled:YES];
    [deviceInfo setNetworkInfoUpdatesEnabled:YES];
    XCTAssertEqual([self networkCostMonitorUsers], before + 1);
    XCTAssertTrue([[[CTNetworkCostMonitor shared] valueForKey:@"isRunning"] boolValue]);

    [deviceInfo setNetworkInfoUpdatesEnabled:NO];
    [deviceInfo setNetworkInfoUpdatesEnabled:NO];
    XCTAssertEqual([self networkCostMonitorUsers], before);
}

- (void)test_dealloc_givesBackTheNetworkCostMonitor{
    NSInteger before = [self networkCostMonitorUsers];
    @autoreleasepool {
        CTDeviceInfo *deviceInfo = [[CTDeviceInfo alloc] init];
        [deviceInfo setNetworkInfoUpdatesEnabled:YES];
        XCTAssertEqual([self networkCostMonitorUsers], before + 1);
        [self waitForRadioReads];
    }
    XCTAssertEqual([self networkCostMonitorUsers], before);
}

- (void)test_networkCostMonitor_stopsWithItsLastUser{
    CTNetworkCostMonitor *monitor = [CTNetworkCostMonitor shared];
    NSInteger before = [self networkCostMonitorUsers];
    // Only meaningful when nothing else in the test process is holding it.
    XCTSkipIf(before != 0, @"Another instance in this test run has network info reporting on.");

    [monitor start];
    [monitor start];
    [monitor stop];
    XCTAssertTrue([[monitor valueForKey:@"isRunning"] boolValue]);

    [monitor stop];
    XCTAssertFalse([[monitor valueForKey:@"isRunning"] boolValue]);
    XCTAssertNil(monitor.metered);
    XCTAssertNil(monitor.lowData);

    // One stop too many does nothing.
    [monitor stop];
    XCTAssertEqual([self networkCostMonitorUsers], 0);
}

@end
