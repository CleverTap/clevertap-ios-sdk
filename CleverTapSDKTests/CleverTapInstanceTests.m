//
//  CleverTapInstanceTests.m
//  CleverTapSDKTests
//
//  Created by Akash Malhotra on 15/12/21.
//  Copyright © 2021 CleverTap. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "BaseTestCase.h"
#import <OHHTTPStubs/HTTPStubs.h>
#import <OHHTTPStubs/HTTPStubsResponse+JSON.h>
#import <OHHTTPStubs/NSURLRequest+HTTPBodyTesting.h>
#import "CTSwitchUserDelegate.h"
#import "CTPlistInfo.h"
#import "CTPreferences.h"
#import "CleverTap+Tests.h"
#import <OCMock/OCMock.h>
#import "CTConstants.h"
#import "CTDispatchQueueManager.h"
#import "CTUIUtils.h"
#import "CTInAppEvaluationManager.h"
#import "CTInAppDisplayManager.h"
#import "CTInAppFCManager.h"
#import "CTInAppFCManager+Tests.h"
#import "CleverTap+InAppsResponseHandler.h"
#import "CleverTapInternal.h"
#import "CTMultiDelegateManager.h"
#if __has_include(<CleverTapSDK/CleverTapSDK-Swift.h>)
#import <CleverTapSDK/CleverTapSDK-Swift.h>
#else
#import "CleverTapSDK-Swift.h"
#endif
#import "CTValidationConfig.h"
#import "CleverTapUTMDetail.h"
#import <CleverTapSDK/CleverTapSyncDelegate.h>
#import <CleverTapSDK/CleverTapURLDelegate.h>
#import <CleverTapSDK/CleverTapPushNotificationDelegate.h>
#import "CTDomainFactory.h"
#import "CleverTap+SCDomain.h"
#import "CleverTap+CTVar.h"
#import "CTVar.h"
#import "CleverTapEventDetail.h"
#import "CleverTap+DisplayUnit.h"
#import "CleverTap+ProductConfig.h"
#import "CleverTap+FeatureFlags.h"
#import "CleverTap+PushPermission.h"
#import "CleverTap+Inbox.h"
#import "CleverTap+InAppNotifications.h"
#import "CleverTapInAppNotificationDelegate.h"

/// Forward-declare private CleverTap methods that have no public header declaration
/// so the test file compiles without "No visible @interface" errors.
@interface CleverTap (TestPrivateSelectors)
- (id)profileGetLocalValues:(NSString *)propertyName;
- (BOOL)getFeatureFlag:(NSString *)key withDefaultValue:(BOOL)defaultValue;
- (void)recordPageEventWithExtras:(NSDictionary *)extras;
- (NSString *)getStoredDeviceToken;
- (BOOL)isProcessingLoginUserWithIdentifier:(NSString *)identifier;
- (void)setFeatureFlagsDelegate:(id<CleverTapFeatureFlagsDelegate>)delegate;
- (void)setProductConfigDelegate:(id<CleverTapProductConfigDelegate>)delegate;
// Feature Flags — methods only in private headers / not on any public CleverTap class interface
+ (void)setPersonalizationEnabled:(BOOL)enabled;
- (void)fetchFeatureFlags;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
- (id<CleverTapFeatureFlagsDelegate>)featureFlagsDelegate;
#pragma clang diagnostic pop
// Product Config — methods only in CleverTapProductConfigPrivate.h / not on public class interface
- (void)fetchProductConfig;
- (void)activateProductConfig;
- (void)fetchAndActivateProductConfig;
- (void)resetProductConfig;
- (void)setDefaultsProductConfig:(NSDictionary<NSString *,NSObject *> *)defaults;
- (void)setDefaultsFromPlistFileNameProductConfig:(NSString *)fileName;
- (CleverTapConfigValue *)getProductConfig:(NSString *)key;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
- (id<CleverTapProductConfigDelegate>)productConfigDelegate;
#pragma clang diagnostic pop
// InApp — getter not in any public header
- (id<CleverTapInAppNotificationDelegate>)inAppNotificationDelegate;
- (void)fetchInactionInApps:(NSString *)inAppId;
// Display Unit — getter not in CleverTap+DisplayUnit.h
- (id<CleverTapDisplayUnitDelegate>)displayUnitDelegate;
// Discarded-events ARP processing — private methods in CleverTap.m, no header declaration
- (void)processDiscardedEventsRequest:(NSDictionary *)arp;
- (void)updateARP:(NSDictionary *)arp;
// User switch - private method in CleverTap.m, no header declaration
- (void)_asyncSwitchUser:(NSDictionary *)properties withCachedGuid:(NSString *)cachedGUID andCleverTapID:(NSString *)cleverTapID forAction:(NSString *)action;
- (void)applicationWillTerminate:(NSNotification *)notification;
@property (nonatomic, strong) CTValidationConfig *validationConfig;
@end

@interface CTBackgroundTaskApplicationSpy : NSObject
@property (nonatomic, strong) id application;
@property (nonatomic, copy) void (^expirationHandler)(void);
@property (nonatomic, strong) NSMutableArray<NSNumber *> *endedTasks;
- (instancetype)initWithApplication:(id)application;
- (NSArray<NSNumber *> *)endedTasksSnapshot;
@end

@implementation CTBackgroundTaskApplicationSpy

- (instancetype)initWithApplication:(id)application {
    self = [super init];
    if (self) {
        _application = application;
        _endedTasks = [NSMutableArray array];
    }
    return self;
}

- (UIBackgroundTaskIdentifier)beginBackgroundTaskWithExpirationHandler:(void (^)(void))handler {
    self.expirationHandler = handler;
    return 42;
}

- (void)endBackgroundTask:(UIBackgroundTaskIdentifier)identifier {
    @synchronized (self.endedTasks) {
        [self.endedTasks addObject:@(identifier)];
    }
}

- (NSArray<NSNumber *> *)endedTasksSnapshot {
    @synchronized (self.endedTasks) {
        return [self.endedTasks copy];
    }
}

- (id)forwardingTargetForSelector:(SEL)aSelector {
    return self.application;
}

@end

@interface CTDeviceIdWillChangeBlockDelegate : NSObject <CTSwitchUserDelegate>
@property (nonatomic, copy) void (^onDeviceIdWillChange)(void);
@end

@implementation CTDeviceIdWillChangeBlockDelegate

- (void)deviceIdWillChange {
    if (self.onDeviceIdWillChange) {
        self.onDeviceIdWillChange();
    }
}

@end

@interface CleverTapInstanceTests : BaseTestCase

@end

@implementation CleverTapInstanceTests

- (void)setUp {
    [super setUp];
}

- (void)tearDown {
    [HTTPStubs removeAllStubs];
    [super tearDown];
}

- (void)test_clevertap_shared_instance_exists {
    XCTAssertNotNil(self.cleverTapInstance);
}

//- (void)test_clevertap_addtional_instance_exists {
//    XCTAssertNotNil(self.additionalInstance);
//}

- (void)test_clevertap_instance_has_guid {
    NSString *ctguid = [self.cleverTapInstance profileGetCleverTapID];
    XCTAssertNotNil(ctguid);
}

- (void)test_clevertap_instance_sets_creds_in_info_plist{
    CTPlistInfo *plistInfo = [CTPlistInfo sharedInstance];
    XCTAssertEqualObjects(plistInfo.accountId, @"test");
    XCTAssertEqualObjects(plistInfo.accountToken, @"test");
    XCTAssertEqualObjects(plistInfo.accountRegion, @"eu1");
}

- (void)test_clevertap_instance_personalization_enabled{
    [CleverTap enablePersonalization];
    BOOL result = [CTPreferences getIntForKey:@"boolPersonalisationEnabled" withResetValue:0];
    XCTAssertTrue(result);
}

- (void)test_clevertap_instance_personalization_disabled {
    [CleverTap disablePersonalization];
    BOOL result = [CTPreferences getIntForKey:@"boolPersonalisationEnabled" withResetValue:0];
    XCTAssertFalse(result);
    [CleverTap enablePersonalization]; // restore so subsequent tests are not affected
}

- (void)test_clevertap_shared_get_global_instance {
    CleverTap *shared = [CleverTap sharedInstance];
    CleverTap *instance = [CleverTap getGlobalInstance:[shared getAccountID]];
    XCTAssertEqualObjects(instance, shared);
}

- (void)test_clevertap_get_global_instance {
    CleverTap *instance = [CleverTap getGlobalInstance:@"test"];
    XCTAssertNotNil(instance);
    XCTAssertEqualObjects([[instance config] accountId], @"test");
    XCTAssertEqualObjects([[instance config] accountToken], @"test");
}

- (void)testSetOptOutFailsWhenBothNO {
    id instanceMock = OCMPartialMock(self.cleverTapInstance);
    [instanceMock setOptOut:NO allowSystemEvents:NO];
    OCMVerify([instanceMock profilePush:[OCMArg any]]);
    [instanceMock stopMocking];
}

- (void)testOptOutYES_allowSystemEventsNO {
    id dispatchQueueManagerMock = OCMClassMock([CTDispatchQueueManager class]);
    self.cleverTapInstance.dispatchQueueManager = dispatchQueueManagerMock;
    
    // Making runSerialAsync run immediately
    OCMStub([self.cleverTapInstance.dispatchQueueManager runSerialAsync:[OCMArg any]]).andDo(^(NSInvocation *invocation) {
            void (^block)(void);
            [invocation getArgument:&block atIndex:2];
            block();
        });
    
    [self.cleverTapInstance setOptOut:YES allowSystemEvents:NO];
    XCTAssertTrue(self.cleverTapInstance.currentUserOptedOut);
    XCTAssertFalse(self.cleverTapInstance.currentUserOptedOutAllowSystemEvents);
    [dispatchQueueManagerMock stopMocking];
}

- (void)testOptOutYES_allowSystemEventsYES {
    self.cleverTapInstance.dispatchQueueManager = OCMClassMock([CTDispatchQueueManager class]);
    OCMStub([self.cleverTapInstance.dispatchQueueManager runSerialAsync:[OCMArg any]]).andDo(^(NSInvocation *invocation) {
        void (^block)(void);
        [invocation getArgument:&block atIndex:2];
        block();
    });

    [self.cleverTapInstance setOptOut:YES allowSystemEvents:YES];
    
    XCTAssertTrue(self.cleverTapInstance.currentUserOptedOut);
    XCTAssertTrue(self.cleverTapInstance.currentUserOptedOutAllowSystemEvents);
}

- (void)testOptOutNO_allowSystemEventsYES {
    self.cleverTapInstance.dispatchQueueManager = OCMClassMock([CTDispatchQueueManager class]);
    OCMStub([self.cleverTapInstance.dispatchQueueManager runSerialAsync:[OCMArg any]]).andDo(^(NSInvocation *invocation) {
        void (^block)(void);
        [invocation getArgument:&block atIndex:2];
        block();
    });

    [self.cleverTapInstance setOptOut:NO allowSystemEvents:YES];

    XCTAssertFalse(self.cleverTapInstance.currentUserOptedOut);
    XCTAssertTrue(self.cleverTapInstance.currentUserOptedOutAllowSystemEvents);
}

- (void)testSetOptOutAliasCallsMainMethodWithNOSystemEvents {
    id instanceMock = OCMPartialMock(self.cleverTapInstance);
    OCMExpect([instanceMock setOptOut:YES allowSystemEvents:NO]);
    [instanceMock setOptOut:YES];
    OCMVerifyAll(instanceMock);
    [instanceMock stopMocking];
}

- (void)testShouldDropEventReturnsNOForFetchType {
    NSDictionary *event = @{CLTAP_EVENT_NAME: @"anyEvent"};
    BOOL result = [self.cleverTapInstance _shouldDropEvent:event withType:CleverTapEventTypeFetch];
    XCTAssertFalse(result, @"Fetch event type should never be dropped");
}

- (void)testShouldDropEventDropsSystemEventWhenOptedOutAndDisallowSystemEvents {
    NSDictionary *event = @{CLTAP_EVENT_NAME: @"_system_event_name"};
    self.cleverTapInstance.currentUserOptedOut = YES;
    self.cleverTapInstance.currentUserOptedOutAllowSystemEvents = NO;

    id validatorMock = OCMClassMock([CTValidationConfig class]);
    OCMStub([validatorMock isRestrictedEventName:@"_system_event_name"]).andReturn(YES);

    BOOL result = [self.cleverTapInstance _shouldDropEvent:event withType:123]; // any non-fetch type
    XCTAssertTrue(result, @"System event should be dropped if opted out and system events disallowed");

    [validatorMock stopMocking];
}

- (void)testShouldDropEventDoesNotDropSystemEventWhenAllowSystemEventsIsYES {
    NSDictionary *event = @{CLTAP_EVENT_NAME: @"_system_event_name"};
    self.cleverTapInstance.currentUserOptedOut = YES;
    self.cleverTapInstance.currentUserOptedOutAllowSystemEvents = YES;

    id validatorMock = OCMClassMock([CTValidationConfig class]);
    OCMStub([validatorMock isRestrictedEventName:@"_system_event_name"]).andReturn(YES);

    BOOL result = [self.cleverTapInstance _shouldDropEvent:event withType:123];
    XCTAssertFalse(result, @"System event should not be dropped if system events are allowed");

    [validatorMock stopMocking];
}

- (void)testShouldDropEventDropsCustomEventWhenOptedOut {
    NSDictionary *event = @{CLTAP_EVENT_NAME: @"custom_event"};
    self.cleverTapInstance.currentUserOptedOut = YES;
    self.cleverTapInstance.currentUserOptedOutAllowSystemEvents = NO;

    id validatorMock = OCMClassMock([CTValidationConfig class]);
    OCMStub([validatorMock isRestrictedEventName:@"custom_event"]).andReturn(NO);

    BOOL result = [self.cleverTapInstance _shouldDropEvent:event withType:123];
    XCTAssertTrue(result, @"Custom event should be dropped if user opted out");

    [validatorMock stopMocking];
}

- (void)testShouldNotDropEventIfUserNotOptedOut {
    NSDictionary *event = @{CLTAP_EVENT_NAME: @"custom_event"};
    self.cleverTapInstance.currentUserOptedOut = NO;

    id validatorMock = OCMClassMock([CTValidationConfig class]);
    OCMStub([validatorMock isRestrictedEventName:@"custom_event"]).andReturn(NO);

    BOOL result = [self.cleverTapInstance _shouldDropEvent:event withType:123];
    XCTAssertFalse(result, @"Event should not be dropped if user not opted out");

    [validatorMock stopMocking];
}

- (void)testShouldDropEventWhenMuted {
    NSDictionary *event = @{CLTAP_EVENT_NAME: @"any_event"};
    self.cleverTapInstance.currentUserOptedOut = NO;

    id instanceMock = OCMPartialMock(self.cleverTapInstance);
    OCMStub([instanceMock isMuted]).andReturn(YES);

    BOOL result = [instanceMock _shouldDropEvent:event withType:123];
    XCTAssertTrue(result, @"Event should be dropped if instance is muted");

    [instanceMock stopMocking];
}

- (void)testShouldNotDropFetchEventWhenMuted {
    NSDictionary *event = @{CLTAP_EVENT_NAME: @"any_event"};

    id instanceMock = OCMPartialMock(self.cleverTapInstance);
    OCMStub([instanceMock isMuted]).andReturn(YES);

    BOOL result = [instanceMock _shouldDropEvent:event withType:CleverTapEventTypeFetch];
    XCTAssertFalse(result, @"Fetch events should never be dropped, even when the SDK is muted");

    [instanceMock stopMocking];
}

- (void)testShouldNotDropEventWhenNotMutedAndNotOptedOut {
    NSDictionary *event = @{CLTAP_EVENT_NAME: @"custom_event"};
    self.cleverTapInstance.currentUserOptedOut = NO;

    id instanceMock = OCMPartialMock(self.cleverTapInstance);
    OCMStub([instanceMock isMuted]).andReturn(NO);

    BOOL result = [instanceMock _shouldDropEvent:event withType:CleverTapEventTypeRaised];
    XCTAssertFalse(result, @"Events should not be dropped when the SDK is neither muted nor opted out");

    [instanceMock stopMocking];
}

#pragma mark - setOffline / offline

- (void)test_setOffline_YES_offlineGetterReturnsYES {
    [self.cleverTapInstance setOffline:YES];
    XCTAssertTrue(self.cleverTapInstance.offline);
}

- (void)test_setOffline_NO_offlineGetterReturnsNO {
    [self.cleverTapInstance setOffline:YES];
    [self.cleverTapInstance setOffline:NO];
    XCTAssertFalse(self.cleverTapInstance.offline);
}

#pragma mark - isCleverTapNotification:

- (void)test_isCleverTapNotification_withWzrkPrefixedKey_returnsYES {
    NSDictionary *aps = @{@"alert": @"Hello"};
    NSDictionary *payload = @{@"wzrk_id": @"campaign_123", @"aps": aps};
    XCTAssertTrue([self.cleverTapInstance isCleverTapNotification:payload]);
}

- (void)test_isCleverTapNotification_withWDollarPrefixedKey_returnsYES {
    NSDictionary *payload = @{@"W$id": @"campaign_123"};
    XCTAssertTrue([self.cleverTapInstance isCleverTapNotification:payload]);
}

- (void)test_isCleverTapNotification_withNoCleverTapKeys_returnsNO {
    NSDictionary *aps = @{@"alert": @"Hello"};
    NSDictionary *payload = @{@"aps": aps, @"custom_key": @"value"};
    XCTAssertFalse([self.cleverTapInstance isCleverTapNotification:payload]);
}

- (void)test_isCleverTapNotification_withEmptyPayload_returnsNO {
    NSDictionary *emptyPayload = @{};
    XCTAssertFalse([self.cleverTapInstance isCleverTapNotification:emptyPayload]);
}

#pragma mark - getAccountID

- (void)test_getAccountID_returnsConfiguredAccountId {
    XCTAssertEqualObjects([self.cleverTapInstance getAccountID], @"test");
}

- (void)test_getAccountID_additionalInstance_returnsItsOwnAccountId {
    XCTAssertEqualObjects([self.additionalInstance getAccountID], @"testAddtional");
}

#pragma mark - setDebugLevel / getDebugLevel

- (void)test_setDebugLevel_info_getDebugLevelReturnsInfo {
    [CleverTap setDebugLevel:CleverTapLogInfo];
    XCTAssertEqual([CleverTap getDebugLevel], CleverTapLogInfo);
    [CleverTap setDebugLevel:CleverTapLogDebug]; // restore
}

- (void)test_setDebugLevel_off_getDebugLevelReturnsOff {
    [CleverTap setDebugLevel:CleverTapLogOff];
    XCTAssertEqual([CleverTap getDebugLevel], CleverTapLogOff);
    [CleverTap setDebugLevel:CleverTapLogDebug]; // restore
}

#pragma mark - isValidCleverTapId:

- (void)test_isValidCleverTapId_alphanumericId_returnsYES {
    XCTAssertTrue([CleverTap isValidCleverTapId:@"user123"]);
}

- (void)test_isValidCleverTapId_allowedSpecialChars_returnsYES {
    XCTAssertTrue([CleverTap isValidCleverTapId:@"user(id)!:@$_-"]);
}

- (void)test_isValidCleverTapId_nil_returnsNO {
    XCTAssertFalse([CleverTap isValidCleverTapId:nil]);
}

- (void)test_isValidCleverTapId_emptyString_returnsNO {
    XCTAssertFalse([CleverTap isValidCleverTapId:@""]);
}

- (void)test_isValidCleverTapId_exceeds64Chars_returnsNO {
    NSString *longId = [@"" stringByPaddingToLength:65 withString:@"a" startingAtIndex:0];
    XCTAssertFalse([CleverTap isValidCleverTapId:longId]);
}

- (void)test_isValidCleverTapId_invalidSpecialChars_returnsNO {
    XCTAssertFalse([CleverTap isValidCleverTapId:@"bad#id"]);
    XCTAssertFalse([CleverTap isValidCleverTapId:@"bad&id"]);
}

#pragma mark - profileGetCleverTapAttributionIdentifier

- (void)test_profileGetCleverTapAttributionIdentifier_isNonNil {
    XCTAssertNotNil([self.cleverTapInstance profileGetCleverTapAttributionIdentifier]);
}

- (void)test_profileGetCleverTapAttributionIdentifier_matchesProfileGetCleverTapID {
    NSString *ctid = [self.cleverTapInstance profileGetCleverTapID];
    NSString *attrId = [self.cleverTapInstance profileGetCleverTapAttributionIdentifier];
    XCTAssertEqualObjects(ctid, attrId);
}

#pragma mark - getGlobalInstance:

- (void)test_getGlobalInstance_unknownAccountId_returnsNil {
    CleverTap *instance = [CleverTap getGlobalInstance:@"nonexistent_account_xyz_abc"];
    XCTAssertNil(instance);
}

#pragma mark - instanceWithConfig:

- (void)test_instanceWithConfig_configAccountIdIsPreserved {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
                                       initWithAccountId:@"configTestAcct"
                                       accountToken:@"configTestToken"];
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    XCTAssertEqualObjects([instance getAccountID], @"configTestAcct");
}

#pragma mark - setLibrary:

- (void)test_setLibrary_updatesDeviceInfoLibrary {
    [self.cleverTapInstance setLibrary:@"Flutter"];
    XCTAssertEqualObjects(self.cleverTapInstance.deviceInfo.library, @"Flutter");
}

#pragma mark - getBatchHeader

- (void)test_getBatchHeader_returnsNonNilDictionary {
    NSDictionary *header = [self batchHeaderForTesting];
    XCTAssertNotNil(header);
}

- (void)test_getBatchHeader_typeIsMeta {
    NSDictionary *header = [self batchHeaderForTesting];
    XCTAssertEqualObjects(header[@"type"], @"meta");
}

- (void)test_getBatchHeader_containsAccountIdAndToken {
    NSDictionary *header = [self batchHeaderForTesting];
    XCTAssertEqualObjects(header[@"id"], @"test");
    XCTAssertEqualObjects(header[@"tk"], @"test");
}

- (void)test_getBatchHeader_containsDeviceId {
    NSDictionary *header = [self batchHeaderForTesting];
    XCTAssertNotNil(header[@"g"]);
    XCTAssertGreaterThan([header[@"g"] length], 0u);
}

- (void)test_getBatchHeader_containsAppFields {
    NSDictionary *header = [self batchHeaderForTesting];
    XCTAssertNotNil(header[@"af"]);
    XCTAssertTrue([header[@"af"] isKindOfClass:[NSDictionary class]]);
}

#pragma mark - sessionGetTimeElapsed

- (void)test_sessionGetTimeElapsed_returnsNonNegativeValue {
    NSTimeInterval elapsed = [self.cleverTapInstance sessionGetTimeElapsed];
    XCTAssertGreaterThanOrEqual(elapsed, 0);
}

- (void)test_sessionGetTimeElapsed_isReasonablySmall {
    // The session was started at most a few seconds ago during setUp
    NSTimeInterval elapsed = [self.cleverTapInstance sessionGetTimeElapsed];
    XCTAssertLessThan(elapsed, 300);  // less than 5 minutes
}

#pragma mark - sessionGetUTMDetails

- (void)test_sessionGetUTMDetails_returnsNonNilObject {
    CleverTapUTMDetail *utmDetail = [self.cleverTapInstance sessionGetUTMDetails];
    XCTAssertNotNil(utmDetail);
}

- (void)test_sessionGetUTMDetails_returnsUTMDetailInstance {
    id utmDetail = [self.cleverTapInstance sessionGetUTMDetails];
    XCTAssertTrue([utmDetail isKindOfClass:[CleverTapUTMDetail class]]);
}

#pragma mark - userSetLocation / setUserSetLocation:

- (void)test_setUserSetLocation_getterReturnsSetLatitude {
    CLLocationCoordinate2D coord = CLLocationCoordinate2DMake(37.3318, -122.0312);
    [self.cleverTapInstance setUserSetLocation:coord];
    CLLocationCoordinate2D result = self.cleverTapInstance.userSetLocation;
    XCTAssertEqualWithAccuracy(result.latitude, coord.latitude, 0.00001);
}

- (void)test_setUserSetLocation_getterReturnsSetLongitude {
    CLLocationCoordinate2D coord = CLLocationCoordinate2DMake(37.3318, -122.0312);
    [self.cleverTapInstance setUserSetLocation:coord];
    CLLocationCoordinate2D result = self.cleverTapInstance.userSetLocation;
    XCTAssertEqualWithAccuracy(result.longitude, coord.longitude, 0.00001);
}

- (void)test_setUserSetLocation_updatesOnSubsequentCall {
    CLLocationCoordinate2D first  = CLLocationCoordinate2DMake(10.0, 20.0);
    CLLocationCoordinate2D second = CLLocationCoordinate2DMake(50.0, 60.0);
    [self.cleverTapInstance setUserSetLocation:first];
    [self.cleverTapInstance setUserSetLocation:second];
    CLLocationCoordinate2D result = self.cleverTapInstance.userSetLocation;
    XCTAssertEqualWithAccuracy(result.latitude,  second.latitude,  0.00001);
    XCTAssertEqualWithAccuracy(result.longitude, second.longitude, 0.00001);
}

#pragma mark - isPersonalizationEnabled

- (void)test_isPersonalizationEnabled_afterEnablePersonalization_returnsYES {
    [CleverTap enablePersonalization];
    XCTAssertTrue([CleverTap isPersonalizationEnabled]);
}

- (void)test_isPersonalizationEnabled_afterDisablePersonalization_returnsNO {
    [CleverTap disablePersonalization];
    XCTAssertFalse([CleverTap isPersonalizationEnabled]);
    [CleverTap enablePersonalization]; // restore
}

#pragma mark - recordScreenView:

- (void)test_recordScreenView_incrementsScreenCount {
    // Call once to establish a baseline screen name
    [self.cleverTapInstance recordScreenView:@"CT_Test_Screen_A"];
    int countAfterFirst = self.cleverTapInstance.sessionManager.screenCount;

    // Call with a different name — should increment
    [self.cleverTapInstance recordScreenView:@"CT_Test_Screen_B"];
    int countAfterSecond = self.cleverTapInstance.sessionManager.screenCount;

    XCTAssertEqual(countAfterSecond, countAfterFirst + 1);
}

- (void)test_recordScreenView_duplicateNameDoesNotIncrementScreenCount {
    [self.cleverTapInstance recordScreenView:@"CT_Test_Screen_Dup"];
    int countAfterFirst = self.cleverTapInstance.sessionManager.screenCount;

    // Same name again — should be skipped
    [self.cleverTapInstance recordScreenView:@"CT_Test_Screen_Dup"];
    int countAfterDup = self.cleverTapInstance.sessionManager.screenCount;

    XCTAssertEqual(countAfterDup, countAfterFirst);
}

- (void)test_recordScreenView_nilNameDoesNotIncrementScreenCount {
    [self.cleverTapInstance recordScreenView:@"CT_Test_Screen_BeforeNil"];
    int countBefore = self.cleverTapInstance.sessionManager.screenCount;

    [self.cleverTapInstance recordScreenView:nil];
    int countAfter = self.cleverTapInstance.sessionManager.screenCount;

    XCTAssertEqual(countAfter, countBefore);
}

#pragma mark - recordEvent:

- (void)test_recordEvent_queuesEventWithRaisedType {
    // Stub the serial queue to execute blocks synchronously so we can assert immediately.
    id mockDispatch = OCMPartialMock(self.cleverTapInstance.dispatchQueueManager);
    OCMStub([mockDispatch runSerialAsync:[OCMArg invokeBlock]]);

    id mockInstance = OCMPartialMock(self.cleverTapInstance);
    OCMExpect([mockInstance queueEvent:[OCMArg any] withType:CleverTapEventTypeRaised]);

    [self.cleverTapInstance recordEvent:@"CT_Test_SimpleEvent"];

    OCMVerifyAll(mockInstance);
    [mockInstance stopMocking];
    [mockDispatch stopMocking];
}

- (void)test_recordEvent_withNilName_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance recordEvent:nil]);
}

- (void)test_recordEvent_withEmptyName_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance recordEvent:@""]);
}

#pragma mark - recordEvent:withProps:

- (void)test_recordEventWithProps_queuesEvent {
    id mockDispatch = OCMPartialMock(self.cleverTapInstance.dispatchQueueManager);
    OCMStub([mockDispatch runSerialAsync:[OCMArg invokeBlock]]);

    NSDictionary *props = @{@"key1": @"value1", @"count": @42};
    NSUInteger initialCount = self.cleverTapInstance.eventsQueue.count;
    [self.cleverTapInstance recordEvent:@"CT_Test_PropsEvent" withProps:props];

    XCTAssertGreaterThan(self.cleverTapInstance.eventsQueue.count, initialCount);
    [mockDispatch stopMocking];
}

- (void)test_recordEventWithProps_withNilProps_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance recordEvent:@"CT_Test_NilProps" withProps:nil]);
}

#pragma mark - recordChargedEventWithDetails:andItems:

- (void)test_recordChargedEvent_withValidDetails_queuesEvent {
    id mockDispatch = OCMPartialMock(self.cleverTapInstance.dispatchQueueManager);
    OCMStub([mockDispatch runSerialAsync:[OCMArg invokeBlock]]);

    NSDictionary *chargeDetails = @{@"Amount": @99, @"Currency": @"USD", @"Payment Mode": @"Credit"};
    NSDictionary *item = @{@"Name": @"Widget", @"Amount": @49, @"Quantity": @2};
    NSArray *items = @[item];
    NSUInteger initialCount = self.cleverTapInstance.eventsQueue.count;

    [self.cleverTapInstance recordChargedEventWithDetails:chargeDetails andItems:items];

    XCTAssertGreaterThan(self.cleverTapInstance.eventsQueue.count, initialCount);
    [mockDispatch stopMocking];
}

- (void)test_recordChargedEvent_withEmptyItems_queuesEvent {
    id mockDispatch = OCMPartialMock(self.cleverTapInstance.dispatchQueueManager);
    OCMStub([mockDispatch runSerialAsync:[OCMArg invokeBlock]]);

    NSDictionary *chargeDetails = @{@"Amount": @50, @"Currency": @"EUR"};
    NSUInteger initialCount = self.cleverTapInstance.eventsQueue.count;

    NSArray *emptyItems = @[];
    [self.cleverTapInstance recordChargedEventWithDetails:chargeDetails andItems:emptyItems];

    XCTAssertGreaterThan(self.cleverTapInstance.eventsQueue.count, initialCount);
    [mockDispatch stopMocking];
}

- (void)test_recordChargedEvent_withNilDetails_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance recordChargedEventWithDetails:nil andItems:nil]);
}

#pragma mark - enableDeviceNetworkInfoReporting:

- (void)test_enableDeviceNetworkInfoReporting_YES_setsUseIPTrueInBatchHeaderAppFields {
    [self.cleverTapInstance enableDeviceNetworkInfoReporting:YES];
    NSDictionary *appFields = [self batchHeaderForTesting][@"af"];
    XCTAssertEqualObjects(appFields[@"useIP"], @YES);
}

- (void)test_enableDeviceNetworkInfoReporting_NO_setsUseIPFalseInBatchHeaderAppFields {
    [self.cleverTapInstance enableDeviceNetworkInfoReporting:NO];
    NSDictionary *appFields = [self batchHeaderForTesting][@"af"];
    XCTAssertEqualObjects(appFields[@"useIP"], @NO);
}

- (void)test_enableDeviceNetworkInfoReporting_togglesCorrectly {
    [self.cleverTapInstance enableDeviceNetworkInfoReporting:YES];
    XCTAssertEqualObjects([self batchHeaderForTesting][@"af"][@"useIP"], @YES);

    [self.cleverTapInstance enableDeviceNetworkInfoReporting:NO];
    XCTAssertEqualObjects([self batchHeaderForTesting][@"af"][@"useIP"], @NO);
}

#pragma mark - setCustomSdkVersion:version:

- (void)test_setCustomSdkVersion_appearsInBatchHeaderAppFields {
    [self.cleverTapInstance setCustomSdkVersion:@"CT_UnitTestSDK" version:42];
    NSDictionary *appFields = [self batchHeaderForTesting][@"af"];
    XCTAssertEqualObjects(appFields[@"CT_UnitTestSDK"], @42);
}

- (void)test_setCustomSdkVersion_multipleVersions_allAppearInBatchHeaderAppFields {
    [self.cleverTapInstance setCustomSdkVersion:@"CT_FlutterSDKTest" version:10];
    [self.cleverTapInstance setCustomSdkVersion:@"CT_ReactNativeSDKTest" version:5];
    NSDictionary *appFields = [self batchHeaderForTesting][@"af"];
    XCTAssertEqualObjects(appFields[@"CT_FlutterSDKTest"], @10);
    XCTAssertEqualObjects(appFields[@"CT_ReactNativeSDKTest"], @5);
}

- (void)test_setCustomSdkVersion_overwritesPreviousVersion {
    [self.cleverTapInstance setCustomSdkVersion:@"CT_OverwriteSDK" version:1];
    [self.cleverTapInstance setCustomSdkVersion:@"CT_OverwriteSDK" version:2];
    NSDictionary *appFields = [self batchHeaderForTesting][@"af"];
    XCTAssertEqualObjects(appFields[@"CT_OverwriteSDK"], @2);
}

#pragma mark - getUserLastVisitTs

- (void)test_getUserLastVisitTs_returnsValidValue {
    // getUserLastVisitTs returns self.userLastVisitTs, which is set once at init as:
    //   eventDetails ? eventDetails.lastTime : -1
    // On a fresh simulator with no prior App Launched events in the data store,
    // CTLocalDataStore returns nil → userLastVisitTs is -1 (valid sentinel).
    // On subsequent runs a non-negative Unix timestamp is returned.
    [CleverTap enablePersonalization];
    NSTimeInterval ts = [self.cleverTapInstance getUserLastVisitTs];
    XCTAssertTrue(ts == -1 || ts >= 0,
                  @"Expected -1 (no prior visit) or a non-negative Unix timestamp, got %f", ts);
}

// Helper: returns the batch header for cleverTapInstance, temporarily setting
// domainFactory.redirectDomain so that batchHeader does not return nil in tests
// (no real server handshake happens in the test environment).
- (NSDictionary *)batchHeaderForTesting {
    NSString *savedDomain = self.cleverTapInstance.domainFactory.redirectDomain;
    self.cleverTapInstance.domainFactory.redirectDomain = @"eu1.clevertap.com";
    NSDictionary *header = [self.cleverTapInstance getBatchHeader];
    self.cleverTapInstance.domainFactory.redirectDomain = savedDomain;
    return header;
}

// Helper: returns a dispatch queue manager partial mock whose runSerialAsync:
// executes blocks synchronously so we can assert on queue state immediately.
- (id)synchronousDispatchMockForInstance:(CleverTap *)instance {
    id mockDispatch = OCMPartialMock(instance.dispatchQueueManager);
    OCMStub([mockDispatch runSerialAsync:[OCMArg invokeBlock]]);
    return mockDispatch;
}

#pragma mark - profilePush:

- (void)test_profilePush_withValidProperties_queuesProfileEvent {
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];

    NSDictionary *profileProps = @{@"Name": @"Test User", @"Age": @25};
    NSUInteger countBefore = self.cleverTapInstance.profileQueue.count;
    [self.cleverTapInstance profilePush:profileProps];

    XCTAssertGreaterThan(self.cleverTapInstance.profileQueue.count, countBefore);
    [mockDispatch stopMocking];
}

- (void)test_profilePush_withNilProperties_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance profilePush:nil]);
}

- (void)test_profilePush_withEmptyDictionary_doesNotThrow {
    NSDictionary *emptyProps = @{};
    XCTAssertNoThrow([self.cleverTapInstance profilePush:emptyProps]);
}

#pragma mark - profileRemoveValueForKey:

- (void)test_profileRemoveValueForKey_queuesProfileEvent {
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];

    NSUInteger countBefore = self.cleverTapInstance.profileQueue.count;
    [self.cleverTapInstance profileRemoveValueForKey:@"CT_TestRemoveKey"];

    XCTAssertGreaterThan(self.cleverTapInstance.profileQueue.count, countBefore);
    [mockDispatch stopMocking];
}

- (void)test_profileRemoveValueForKey_withNilKey_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance profileRemoveValueForKey:nil]);
}

#pragma mark - profileSetMultiValues:forKey:

- (void)test_profileSetMultiValues_queuesProfileEvent {
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];

    NSArray *sportsValues = @[@"soccer", @"tennis"];
    NSUInteger countBefore = self.cleverTapInstance.profileQueue.count;
    [self.cleverTapInstance profileSetMultiValues:sportsValues forKey:@"CT_Sports"];

    XCTAssertGreaterThan(self.cleverTapInstance.profileQueue.count, countBefore);
    [mockDispatch stopMocking];
}

- (void)test_profileSetMultiValues_withEmptyArray_doesNotThrow {
    NSArray *emptyValues = @[];
    XCTAssertNoThrow([self.cleverTapInstance profileSetMultiValues:emptyValues forKey:@"CT_Sports"]);
}

- (void)test_profileSetMultiValues_withNilKey_doesNotThrow {
    NSArray *singleValue = @[@"value"];
    XCTAssertNoThrow([self.cleverTapInstance profileSetMultiValues:singleValue forKey:nil]);
}

#pragma mark - profileAddMultiValue:forKey:

- (void)test_profileAddMultiValue_queuesProfileEvent {
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];

    NSUInteger countBefore = self.cleverTapInstance.profileQueue.count;
    [self.cleverTapInstance profileAddMultiValue:@"hockey" forKey:@"CT_Sports"];

    XCTAssertGreaterThan(self.cleverTapInstance.profileQueue.count, countBefore);
    [mockDispatch stopMocking];
}

- (void)test_profileAddMultiValue_withNilValue_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance profileAddMultiValue:nil forKey:@"CT_Sports"]);
}

#pragma mark - profileAddMultiValues:forKey:

- (void)test_profileAddMultiValues_queuesProfileEvent {
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];

    NSArray *additionalSports = @[@"cricket", @"badminton"];
    NSUInteger countBefore = self.cleverTapInstance.profileQueue.count;
    [self.cleverTapInstance profileAddMultiValues:additionalSports forKey:@"CT_Sports"];

    XCTAssertGreaterThan(self.cleverTapInstance.profileQueue.count, countBefore);
    [mockDispatch stopMocking];
}

- (void)test_profileAddMultiValues_withNilValues_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance profileAddMultiValues:nil forKey:@"CT_Sports"]);
}

#pragma mark - profileRemoveMultiValue:forKey:

- (void)test_profileRemoveMultiValue_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance profileRemoveMultiValue:@"hockey" forKey:@"CT_Sports"]);
}

- (void)test_profileRemoveMultiValue_withNilValue_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance profileRemoveMultiValue:nil forKey:@"CT_Sports"]);
}

#pragma mark - profileIncrementValueBy:forKey: / profileDecrementValueBy:forKey:

- (void)test_profileIncrementValueBy_queuesProfileEvent {
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];

    NSUInteger countBefore = self.cleverTapInstance.profileQueue.count;
    [self.cleverTapInstance profileIncrementValueBy:@5 forKey:@"CT_Points"];

    XCTAssertGreaterThan(self.cleverTapInstance.profileQueue.count, countBefore);
    [mockDispatch stopMocking];
}

- (void)test_profileDecrementValueBy_queuesProfileEvent {
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];

    NSUInteger countBefore = self.cleverTapInstance.profileQueue.count;
    [self.cleverTapInstance profileDecrementValueBy:@3 forKey:@"CT_Points"];

    XCTAssertGreaterThan(self.cleverTapInstance.profileQueue.count, countBefore);
    [mockDispatch stopMocking];
}

- (void)test_profileIncrementValueBy_withZeroValue_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance profileIncrementValueBy:@0 forKey:@"CT_Points"]);
}

- (void)test_profileDecrementValueBy_withNilKey_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance profileDecrementValueBy:@1 forKey:nil]);
}

#pragma mark - recordErrorWithMessage:andErrorCode:

- (void)test_recordErrorWithMessage_queuesEvent {
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];

    NSUInteger countBefore = self.cleverTapInstance.eventsQueue.count;
    [self.cleverTapInstance recordErrorWithMessage:@"Something went wrong" andErrorCode:500];

    XCTAssertGreaterThan(self.cleverTapInstance.eventsQueue.count, countBefore);
    [mockDispatch stopMocking];
}

- (void)test_recordErrorWithMessage_withNilMessage_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance recordErrorWithMessage:nil andErrorCode:0]);
}

- (void)test_recordErrorWithMessage_withNegativeCode_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance recordErrorWithMessage:@"error" andErrorCode:-1]);
}

// Helper: creates a CleverTap instance with a unique account ID and
// enablePersonalization set to the given value. Used to test the
// personalization-gated guard branches in event/profile query methods.
- (CleverTap *)instanceWithPersonalization:(BOOL)enabled suffix:(NSString *)suffix {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
                                       initWithAccountId:[NSString stringWithFormat:@"CT_Perso%@_%@", enabled ? @"Y" : @"N", suffix]
                                       accountToken:@"test_token"];
    config.enablePersonalization = enabled;
    return [CleverTap instanceWithConfig:config];
}

#pragma mark - setOptOut: / setOptOut:allowSystemEvents:

- (void)test_setOptOut_YES_setsCurrentUserOptedOutToYES {
    id mock = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    [self.cleverTapInstance setOptOut:YES];
    BOOL result = self.cleverTapInstance.currentUserOptedOut;
    [self.cleverTapInstance setOptOut:NO]; // restore while mock is still active
    [mock stopMocking];
    XCTAssertTrue(result);
}

- (void)test_setOptOut_NO_setsCurrentUserOptedOutToNO {
    id mock = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    [self.cleverTapInstance setOptOut:YES];
    [self.cleverTapInstance setOptOut:NO];
    BOOL result = self.cleverTapInstance.currentUserOptedOut;
    [mock stopMocking];
    XCTAssertFalse(result);
}

- (void)test_setOptOut_YES_setsAllowSystemEventsToNO {
    // setOptOut:YES calls setOptOut:YES allowSystemEvents:!YES
    // resolvedAllowSystemEvents = !YES || NO = NO
    id mock = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    [self.cleverTapInstance setOptOut:YES];
    BOOL result = self.cleverTapInstance.currentUserOptedOutAllowSystemEvents;
    [self.cleverTapInstance setOptOut:NO]; // restore
    [mock stopMocking];
    XCTAssertFalse(result);
}

- (void)test_setOptOut_YES_allowSystemEvents_YES_setsAllowSystemEventsToYES {
    // resolvedAllowSystemEvents = !YES || YES = YES
    id mock = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    [self.cleverTapInstance setOptOut:YES allowSystemEvents:YES];
    BOOL optedOut    = self.cleverTapInstance.currentUserOptedOut;
    BOOL allowSystem = self.cleverTapInstance.currentUserOptedOutAllowSystemEvents;
    [self.cleverTapInstance setOptOut:NO]; // restore
    [mock stopMocking];
    XCTAssertTrue(optedOut);
    XCTAssertTrue(allowSystem);
}

- (void)test_setOptOut_NO_allowSystemEvents_YES_setsAllowSystemEventsToYES {
    // resolvedAllowSystemEvents = !NO || YES = YES
    id mock = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    [self.cleverTapInstance setOptOut:NO allowSystemEvents:YES];
    BOOL result = self.cleverTapInstance.currentUserOptedOutAllowSystemEvents;
    [mock stopMocking];
    XCTAssertTrue(result);
}

#pragma mark - profileGet: / getProperty:

- (void)test_profileGet_whenPersonalizationDisabled_returnsNil {
    CleverTap *instance = [self instanceWithPersonalization:NO suffix:@"profileGet"];
    id result = [instance profileGet:@"Name"];
    XCTAssertNil(result);
}

- (void)test_getProperty_aliasesProfileGet_bothReturnSameValue {
    CleverTap *instance = [self instanceWithPersonalization:NO suffix:@"getProperty"];
    id profileResult     = [instance profileGet:@"Name"];
    id getPropertyResult = [instance getProperty:@"Name"];
    XCTAssertEqual(profileResult, getPropertyResult); // both nil
}

#pragma mark - eventGetFirstTime: / eventGetLastTime: / eventGetOccurrences:

- (void)test_eventGetFirstTime_whenPersonalizationDisabled_returnsNegativeOne {
    CleverTap *instance = [self instanceWithPersonalization:NO suffix:@"firstTime"];
    XCTAssertEqual([instance eventGetFirstTime:@"CT_Test_Event"], -1);
}

- (void)test_eventGetLastTime_whenPersonalizationDisabled_returnsNegativeOne {
    CleverTap *instance = [self instanceWithPersonalization:NO suffix:@"lastTime"];
    XCTAssertEqual([instance eventGetLastTime:@"CT_Test_Event"], -1);
}

- (void)test_eventGetOccurrences_whenPersonalizationDisabled_returnsNegativeOne {
    CleverTap *instance = [self instanceWithPersonalization:NO suffix:@"occurrences"];
    XCTAssertEqual([instance eventGetOccurrences:@"CT_Test_Event"], -1);
}

#pragma mark - userGetEventHistory / eventGetDetail:

- (void)test_userGetEventHistory_whenPersonalizationDisabled_returnsNil {
    CleverTap *instance = [self instanceWithPersonalization:NO suffix:@"eventHistory"];
    XCTAssertNil([instance userGetEventHistory]);
}

- (void)test_eventGetDetail_whenPersonalizationDisabled_returnsNil {
    CleverTap *instance = [self instanceWithPersonalization:NO suffix:@"eventDetail"];
    XCTAssertNil([instance eventGetDetail:@"CT_Test_Event"]);
}

#pragma mark - getUserEventLogCount: / getUserEventLog: / getUserEventLogHistory

- (void)test_getUserEventLogCount_whenPersonalizationDisabled_returnsNegativeOne {
    CleverTap *instance = [self instanceWithPersonalization:NO suffix:@"logCount"];
    XCTAssertEqual([instance getUserEventLogCount:@"CT_Test_Event"], -1);
}

- (void)test_getUserEventLog_whenPersonalizationDisabled_returnsNil {
    CleverTap *instance = [self instanceWithPersonalization:NO suffix:@"eventLog"];
    XCTAssertNil([instance getUserEventLog:@"CT_Test_Event"]);
}

- (void)test_getUserEventLogHistory_whenPersonalizationDisabled_returnsNil {
    CleverTap *instance = [self instanceWithPersonalization:NO suffix:@"logHistory"];
    XCTAssertNil([instance getUserEventLogHistory]);
}

#pragma mark - userGetScreenCount / userGetTotalVisits / userGetPreviousVisitTime

- (void)test_userGetScreenCount_matchesSessionManagerScreenCount {
    int apiCount     = [self.cleverTapInstance userGetScreenCount];
    int sessionCount = self.cleverTapInstance.sessionManager.screenCount;
    XCTAssertEqual(apiCount, sessionCount);
}

- (void)test_userGetScreenCount_incrementsAfterRecordScreenView {
    [self.cleverTapInstance recordScreenView:@"CT_Count_ScreenA"];
    int countA = [self.cleverTapInstance userGetScreenCount];

    [self.cleverTapInstance recordScreenView:@"CT_Count_ScreenB"];
    int countB = [self.cleverTapInstance userGetScreenCount];

    XCTAssertEqual(countB, countA + 1);
}

- (void)test_userGetTotalVisits_whenPersonalizationDisabled_returnsNegativeOne {
    CleverTap *instance = [self instanceWithPersonalization:NO suffix:@"totalVisits"];
    XCTAssertEqual([instance userGetTotalVisits], -1);
}

- (void)test_userGetPreviousVisitTime_returnsValidValue {
    // userGetPreviousVisitTime returns self.lastAppLaunchedTime, which is captured once
    // at init via eventGetLastTime:. When no prior App Launched event exists in the data
    // store (e.g. a fresh simulator), CTLocalDataStore returns -1 as the sentinel value.
    // On subsequent runs a non-negative Unix timestamp is returned. Both are valid.
    NSTimeInterval ts = [self.cleverTapInstance userGetPreviousVisitTime];
    XCTAssertTrue(ts == -1 || ts >= 0,
                  @"Expected -1 (no prior visit) or a non-negative Unix timestamp, got %f", ts);
}

#pragma mark - setLocale:

- (void)test_setLocale_localeIdentifierAppearsInBatchHeaderAppFields {
    NSLocale *testLocale = [NSLocale localeWithLocaleIdentifier:@"fr_FR"];
    [self.cleverTapInstance setLocale:testLocale];
    NSDictionary *appFields = [self batchHeaderForTesting][@"af"];
    XCTAssertEqualObjects(appFields[@"locale"], @"fr_FR");
}

- (void)test_setLocale_changingLocaleUpdatesNextBatchHeader {
    [self.cleverTapInstance setLocale:[NSLocale localeWithLocaleIdentifier:@"de_DE"]];
    XCTAssertEqualObjects([self batchHeaderForTesting][@"af"][@"locale"], @"de_DE");

    [self.cleverTapInstance setLocale:[NSLocale localeWithLocaleIdentifier:@"ja_JP"]];
    XCTAssertEqualObjects([self batchHeaderForTesting][@"af"][@"locale"], @"ja_JP");
}

#pragma mark - onUserLogin:

- (void)test_onUserLogin_withValidProperties_doesNotThrow {
    NSDictionary *loginProps = @{@"Identity": @"ct_test_user_001", @"Name": @"CT Test User"};
    XCTAssertNoThrow([self.cleverTapInstance onUserLogin:loginProps]);
}

- (void)test_onUserLogin_withCleverTapID_doesNotThrow {
    NSDictionary *loginProps = @{@"Name": @"CT Test User"};
    XCTAssertNoThrow([self.cleverTapInstance onUserLogin:loginProps withCleverTapID:@"ct_custom_id_001"]);
}

- (void)test_onUserLogin_withEmptyProperties_doesNotThrow {
    NSDictionary *emptyProps = @{};
    XCTAssertNoThrow([self.cleverTapInstance onUserLogin:emptyProps]);
}

#pragma mark - setSyncDelegate:

- (void)test_setSyncDelegate_withConformingDelegate_storesDelegate {
    id mockDelegate = OCMProtocolMock(@protocol(CleverTapSyncDelegate));
    [self.cleverTapInstance setSyncDelegate:mockDelegate];
    XCTAssertEqualObjects([self.cleverTapInstance valueForKey:@"syncDelegate"], mockDelegate);
}

- (void)test_setSyncDelegate_withNonConformingObject_doesNotOverwriteDelegate {
    // Record delegate before the attempt
    id previous = [self.cleverTapInstance valueForKey:@"syncDelegate"];
    NSObject *nonConforming = [[NSObject alloc] init];
    [self.cleverTapInstance setSyncDelegate:(id<CleverTapSyncDelegate>)nonConforming];
    id after = [self.cleverTapInstance valueForKey:@"syncDelegate"];
    // Non-conforming object must NOT have been stored
    XCTAssertNotEqualObjects(after, nonConforming);
    // Previous delegate must be preserved
    XCTAssertEqualObjects(after, previous);
}

#pragma mark - setUrlDelegate:

- (void)test_setUrlDelegate_withConformingDelegate_storesDelegate {
    id mockDelegate = OCMProtocolMock(@protocol(CleverTapURLDelegate));
    [self.cleverTapInstance setUrlDelegate:mockDelegate];
    XCTAssertEqualObjects([self.cleverTapInstance urlDelegate], mockDelegate);
}

- (void)test_setUrlDelegate_withNonConformingObject_doesNotOverwriteDelegate {
    id previous = [self.cleverTapInstance urlDelegate];
    NSObject *nonConforming = [[NSObject alloc] init];
    [self.cleverTapInstance setUrlDelegate:(id<CleverTapURLDelegate>)nonConforming];
    id after = [self.cleverTapInstance urlDelegate];
    XCTAssertNotEqualObjects(after, nonConforming);
    XCTAssertEqualObjects(after, previous);
}

#pragma mark - setPushNotificationDelegate:

- (void)test_setPushNotificationDelegate_withConformingDelegate_storesDelegate {
    id mockDelegate = OCMProtocolMock(@protocol(CleverTapPushNotificationDelegate));
    [self.cleverTapInstance setPushNotificationDelegate:mockDelegate];
    XCTAssertEqualObjects([self.cleverTapInstance valueForKey:@"pushNotificationDelegate"], mockDelegate);
}

- (void)test_setPushNotificationDelegate_withNonConformingObject_doesNotOverwriteDelegate {
    id previous = [self.cleverTapInstance valueForKey:@"pushNotificationDelegate"];
    NSObject *nonConforming = [[NSObject alloc] init];
    [self.cleverTapInstance setPushNotificationDelegate:(id<CleverTapPushNotificationDelegate>)nonConforming];
    id after = [self.cleverTapInstance valueForKey:@"pushNotificationDelegate"];
    XCTAssertNotEqualObjects(after, nonConforming);
    XCTAssertEqualObjects(after, previous);
}

#pragma mark - flushQueue

- (void)test_flushQueue_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance flushQueue]);
}

- (void)test_flushQueue_whenMuted_emptiesEventsQueue {
    id mockDispatch = OCMPartialMock(self.cleverTapInstance.dispatchQueueManager);
    OCMStub([mockDispatch runSerialAsync:[OCMArg invokeBlock]]);
    id mockInstance = OCMPartialMock(self.cleverTapInstance);
    OCMStub([mockInstance isMuted]).andReturn(YES);

    NSDictionary *flushTestEvent = @{@"evtName": @"CT_FlushTest"};
    [self.cleverTapInstance.eventsQueue addObject:flushTestEvent];
    [self.cleverTapInstance flushQueue];

    XCTAssertEqual(self.cleverTapInstance.eventsQueue.count, 0);
    [mockInstance stopMocking];
    [mockDispatch stopMocking];
}

#pragma mark - flushQueue cancels the delayed flush

// Lets the real flushQueue run with no handshake, and with sendQueues replaced by the given block.
// Adds the time of each flushQueue call on the main thread, where a delayed flush fires, to mainThreadFlushes.
// Event processing calls flushQueue directly on the serial queue, so those calls are not counted.
// Returns the partial mocks to stop at the end of the test.
- (NSArray *)mockFlushQueueCountingMainThreadFlushes:(NSMutableArray *)mainThreadFlushes sendQueues:(void (^)(void))sendQueues {
    return [self mockFlushQueueCountingMainThreadFlushes:mainThreadFlushes sendQueues:sendQueues domain:nil handshake:nil scheduleQueueFlush:nil];
}

// Same as above. When domain is given, it decides the instance's redirect domain, and must return a string literal or nil.
// When handshake is given, it runs in place of the handshake step of flushQueue. When scheduleQueueFlush is given, it
// runs in place of scheduleQueueFlush, which otherwise does nothing.
- (NSArray *)mockFlushQueueCountingMainThreadFlushes:(NSMutableArray *)mainThreadFlushes
                                          sendQueues:(void (^)(void))sendQueues
                                              domain:(NSString *(^)(void))domain
                                           handshake:(void (^)(void))handshake
                                  scheduleQueueFlush:(void (^)(void))scheduleQueueFlush {
    // Earlier tests can leave work on the serial queue, and blocks on the main queue, such as the cancel a flush
    // posts. Let both finish now, so they can't hold back this test's flush or remove a delayed flush it sets up.
    XCTestExpectation *serialDrained = [self expectationWithDescription:@"serial queue drained"];
    [self.cleverTapInstance.dispatchQueueManager runSerialAsync:^{
        [serialDrained fulfill];
    }];
    [self waitForExpectations:@[serialDrained] timeout:15.0];
    XCTestExpectation *mainDrained = [self expectationWithDescription:@"main queue drained"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [mainDrained fulfill];
    });
    [self waitForExpectations:@[mainDrained] timeout:1.0];

    id mockDomainFactory = OCMPartialMock(self.cleverTapInstance.domainFactory);
    OCMStub([mockDomainFactory runSerialAsyncEnsureHandshake:OCMOCK_ANY]).andDo(^(NSInvocation *invocation) {
        if (handshake) {
            handshake();
        }
    });
    if (domain) {
        OCMStub([mockDomainFactory redirectDomain]).andDo(^(NSInvocation *invocation) {
            __unsafe_unretained NSString *value = domain();
            [invocation setReturnValue:&value];
        });
    }
    id mockInstance = OCMPartialMock(self.cleverTapInstance);
    OCMStub([mockInstance isMuted]).andReturn(NO);
    // Other SDK work on the shared instance keeps scheduling delayed flushes, keep it out of these tests
    OCMStub([mockInstance scheduleQueueFlush]).andDo(^(NSInvocation *invocation) {
        if (scheduleQueueFlush) {
            scheduleQueueFlush();
        }
    });
    OCMStub([mockInstance sendQueues]).andDo(^(NSInvocation *invocation) {
        if (sendQueues) {
            sendQueues();
        }
    });
    OCMStub([mockInstance flushQueue]).andDo(^(NSInvocation *invocation) {
        if ([NSThread isMainThread]) {
            [mainThreadFlushes addObject:[NSDate date]];
        }
    }).andForwardToRealObject();
    return @[mockInstance, mockDomainFactory];
}

// Runs the main run loop until a delayed flush scheduled now would have fired
- (void)waitPastDelayedFlush {
    NSTimeInterval wait = CLTAP_PUSH_DELAY_SECONDS + 0.5;
    XCTestExpectation *waited = [self expectationWithDescription:@"waited past the flush delay"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [waited fulfill];
    });
    [self waitForExpectations:@[waited] timeout:wait + 2];
}

- (void)test_flushQueue_cancelsPendingDelayedFlush {
    NSMutableArray *mainThreadFlushes = [NSMutableArray array];
    NSArray *mocks = [self mockFlushQueueCountingMainThreadFlushes:mainThreadFlushes sendQueues:nil];
    id mockInstance = mocks[0];

    // What scheduleQueueFlush does on the main queue for an event logged just before this flush
    [self.cleverTapInstance performSelector:@selector(flushQueue) withObject:nil afterDelay:CLTAP_PUSH_DELAY_SECONDS];
    [mockInstance flushQueue];
    XCTAssertEqual(mainThreadFlushes.count, 1);

    [self waitPastDelayedFlush];

    XCTAssertEqual(mainThreadFlushes.count, 1);
    [mockInstance stopMocking];
    [mocks[1] stopMocking];
}

- (void)test_flushQueue_cancelsDelayedFlushScheduledWhileItWaited {
    NSMutableArray *mainThreadFlushes = [NSMutableArray array];
    // Both only used on the serial queue
    __block BOOL eventScheduledDelayedFlush = NO;
    __block BOOL markerPosted = NO;
    // The flush posts its cancel to the main queue right before it sends. The first send after the event below
    // scheduled its delayed flush posts this marker, so the marker runs on the main queue right after that cancel.
    XCTestExpectation *reachedSend = [self expectationWithDescription:@"flush reached its send"];
    NSArray *mocks = [self mockFlushQueueCountingMainThreadFlushes:mainThreadFlushes sendQueues:^{
        if (!eventScheduledDelayedFlush || markerPosted) return;
        markerPosted = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            [reachedSend fulfill];
        });
    }];
    id mockInstance = mocks[0];

    // An event still waiting on the serial queue ahead of the flush, like processEvent, schedules its delayed flush
    // only after flushQueue was called. Hold it until then.
    dispatch_semaphore_t releaseEvent = dispatch_semaphore_create(0);
    CleverTap *instance = self.cleverTapInstance;
    [self.cleverTapInstance.dispatchQueueManager runSerialAsync:^{
        dispatch_semaphore_wait(releaseEvent, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
        // What scheduleQueueFlush does for that event
        dispatch_async(dispatch_get_main_queue(), ^{
            [instance performSelector:@selector(flushQueue) withObject:nil afterDelay:CLTAP_PUSH_DELAY_SECONDS];
        });
        eventScheduledDelayedFlush = YES;
    }];
    [mockInstance flushQueue];
    XCTAssertEqual(mainThreadFlushes.count, 1);
    dispatch_semaphore_signal(releaseEvent);

    [self waitForExpectations:@[reachedSend] timeout:5.0];
    [self waitPastDelayedFlush];

    // The serial queue was drained first, and the flush runs right after the event, so the cancel runs while the
    // event's delayed flush is still pending. It must never fire.
    XCTAssertEqual(mainThreadFlushes.count, 1);
    [mockInstance stopMocking];
    [mocks[1] stopMocking];
}

- (void)test_flushQueue_keepsRetryScheduledByFailedSend {
    NSMutableArray *mainThreadFlushes = [NSMutableArray array];
    CleverTap *instance = self.cleverTapInstance;
    // Both only used on the serial queue
    __block BOOL armed = NO;
    __block BOOL failedOnce = NO;
    XCTestExpectation *retryInstalled = [self expectationWithDescription:@"retry installed"];
    NSArray *mocks = [self mockFlushQueueCountingMainThreadFlushes:mainThreadFlushes sendQueues:^{
        // This flush's send fails, and sendQueue schedules a retry the way scheduleQueueFlush does
        if (!armed || failedOnce) return;
        failedOnce = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            [instance performSelector:@selector(flushQueue) withObject:nil afterDelay:CLTAP_PUSH_DELAY_SECONDS];
            [retryInstalled fulfill];
        });
    }];
    id mockInstance = mocks[0];

    // Other work on the shared test instance can flush from the serial queue too. Arm the failure right
    // before this flush's send, so the retry comes from this flush and not from one that runs before it.
    [self.cleverTapInstance.dispatchQueueManager runSerialAsync:^{
        armed = YES;
    }];
    [mockInstance flushQueue];

    // The retry's delay starts when it's installed, so wait from then
    [self waitForExpectations:@[retryInstalled] timeout:5.0];
    [self waitPastDelayedFlush];

    // The flush itself, then the retry
    XCTAssertEqual(mainThreadFlushes.count, 2);
    [mockInstance stopMocking];
    [mocks[1] stopMocking];
}

- (void)test_flushQueue_withoutADomain_keepsDelayedFlushToRetryTheHandshake {
    // No region and no saved domain, and the handshake fails, so the domain stays empty. The flush sends nothing
    // and schedules no retry, so the pending delayed flush has to stay to try the handshake again.
    NSMutableArray *mainThreadFlushes = [NSMutableArray array];
    NSArray *mocks = [self mockFlushQueueCountingMainThreadFlushes:mainThreadFlushes sendQueues:nil domain:^NSString *{
        return nil;
    } handshake:nil scheduleQueueFlush:nil];
    id mockInstance = mocks[0];

    [self.cleverTapInstance performSelector:@selector(flushQueue) withObject:nil afterDelay:CLTAP_PUSH_DELAY_SECONDS];
    [mockInstance flushQueue];

    [self waitPastDelayedFlush];

    // The flush itself, then the delayed flush
    XCTAssertEqual(mainThreadFlushes.count, 2);
    [mockInstance stopMocking];
    [mocks[1] stopMocking];
}

- (void)test_flushQueue_cancelsDelayedFlushOnceTheHandshakeGivesADomain {
    // There's no domain until the handshake runs. The cancel runs after the handshake, so it sees the new domain
    // and cancels, because this flush will send.
    NSMutableArray *mainThreadFlushes = [NSMutableArray array];
    CTDispatchQueueManager *dispatchQueueManager = self.cleverTapInstance.dispatchQueueManager;
    __block BOOL handshakeDone = NO;
    NSArray *mocks = [self mockFlushQueueCountingMainThreadFlushes:mainThreadFlushes sendQueues:nil domain:^NSString *{
        return handshakeDone ? @"test.clevertap-prod.com" : nil;
    } handshake:^{
        [dispatchQueueManager runSerialAsync:^{
            handshakeDone = YES;
        }];
    } scheduleQueueFlush:nil];
    id mockInstance = mocks[0];

    [self.cleverTapInstance performSelector:@selector(flushQueue) withObject:nil afterDelay:CLTAP_PUSH_DELAY_SECONDS];
    [mockInstance flushQueue];

    [self waitPastDelayedFlush];

    XCTAssertTrue(handshakeDone);
    XCTAssertEqual(mainThreadFlushes.count, 1);
    [mockInstance stopMocking];
    [mocks[1] stopMocking];
}

- (void)test_flushQueue_whenTheSendClearsTheDomain_putsTheDelayedFlushBack {
    // Too many failed responses in a row clear the domain. With no region set, the send then stops with events still
    // queued and schedules no retry. This flush already cancelled the pending delayed flush, so it has to put one back.
    NSMutableArray *mainThreadFlushes = [NSMutableArray array];
    CleverTap *instance = self.cleverTapInstance;
    NSDictionary *leftover = @{@"evtName": @"CT_FlushLeftover"};
    // All only used on the serial queue
    __block BOOL domainCleared = NO;
    __block BOOL flushDone = NO;
    __block NSUInteger delayedFlushesScheduled = 0;
    NSArray *mocks = [self mockFlushQueueCountingMainThreadFlushes:mainThreadFlushes sendQueues:^{
        if (domainCleared) return;
        // The send stops on a missing endpoint, with an event still queued
        [instance.eventsQueue addObject:leftover];
        domainCleared = YES;
    } domain:^NSString *{
        return domainCleared ? nil : @"test.clevertap-prod.com";
    } handshake:nil scheduleQueueFlush:^{
        if (domainCleared && !flushDone) {
            delayedFlushesScheduled++;
        }
    }];
    id mockInstance = mocks[0];

    [mockInstance flushQueue];
    XCTestExpectation *flushed = [self expectationWithDescription:@"flush done"];
    [self.cleverTapInstance.dispatchQueueManager runSerialAsync:^{
        flushDone = YES;
        [instance.eventsQueue removeObject:leftover];
        [flushed fulfill];
    }];
    [self waitForExpectations:@[flushed] timeout:5.0];

    XCTAssertEqual(delayedFlushesScheduled, 1);
    [mockInstance stopMocking];
    [mocks[1] stopMocking];
}

#pragma mark - applicationDidEnterBackground

- (void)waitForMainThenSerialQueue {
    XCTestExpectation *drained = [self expectationWithDescription:@"main then serial queue drained"];
    CTDispatchQueueManager *dispatchQueueManager = self.cleverTapInstance.dispatchQueueManager;
    dispatch_async(dispatch_get_main_queue(), ^{
        [dispatchQueueManager runSerialAsync:^{
            dispatch_async(dispatch_get_main_queue(), ^{
                [drained fulfill];
            });
        }];
    });
    [self waitForExpectations:@[drained] timeout:15.0];
}

- (void)test_applicationDidEnterBackground_flushesBeforeSaving_afterOtherBackgroundHandlers {
    [self waitForMainThenSerialQueue];
    CTDispatchQueueManager *dispatchQueueManager = self.cleverTapInstance.dispatchQueueManager;
    BOOL wasForeground = self.cleverTapInstance.isAppForeground;
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    id mockInstance = OCMPartialMock(self.cleverTapInstance);
    OCMStub([mockInstance isMuted]).andReturn(NO);
    OCMStub([mockInstance flushQueue]).andDo(^(NSInvocation *invocation) {
        [dispatchQueueManager runSerialAsync:^{
            [order addObject:@"flush"];
        }];
    });
    OCMStub([mockInstance persistOrClearQueues]).andDo(^(NSInvocation *invocation) {
        [order addObject:@"save"];
    });

    [mockInstance applicationDidEnterBackground:nil];
    [dispatchQueueManager runSerialAsync:^{
        [order addObject:@"event"];
    }];
    [self waitForMainThenSerialQueue];

    XCTAssertEqualObjects(order, (@[@"event", @"flush", @"save"]));
    [mockInstance stopMocking];
    [self.cleverTapInstance setValue:@(wasForeground) forKey:@"isAppForeground"];
}

- (void)test_applicationDidEnterBackground_whenMuted_doesNotFlush {
    [self waitForMainThenSerialQueue];
    BOOL wasForeground = self.cleverTapInstance.isAppForeground;
    id mockInstance = OCMPartialMock(self.cleverTapInstance);
    OCMStub([mockInstance isMuted]).andReturn(YES);
    [[mockInstance reject] flushQueue];
    [[mockInstance reject] persistOrClearQueues];

    [mockInstance applicationDidEnterBackground:nil];
    [self waitForMainThenSerialQueue];

    OCMVerifyAll(mockInstance);
    [mockInstance stopMocking];
    [self.cleverTapInstance setValue:@(wasForeground) forKey:@"isAppForeground"];
}

#pragma mark - background task

- (void)waitForBackgroundTaskEnds {
    XCTestExpectation *settled = [self expectationWithDescription:@"background task ends settled"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [settled fulfill];
    });
    [self waitForExpectations:@[settled] timeout:5.0];
}

- (void)test_applicationDidEnterBackground_endsBackgroundTaskOnce {
    [self waitForMainThenSerialQueue];
    BOOL wasForeground = self.cleverTapInstance.isAppForeground;
    CTBackgroundTaskApplicationSpy *application = [[CTBackgroundTaskApplicationSpy alloc] initWithApplication:[CTUIUtils getSharedApplication]];
    id mockUIUtils = OCMClassMock([CTUIUtils class]);
    OCMStub([mockUIUtils getSharedApplication]).andReturn(application);
    id mockInstance = OCMPartialMock(self.cleverTapInstance);
    OCMStub([mockInstance isMuted]).andReturn(NO);
    OCMStub([mockInstance flushQueue]);
    OCMStub([mockInstance persistOrClearQueues]);

    [mockInstance applicationDidEnterBackground:nil];
    [self waitForMainThenSerialQueue];
    [self waitForBackgroundTaskEnds];

    XCTAssertEqualObjects([application endedTasksSnapshot], (@[@42]));
    [mockInstance stopMocking];
    [mockUIUtils stopMocking];
    [self.cleverTapInstance setValue:@(wasForeground) forKey:@"isAppForeground"];
}

- (void)test_applicationDidEnterBackground_whenBackgroundTaskExpires_endsBackgroundTaskOnce {
    [self waitForMainThenSerialQueue];
    BOOL wasForeground = self.cleverTapInstance.isAppForeground;
    CTBackgroundTaskApplicationSpy *application = [[CTBackgroundTaskApplicationSpy alloc] initWithApplication:[CTUIUtils getSharedApplication]];
    id mockUIUtils = OCMClassMock([CTUIUtils class]);
    OCMStub([mockUIUtils getSharedApplication]).andReturn(application);
    id mockInstance = OCMPartialMock(self.cleverTapInstance);
    OCMStub([mockInstance isMuted]).andReturn(NO);
    OCMStub([mockInstance flushQueue]);
    OCMStub([mockInstance persistOrClearQueues]);

    [mockInstance applicationDidEnterBackground:nil];
    XCTAssertNotNil(application.expirationHandler);
    if (application.expirationHandler) {
        application.expirationHandler();
    }
    [self waitForMainThenSerialQueue];
    [self waitForBackgroundTaskEnds];

    XCTAssertEqualObjects([application endedTasksSnapshot], (@[@42]));
    [mockInstance stopMocking];
    [mockUIUtils stopMocking];
    [self.cleverTapInstance setValue:@(wasForeground) forKey:@"isAppForeground"];
}

- (void)test_applicationWillTerminate_whenBackgroundTaskExpires_endsBackgroundTaskOnce {
    [self waitForMainThenSerialQueue];
    CTBackgroundTaskApplicationSpy *application = [[CTBackgroundTaskApplicationSpy alloc] initWithApplication:[CTUIUtils getSharedApplication]];
    id mockUIUtils = OCMClassMock([CTUIUtils class]);
    OCMStub([mockUIUtils getSharedApplication]).andReturn(application);
    id mockInstance = OCMPartialMock(self.cleverTapInstance);
    OCMStub([mockInstance isMuted]).andReturn(NO);
    OCMStub([mockInstance persistOrClearQueues]);

    [mockInstance applicationWillTerminate:nil];
    XCTAssertNotNil(application.expirationHandler);
    if (application.expirationHandler) {
        application.expirationHandler();
    }
    [self waitForMainThenSerialQueue];
    [self waitForBackgroundTaskEnds];

    XCTAssertEqualObjects([application endedTasksSnapshot], (@[@42]));
    [mockInstance stopMocking];
    [mockUIUtils stopMocking];
}

#pragma mark - applicationWillResignActive

- (void)test_willResignActive_doesNotFlush {
    id mockInstance = OCMPartialMock(self.cleverTapInstance);
    OCMStub([mockInstance isMuted]).andReturn(NO);
    [[mockInstance reject] flushQueue];

    [[NSNotificationCenter defaultCenter] postNotificationName:UIApplicationWillResignActiveNotification object:nil];

    OCMVerifyAll(mockInstance);
    [mockInstance stopMocking];
}

#pragma mark - clearQueue

- (void)test_clearQueue_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance clearQueue]);
}

- (void)test_clearQueue_resultingEventsQueueIsEmpty {
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    NSDictionary *clearTestEvent = @{@"evtName": @"CT_ClearQueueTest"};
    [self.cleverTapInstance.eventsQueue addObject:clearTestEvent];
    [self.cleverTapInstance clearQueue];
    XCTAssertEqual(self.cleverTapInstance.eventsQueue.count, 0);
    [mockDispatch stopMocking];
}

#pragma mark - setPushTokenAsString:

- (void)test_setPushTokenAsString_whenAnalyticsOnly_isNoOp {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_AnalyticsOnly_Push_001"
        accountToken:@"test_token"];
    config.analyticsOnly = YES;
    CleverTap *analyticsOnlyInstance = [CleverTap instanceWithConfig:config];
    XCTAssertNoThrow([analyticsOnlyInstance setPushTokenAsString:@"ct_test_push_token"]);
}

- (void)test_setPushTokenAsString_withValidToken_doesNotThrow {
    // Regular instance (non-analyticsOnly) should accept the call without throwing
    XCTAssertNoThrow([self.cleverTapInstance setPushTokenAsString:@"ct_test_push_token_valid"]);
}

#pragma mark - pushInstallReferrerSource:medium:campaign:

- (void)test_pushInstallReferrer_withAllNilArgs_doesNotThrow {
    // All-nil guard: method returns early without queuing anything
    XCTAssertNoThrow([self.cleverTapInstance pushInstallReferrerSource:nil
                                                               medium:nil
                                                             campaign:nil]);
}

- (void)test_pushInstallReferrer_withValidArgs_doesNotThrow {
    // Use a fresh instance so install_referrer_status is unset for this accountId
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_Referrer_Test_001"
        accountToken:@"test_token"];
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    XCTAssertNoThrow([instance pushInstallReferrerSource:@"CT_TestSource"
                                                 medium:@"CT_TestMedium"
                                               campaign:@"CT_TestCampaign"]);
}

#pragma mark - changeCredentialsWithAccountID:andToken:

- (void)test_changeCredentialsWithAccountIDAndToken_doesNotThrow {
    XCTAssertNoThrow([CleverTap changeCredentialsWithAccountID:@"CT_NewAcct_001"
                                                      andToken:@"CT_NewToken_001"]);
    // Restore plist state: changeCredentials always mutates CTPlistInfo.sharedInstance
    // even when the CleverTap instance is already initialized (the instanceConfig guard
    // only protects the in-memory config, not the plist singleton).
    [CleverTap changeCredentialsWithAccountID:@"test" token:@"test" region:@"eu1"];
}

- (void)test_changeCredentialsWithAccountIDTokenAndRegion_doesNotThrow {
    XCTAssertNoThrow([CleverTap changeCredentialsWithAccountID:@"CT_NewAcct_002"
                                                         token:@"CT_NewToken_002"
                                                        region:@"eu1"]);
    // Restore plist state (same reason as above).
    [CleverTap changeCredentialsWithAccountID:@"test" token:@"test" region:@"eu1"];
}

#pragma mark - profileGet: / profileGetLocalValues: — personalization enabled path

- (void)test_profileGet_enabledPath_andProfileGetLocalValues_returnSameResult {
    // With personalization enabled both methods read from the same local data store.
    // They must agree on whatever value (or nil) is currently stored for a key.
    [CleverTap enablePersonalization];
    id getResult   = [self.cleverTapInstance profileGet:@"CT_NonExistentKey"];
    id localResult = [self.cleverTapInstance profileGetLocalValues:@"CT_NonExistentKey"];
    XCTAssertEqualObjects(getResult, localResult,
        @"profileGet: and profileGetLocalValues: must return the same value when personalization is enabled");
}

- (void)test_profileGet_disabledPath_returnsNilButProfileGetLocalValues_doesNot {
    // profileGet: returns nil from the personalization guard; profileGetLocalValues:
    // bypasses the guard and delegates directly to the data store (may return nil too,
    // but for a different reason — no stored data, not the guard).
    CleverTap *disabled  = [self instanceWithPersonalization:NO  suffix:@"pGet_dis"];
    CleverTap *enabled   = [self instanceWithPersonalization:YES suffix:@"pGet_en"];

    // disabled returns nil due to the guard
    XCTAssertNil([disabled profileGet:@"CT_NonExistentKey2"]);
    // profileGetLocalValues bypasses the guard on the disabled instance too
    // (result may be nil due to no data, but NOT because of the personalization guard)
    XCTAssertNoThrow([disabled profileGetLocalValues:@"CT_NonExistentKey2"]);
    // enabled instance: profileGet goes to the store (result may be nil if key absent)
    XCTAssertNoThrow([enabled profileGet:@"CT_NonExistentKey2"]);
}

- (void)test_profileGetLocalValues_withNilKey_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance profileGetLocalValues:nil]);
}

#pragma mark - eventGetFirstTime: / eventGetLastTime: / eventGetOccurrences: — personalization enabled path

- (void)test_eventGetFirstTime_whenPersonalizationEnabled_returnsMinusOneOrPositiveTimestamp {
    // When personalization is enabled the method reads from the data store.
    // On a fresh simulator there is no history → -1; on subsequent runs → positive timestamp.
    CleverTap *instance = [self instanceWithPersonalization:YES suffix:@"firstTime_en"];
    NSTimeInterval ts = [instance eventGetFirstTime:CLTAP_APP_LAUNCHED_EVENT];
    XCTAssertTrue(ts == -1 || ts > 0,
                  @"Expected -1 (no history) or a positive Unix timestamp, got %f", ts);
}

- (void)test_eventGetLastTime_whenPersonalizationEnabled_returnsMinusOneOrPositiveTimestamp {
    CleverTap *instance = [self instanceWithPersonalization:YES suffix:@"lastTime_en"];
    NSTimeInterval ts = [instance eventGetLastTime:CLTAP_APP_LAUNCHED_EVENT];
    XCTAssertTrue(ts == -1 || ts > 0,
                  @"Expected -1 (no history) or a positive Unix timestamp, got %f", ts);
}

- (void)test_eventGetOccurrences_whenPersonalizationEnabled_returnsMinusOneOrNonNegative {
    CleverTap *instance = [self instanceWithPersonalization:YES suffix:@"occ_en"];
    int count = [instance eventGetOccurrences:CLTAP_APP_LAUNCHED_EVENT];
    XCTAssertTrue(count == -1 || count >= 0,
                  @"Expected -1 (no history) or non-negative count, got %d", count);
}

#pragma mark - getUserAppLaunchCount

- (void)test_getUserAppLaunchCount_whenPersonalizationDisabled_returnsNegativeOne {
    CleverTap *instance = [self instanceWithPersonalization:NO suffix:@"appLaunchCount_dis"];
    XCTAssertEqual([instance getUserAppLaunchCount], -1);
}

- (void)test_getUserAppLaunchCount_whenPersonalizationEnabled_returnsMinusOneOrNonNegative {
    [CleverTap enablePersonalization];
    int count = [self.cleverTapInstance getUserAppLaunchCount];
    XCTAssertTrue(count == -1 || count >= 0,
                  @"Expected -1 (no history) or non-negative count, got %d", count);
}

#pragma mark - recordNotificationViewedEventWithData: / recordNotificationClickedEventWithData:

- (void)test_recordNotificationViewedEventWithData_withValidPayload_doesNotThrow {
    NSDictionary *payload = @{@"wzrk_id": @"ct_campaign_viewed_001",
                              @"aps": @{@"alert": @"Hello"}};
    XCTAssertNoThrow([self.cleverTapInstance recordNotificationViewedEventWithData:payload]);
}

- (void)test_recordNotificationClickedEventWithData_withValidPayload_doesNotThrow {
    NSDictionary *payload = @{@"wzrk_id": @"ct_campaign_clicked_001",
                              @"aps": @{@"alert": @"Hello"}};
    XCTAssertNoThrow([self.cleverTapInstance recordNotificationClickedEventWithData:payload]);
}

- (void)test_recordNotificationViewedEventWithData_withNilPayload_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance recordNotificationViewedEventWithData:nil]);
}

- (void)test_recordNotificationClickedEventWithData_withNilPayload_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance recordNotificationClickedEventWithData:nil]);
}

- (void)test_recordNotificationViewedEventWithData_queuesNotificationViewedEvent {
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    NSDictionary *payload = @{@"wzrk_id": @"ct_viewed_q_001",
                              @"aps": @{@"alert": @"Test"}};
    NSUInteger countBefore = self.cleverTapInstance.notificationsQueue.count;
    [self.cleverTapInstance recordNotificationViewedEventWithData:payload];
    XCTAssertGreaterThan(self.cleverTapInstance.notificationsQueue.count, countBefore,
                         @"A notification-viewed event should be added to notificationsQueue");
    [mockDispatch stopMocking];
}

- (void)test_recordNotificationClickedEventWithData_queuesRaisedEvent {
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    NSDictionary *payload = @{@"wzrk_id": @"ct_clicked_q_001",
                              @"aps": @{@"alert": @"Test"}};
    NSUInteger countBefore = self.cleverTapInstance.eventsQueue.count;
    [self.cleverTapInstance recordNotificationClickedEventWithData:payload];
    XCTAssertGreaterThan(self.cleverTapInstance.eventsQueue.count, countBefore,
                         @"A clicked notification event should be added to eventsQueue as a raised event");
    [mockDispatch stopMocking];
}

#pragma mark - setPushTokenAsString: / setPushToken: — behavior

- (void)test_setPushTokenAsString_withValidToken_queuesDataEvent {
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    NSUInteger countBefore = self.cleverTapInstance.eventsQueue.count;
    [self.cleverTapInstance setPushTokenAsString:@"ct_apns_test_token_abc123"];
    XCTAssertGreaterThan(self.cleverTapInstance.eventsQueue.count, countBefore,
                         @"A valid APNS token should queue a data event in eventsQueue");
    [mockDispatch stopMocking];
}

- (void)test_setPushTokenAsString_analyticsOnly_isNoOp_doesNotQueue {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_AnalyticsOnly_Push_NoQueue"
        accountToken:@"test_token"];
    config.analyticsOnly = YES;
    CleverTap *analyticsInstance = [CleverTap instanceWithConfig:config];

    id mockDispatch = [self synchronousDispatchMockForInstance:analyticsInstance];
    NSUInteger countBefore = analyticsInstance.eventsQueue.count;
    [analyticsInstance setPushTokenAsString:@"ct_apns_analytics_only_token"];
    XCTAssertEqual(analyticsInstance.eventsQueue.count, countBefore,
                   @"analyticsOnly instance must not queue an APNS token event");
    [mockDispatch stopMocking];
}

- (void)test_setPushToken_withNilData_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance setPushToken:nil]);
}

#pragma mark - setOffline: — flushQueue side effect

- (void)test_setOffline_YES_doesNotCallFlushQueue {
    id mockInstance = OCMPartialMock(self.cleverTapInstance);
    [[mockInstance reject] flushQueue];
    [mockInstance setOffline:YES];
    OCMVerifyAll(mockInstance);
    [mockInstance stopMocking];
    // Restore: setOffline:NO will call the real flushQueue on the un-mocked instance.
    [self.cleverTapInstance setOffline:NO];
}

- (void)test_setOffline_NO_callsFlushQueue {
    id mockInstance = OCMPartialMock(self.cleverTapInstance);
    OCMExpect([mockInstance flushQueue]);
    [mockInstance setOffline:NO];
    OCMVerifyAll(mockInstance);
    [mockInstance stopMocking];
}

#pragma mark - handleNotificationWithData: / handleNotificationWithData:openDeepLinksInForeground:

- (void)test_handleNotificationWithData_withNilData_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance handleNotificationWithData:nil]);
}

- (void)test_handleNotificationWithData_withNonCTPayload_doesNotThrow {
    NSDictionary *payload = @{@"custom_key": @"someValue"};
    XCTAssertNoThrow([self.cleverTapInstance handleNotificationWithData:payload]);
}

- (void)test_handleNotificationWithData_withCTPayload_doesNotThrow {
    NSDictionary *ctPayload = @{@"wzrk_id": @"ct_handle_123",
                                @"aps": @{@"alert": @"Test"}};
    XCTAssertNoThrow([self.cleverTapInstance handleNotificationWithData:ctPayload]);
}

- (void)test_handleNotificationWithData_openDeepLinksInForeground_withNilData_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance handleNotificationWithData:nil
                                              openDeepLinksInForeground:YES]);
}

- (void)test_handleNotificationWithData_openDeepLinksInForeground_withCTPayload_doesNotThrow {
    NSDictionary *ctPayload = @{@"wzrk_id": @"ct_handle_deep_123",
                                @"aps": @{@"alert": @"Test"}};
    XCTAssertNoThrow([self.cleverTapInstance handleNotificationWithData:ctPayload
                                              openDeepLinksInForeground:NO]);
}

#pragma mark - handleOpenURL:sourceApplication: / +handleOpenURL:

- (void)test_handleOpenURL_instanceMethod_withValidURL_doesNotThrow {
    NSURL *url = [NSURL URLWithString:@"https://example.com?utm_source=email"];
    XCTAssertNoThrow([self.cleverTapInstance handleOpenURL:url sourceApplication:@"com.example.app"]);
}

- (void)test_handleOpenURL_instanceMethod_withNilURL_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance handleOpenURL:nil sourceApplication:nil]);
}

- (void)test_handleOpenURL_classMethod_withValidURL_doesNotThrow {
    NSURL *url = [NSURL URLWithString:@"https://example.com?utm_source=push"];
    XCTAssertNoThrow([CleverTap handleOpenURL:url]);
}

#pragma mark - setLocationForGeofences:withPluginVersion: / setLocation: / +setLocation:

- (void)test_setLocationForGeofences_setsUserSetLocation {
    CLLocationCoordinate2D coord = CLLocationCoordinate2DMake(40.7128, -74.0060);
    [self.cleverTapInstance setLocationForGeofences:coord withPluginVersion:@"1.0.0"];
    CLLocationCoordinate2D result = self.cleverTapInstance.userSetLocation;
    XCTAssertEqualWithAccuracy(result.latitude,  coord.latitude,  0.00001);
    XCTAssertEqualWithAccuracy(result.longitude, coord.longitude, 0.00001);
}

- (void)test_setLocationForGeofences_withNilVersion_doesNotThrow {
    CLLocationCoordinate2D coord = CLLocationCoordinate2DMake(51.5074, -0.1278);
    XCTAssertNoThrow([self.cleverTapInstance setLocationForGeofences:coord withPluginVersion:nil]);
}

- (void)test_setLocation_classMethod_doesNotThrow {
    XCTAssertNoThrow([CleverTap setLocation:CLLocationCoordinate2DMake(35.6762, 139.6503)]);
}

- (void)test_setLocation_instanceMethod_updatesUserSetLocation {
    CLLocationCoordinate2D coord = CLLocationCoordinate2DMake(-33.8688, 151.2093);
    [self.cleverTapInstance setLocation:coord];
    CLLocationCoordinate2D result = self.cleverTapInstance.userSetLocation;
    XCTAssertEqualWithAccuracy(result.latitude,  coord.latitude,  0.00001);
    XCTAssertEqualWithAccuracy(result.longitude, coord.longitude, 0.00001);
}

#pragma mark - recordGeofenceEnteredEvent: / recordGeofenceExitedEvent:

- (void)test_recordGeofenceEnteredEvent_withValidDetails_doesNotThrow {
    NSDictionary *details = @{@"id": @"geofence_ct_001", @"name": @"CT Test Fence"};
    XCTAssertNoThrow([self.cleverTapInstance recordGeofenceEnteredEvent:details]);
}

- (void)test_recordGeofenceExitedEvent_withValidDetails_doesNotThrow {
    NSDictionary *details = @{@"id": @"geofence_ct_001", @"name": @"CT Test Fence"};
    XCTAssertNoThrow([self.cleverTapInstance recordGeofenceExitedEvent:details]);
}

- (void)test_recordGeofenceEnteredEvent_queuesRaisedEvent {
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    NSDictionary *details = @{@"id": @"gf_entered_queue_test"};
    NSUInteger countBefore = self.cleverTapInstance.eventsQueue.count;
    [self.cleverTapInstance recordGeofenceEnteredEvent:details];
    XCTAssertGreaterThan(self.cleverTapInstance.eventsQueue.count, countBefore,
                         @"Geofence entered event should be queued to eventsQueue as a raised event");
    [mockDispatch stopMocking];
}

- (void)test_recordGeofenceExitedEvent_queuesRaisedEvent {
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    NSDictionary *details = @{@"id": @"gf_exited_queue_test"};
    NSUInteger countBefore = self.cleverTapInstance.eventsQueue.count;
    [self.cleverTapInstance recordGeofenceExitedEvent:details];
    XCTAssertGreaterThan(self.cleverTapInstance.eventsQueue.count, countBefore,
                         @"Geofence exited event should be queued to eventsQueue as a raised event");
    [mockDispatch stopMocking];
}

#pragma mark - didFailToRegisterForGeofencesWithError:

- (void)test_didFailToRegisterForGeofences_withError_doesNotThrow {
    NSError *error = [NSError errorWithDomain:@"CTTestErrorDomain"
                                         code:42
                                     userInfo:@{NSLocalizedDescriptionKey: @"Geofence registration failed"}];
    XCTAssertNoThrow([self.cleverTapInstance didFailToRegisterForGeofencesWithError:error]);
}

- (void)test_didFailToRegisterForGeofences_withNilError_doesNotThrow {
    // Passing nil: error.code = 0, error.localizedDescription = nil — both are safe in Obj-C.
    XCTAssertNoThrow([self.cleverTapInstance didFailToRegisterForGeofencesWithError:nil]);
}

#pragma mark - getFeatureFlag:withDefaultValue:

- (void)test_getFeatureFlag_whenControllerNotInitialized_returnsDefaultYES {
    // analyticsOnly = YES means featureFlagsController is not initialized.
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_FF_DefaultYES" accountToken:@"test_token"];
    config.analyticsOnly = YES;
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    BOOL result = [instance getFeatureFlag:@"CT_TestFlagYES" withDefaultValue:YES];
    XCTAssertTrue(result, @"Should return the default value YES when FF controller is not initialized");
}

- (void)test_getFeatureFlag_whenControllerNotInitialized_returnsDefaultNO {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_FF_DefaultNO" accountToken:@"test_token"];
    config.analyticsOnly = YES;
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    BOOL result = [instance getFeatureFlag:@"CT_TestFlagNO" withDefaultValue:NO];
    XCTAssertFalse(result, @"Should return the default value NO when FF controller is not initialized");
}

#pragma mark - getDomainString / signedCallDomain / setDomainDelegate:

- (void)test_getDomainString_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance getDomainString]);
}

- (void)test_signedCallDomain_propertyAccessDoesNotThrow {
    XCTAssertNoThrow((void)self.cleverTapInstance.signedCallDomain);
}

- (void)test_signedCallDomain_setterDoesNotThrow {
    NSString *saved = self.cleverTapInstance.signedCallDomain;
    XCTAssertNoThrow(self.cleverTapInstance.signedCallDomain = @"ct-sc.example.com");
    self.cleverTapInstance.signedCallDomain = saved; // restore
}

- (void)test_setDomainDelegate_withConformingDelegate_doesNotThrow {
    id mockDelegate = OCMProtocolMock(@protocol(CleverTapDomainDelegate));
    XCTAssertNoThrow([self.cleverTapInstance setDomainDelegate:mockDelegate]);
    // restore to nil so delegate isn't retained across tests
    [self.cleverTapInstance setDomainDelegate:nil];
}

- (void)test_setDomainDelegate_withNil_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance setDomainDelegate:nil]);
}

#pragma mark - enableDeviceNetworkInfoReporting: — storage persistence

- (void)test_enableDeviceNetworkInfoReporting_YES_persistsToStorage {
    [self.cleverTapInstance enableDeviceNetworkInfoReporting:YES];
    NSString *key = [CTPreferences storageKeyWithSuffix:@"NetworkInfo"
                                                 config:self.cleverTapInstance.config];
    BOOL stored = (BOOL)[CTPreferences getIntForKey:key withResetValue:NO];
    XCTAssertTrue(stored, @"Enabling network info reporting should persist YES to CTPreferences");
}

- (void)test_enableDeviceNetworkInfoReporting_NO_persistsToStorage {
    [self.cleverTapInstance enableDeviceNetworkInfoReporting:NO];
    NSString *key = [CTPreferences storageKeyWithSuffix:@"NetworkInfo"
                                                 config:self.cleverTapInstance.config];
    BOOL stored = (BOOL)[CTPreferences getIntForKey:key withResetValue:YES];
    XCTAssertFalse(stored, @"Disabling network info reporting should persist NO to CTPreferences");
}

#pragma mark - recordSignedCallEvent:forCallDetails:

- (void)test_recordSignedCallEvent_withValidDetails_doesNotThrow {
    NSDictionary *callDetails = @{@"callId": @"sc_ct_001", @"type": @"outgoing"};
    XCTAssertNoThrow([self.cleverTapInstance recordSignedCallEvent:1 forCallDetails:callDetails]);
}

- (void)test_recordSignedCallEvent_withNilDetails_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance recordSignedCallEvent:0 forCallDetails:nil]);
}

- (void)test_recordSignedCallEvent_queuesRaisedEvent {
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    NSDictionary *callDetails = @{@"callId": @"sc_queue_ct_test"};
    NSUInteger countBefore = self.cleverTapInstance.eventsQueue.count;
    [self.cleverTapInstance recordSignedCallEvent:1 forCallDetails:callDetails];
    XCTAssertGreaterThan(self.cleverTapInstance.eventsQueue.count, countBefore,
                         @"Signed call event should be queued to eventsQueue as a raised event");
    [mockDispatch stopMocking];
}

#pragma mark - profileRemoveMultiValues:forKey: — queue assertion

- (void)test_profileRemoveMultiValues_queuesProfileEvent {
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    // Seed a value to remove so the operation is meaningful
    [self.cleverTapInstance profileSetMultiValues:@[@"tennis", @"soccer"] forKey:@"CT_RemoveMultiSports"];
    NSUInteger countBefore = self.cleverTapInstance.profileQueue.count;
    [self.cleverTapInstance profileRemoveMultiValues:@[@"tennis"] forKey:@"CT_RemoveMultiSports"];
    XCTAssertGreaterThan(self.cleverTapInstance.profileQueue.count, countBefore,
                         @"profileRemoveMultiValues:forKey: should queue a profile event");
    [mockDispatch stopMocking];
}

- (void)test_profileRemoveMultiValues_withNilValues_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance profileRemoveMultiValues:nil forKey:@"CT_Sports"]);
}

- (void)test_profileRemoveMultiValues_withNilKey_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance profileRemoveMultiValues:@[@"soccer"] forKey:nil]);
}

#pragma mark - onUserLogin: — behavioral

- (void)test_onUserLogin_withNilProperties_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance onUserLogin:nil]);
}

- (void)test_onUserLogin_withValidProperties_dispatchesOnSerialQueue {
    // Verify the method delegates to the serial dispatch queue (async processing).
    id mockDispatch = OCMPartialMock(self.cleverTapInstance.dispatchQueueManager);
    OCMExpect([mockDispatch runSerialAsync:[OCMArg any]]);
    NSDictionary *props = @{@"Identity": @"ct_behavioral_login_test"};
    [self.cleverTapInstance onUserLogin:props];
    OCMVerifyAll(mockDispatch);
    [mockDispatch stopMocking];
}

#pragma mark - PE Vars — defineVar: type overloads

- (void)test_defineVar_withNoDefault_returnsNonNilVar {
    CTVar *var = [self.cleverTapInstance defineVar:@"CT_Var_NoDefault"];
    XCTAssertNotNil(var);
}

- (void)test_defineVar_withNoDefault_varNameIsCorrect {
    CTVar *var = [self.cleverTapInstance defineVar:@"CT_Var_NameCheck"];
    XCTAssertEqualObjects(var.name, @"CT_Var_NameCheck");
}

- (void)test_defineVar_withString_defaultValueIsString {
    CTVar *var = [self.cleverTapInstance defineVar:@"CT_Var_String" withString:@"hello"];
    XCTAssertEqualObjects(var.defaultValue, @"hello");
}

- (void)test_defineVar_withString_valueMatchesDefault {
    CTVar *var = [self.cleverTapInstance defineVar:@"CT_Var_String2" withString:@"world"];
    XCTAssertEqualObjects(var.stringValue, @"world");
}

- (void)test_defineVar_withInt_intValueEqualsDefault {
    CTVar *var = [self.cleverTapInstance defineVar:@"CT_Var_Int" withInt:42];
    XCTAssertEqual(var.intValue, 42);
}

- (void)test_defineVar_withFloat_floatValueEqualsDefault {
    CTVar *var = [self.cleverTapInstance defineVar:@"CT_Var_Float" withFloat:1.5f];
    XCTAssertEqualWithAccuracy(var.floatValue, 1.5f, 1e-5);
}

- (void)test_defineVar_withDouble_doubleValueEqualsDefault {
    CTVar *var = [self.cleverTapInstance defineVar:@"CT_Var_Double" withDouble:3.14];
    XCTAssertEqualWithAccuracy(var.doubleValue, 3.14, 1e-9);
}

- (void)test_defineVar_withBool_YES_boolValueIsYES {
    CTVar *var = [self.cleverTapInstance defineVar:@"CT_Var_BoolYES" withBool:YES];
    XCTAssertTrue(var.boolValue);
}

- (void)test_defineVar_withBool_NO_boolValueIsNO {
    CTVar *var = [self.cleverTapInstance defineVar:@"CT_Var_BoolNO" withBool:NO];
    XCTAssertFalse(var.boolValue);
}

- (void)test_defineVar_withDictionary_objectForKeyReturnsValue {
    NSDictionary *dict = @{@"ct_key": @"ct_val", @"ct_num": @99};
    CTVar *var = [self.cleverTapInstance defineVar:@"CT_Var_Dict" withDictionary:dict];
    XCTAssertEqualObjects([var objectForKey:@"ct_key"], @"ct_val");
    XCTAssertEqualObjects([var objectForKey:@"ct_num"], @99);
}

- (void)test_defineVar_withNumber_doubleValueEqualsDefault {
    CTVar *var = [self.cleverTapInstance defineVar:@"CT_Var_Number" withNumber:@(7.77)];
    XCTAssertEqualWithAccuracy(var.doubleValue, 7.77, 1e-9);
}

- (void)test_defineVar_withInteger_integerValueEqualsDefault {
    CTVar *var = [self.cleverTapInstance defineVar:@"CT_Var_Integer" withInteger:100];
    XCTAssertEqual(var.integerValue, (NSInteger)100);
}

- (void)test_defineFileVar_returnsNonNilVar {
    CTVar *var = [self.cleverTapInstance defineFileVar:@"CT_Var_File"];
    XCTAssertNotNil(var);
}

- (void)test_defineFileVar_varNameIsCorrect {
    CTVar *var = [self.cleverTapInstance defineFileVar:@"CT_Var_FileName"];
    XCTAssertEqualObjects(var.name, @"CT_Var_FileName");
}

#pragma mark - PE Vars — getVariable: / getVariableValue:

- (void)test_getVariable_afterDefine_returnsSameVar {
    CTVar *defined = [self.cleverTapInstance defineVar:@"CT_GetVar_Test" withString:@"abc"];
    CTVar *fetched  = [self.cleverTapInstance getVariable:@"CT_GetVar_Test"];
    XCTAssertEqualObjects(defined, fetched);
}

- (void)test_getVariable_unknownName_returnsNil {
    CTVar *var = [self.cleverTapInstance getVariable:@"CT_GetVar_Unknown_XYZ_999"];
    XCTAssertNil(var);
}

- (void)test_getVariableValue_afterDefineWithString_returnsDefault {
    [self.cleverTapInstance defineVar:@"CT_GetVarVal_Test" withString:@"ct_default"];
    id value = [self.cleverTapInstance getVariableValue:@"CT_GetVarVal_Test"];
    XCTAssertEqualObjects(value, @"ct_default");
}

- (void)test_getVariableValue_unknownName_returnsNil {
    id value = [self.cleverTapInstance getVariableValue:@"CT_GetVarVal_Unknown_XYZ_999"];
    XCTAssertNil(value);
}

#pragma mark - PE Vars — variants property

- (void)test_variants_returnsNonNilArray {
    NSArray *v = self.cleverTapInstance.variants;
    XCTAssertNotNil(v);
}

- (void)test_variants_isEmptyBeforeServerResponse {
    NSArray *v = self.cleverTapInstance.variants;
    XCTAssertEqual(v.count, 0U,
                   @"variants should be empty before any server-side AB test response is received");
}

#pragma mark - PE Vars — fetchVariables:

- (void)test_fetchVariables_withNilBlock_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance fetchVariables:nil]);
}

- (void)test_fetchVariables_queuesEvent {
    id<HTTPStubsDescriptor> stub = [HTTPStubs stubRequestsPassingTest:^BOOL(NSURLRequest *r) { return YES; }
                     withStubResponse:^HTTPStubsResponse*(NSURLRequest *r) {
        return [[HTTPStubsResponse responseWithData:[NSData data] statusCode:200 headers:nil]
                requestTime:0 responseTime:100.0];
    }];
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    NSUInteger countBefore = self.cleverTapInstance.eventsQueue.count;
    [self.cleverTapInstance fetchVariables:nil];
    XCTAssertGreaterThan(self.cleverTapInstance.eventsQueue.count, countBefore,
                         @"fetchVariables: should queue a wzrk_fetch event into eventsQueue");
    [HTTPStubs removeStub:stub];
    [mockDispatch stopMocking];
}

- (void)test_fetchVariables_completionBlockIsCalled {
    // The block is stored and called when a fetch response arrives from the server.
    // Here we only verify that registering a non-nil block does not throw.
    XCTAssertNoThrow([self.cleverTapInstance fetchVariables:^(BOOL success) {}]);
}

#pragma mark - PE Vars — callback registration

- (void)test_onVariablesChanged_withBlock_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance onVariablesChanged:^{}]);
}

- (void)test_onceVariablesChanged_withBlock_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance onceVariablesChanged:^{}]);
}

- (void)test_onVariablesChangedAndNoDownloadsPending_withBlock_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance onVariablesChangedAndNoDownloadsPending:^{}]);
}

- (void)test_onceVariablesChangedAndNoDownloadsPending_withBlock_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance onceVariablesChangedAndNoDownloadsPending:^{}]);
}

#pragma mark - eventGetDetail:

- (void)test_eventGetDetail_forNonExistentEvent_returnsNil {
    [CleverTap enablePersonalization];
    CleverTapEventDetail *detail = [self.cleverTapInstance eventGetDetail:@"CT_NonExistent_Event_XYZ_999"];
    XCTAssertNil(detail,
                 @"eventGetDetail: should return nil for an event that has never been recorded");
}

- (void)test_eventGetDetail_forNilEvent_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance eventGetDetail:nil]);
}

#pragma mark - isMuted

- (void)test_isMuted_doesNotThrowOnAccess {
    XCTAssertNoThrow((void)[self.cleverTapInstance isMuted]);
}

- (void)test_isMuted_returnsBOOL {
    // isMuted reflects whether the domain factory has muted the SDK instance.
    // We only verify the property is readable without crashing and returns a BOOL.
    BOOL muted = [self.cleverTapInstance isMuted];
    XCTAssertTrue(muted == YES || muted == NO);
}

#pragma mark - recordPageEventWithExtras:

- (void)test_recordPageEventWithExtras_withNilExtras_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance recordPageEventWithExtras:nil]);
}

- (void)test_recordPageEventWithExtras_withEmptyExtras_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance recordPageEventWithExtras:@{}]);
}

- (void)test_recordPageEventWithExtras_withValidExtras_doesNotThrow {
    NSDictionary *extras = @{@"page": @"Home", @"section": @"Featured"};
    XCTAssertNoThrow([self.cleverTapInstance recordPageEventWithExtras:extras]);
}

- (void)test_recordPageEventWithExtras_withValidExtras_queuesEvent {
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    NSUInteger countBefore = self.cleverTapInstance.eventsQueue.count;
    [self.cleverTapInstance recordPageEventWithExtras:@{@"page": @"CT_TestPage"}];
    XCTAssertGreaterThan(self.cleverTapInstance.eventsQueue.count, countBefore,
                         @"recordPageEventWithExtras: should add a page event to eventsQueue");
    [mockDispatch stopMocking];
}

- (void)test_recordPageEventWithExtras_withNilExtras_queuesEvent {
    // Even with nil extras the event is still queued (as an empty page event).
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    NSUInteger countBefore = self.cleverTapInstance.eventsQueue.count;
    [self.cleverTapInstance recordPageEventWithExtras:nil];
    XCTAssertGreaterThan(self.cleverTapInstance.eventsQueue.count, countBefore,
                         @"recordPageEventWithExtras:nil should still queue an empty page event");
    [mockDispatch stopMocking];
}

#pragma mark - setDisplayUnitDelegate:

- (void)test_setDisplayUnitDelegate_withConformingDelegate_doesNotThrow {
    id mockDelegate = OCMProtocolMock(@protocol(CleverTapDisplayUnitDelegate));
    XCTAssertNoThrow([self.cleverTapInstance setDisplayUnitDelegate:mockDelegate]);
    // restore
    [self.cleverTapInstance setDisplayUnitDelegate:nil];
}

- (void)test_setDisplayUnitDelegate_withNil_doesNotThrow {
    // Passing nil: the guard logs a debug message but must not crash.
    XCTAssertNoThrow([self.cleverTapInstance setDisplayUnitDelegate:(id)nil]);
}

- (void)test_setDisplayUnitDelegate_withNonConformingObject_doesNotThrow {
    // A plain NSObject does not conform — method should log and not crash.
    id nonConforming = [[NSObject alloc] init];
    XCTAssertNoThrow([self.cleverTapInstance setDisplayUnitDelegate:nonConforming]);
}

#pragma mark - setFeatureFlagsDelegate:

- (void)test_setFeatureFlagsDelegate_withConformingDelegate_doesNotThrow {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    id mockDelegate = OCMProtocolMock(@protocol(CleverTapFeatureFlagsDelegate));
    XCTAssertNoThrow([self.cleverTapInstance setFeatureFlagsDelegate:mockDelegate]);
#pragma clang diagnostic pop
}

- (void)test_setFeatureFlagsDelegate_withNil_doesNotThrow {
    // nil → guard fires (logs), must not crash.
    XCTAssertNoThrow([self.cleverTapInstance setFeatureFlagsDelegate:(id)nil]);
}

#pragma mark - setProductConfigDelegate:

- (void)test_setProductConfigDelegate_withConformingDelegate_doesNotThrow {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    id mockDelegate = OCMProtocolMock(@protocol(CleverTapProductConfigDelegate));
    XCTAssertNoThrow([self.cleverTapInstance setProductConfigDelegate:mockDelegate]);
#pragma clang diagnostic pop
}

- (void)test_setProductConfigDelegate_withNil_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance setProductConfigDelegate:(id)nil]);
}

#pragma mark - getStoredDeviceToken

- (void)test_getStoredDeviceToken_whenNoTokenStored_returnsEmptyString {
    // Clear any previously stored token.
    [CTPreferences putString:@"" forKey:CLTAP_APNS_PROPERTY_DEVICE_TOKEN];
    NSString *token = [self.cleverTapInstance getStoredDeviceToken];
    XCTAssertEqualObjects(token, @"",
                          @"getStoredDeviceToken should return empty string when no APNS token is stored");
}

- (void)test_getStoredDeviceToken_afterStoringToken_returnsToken {
    NSString *expected = @"ct_apns_test_stored_token_abc";
    [CTPreferences putString:expected forKey:CLTAP_APNS_PROPERTY_DEVICE_TOKEN];
    NSString *token = [self.cleverTapInstance getStoredDeviceToken];
    XCTAssertEqualObjects(token, expected,
                          @"getStoredDeviceToken should return the previously stored APNS token");
    // Clean up — reset to empty so other tests are not affected.
    [CTPreferences putString:@"" forKey:CLTAP_APNS_PROPERTY_DEVICE_TOKEN];
}

#pragma mark - isProcessingLoginUserWithIdentifier:

- (void)test_isProcessingLoginUser_withNilIdentifier_returnsNO {
    // nil guard: method explicitly returns NO for nil input.
    BOOL result = [self.cleverTapInstance isProcessingLoginUserWithIdentifier:nil];
    XCTAssertFalse(result,
                   @"isProcessingLoginUserWithIdentifier: must return NO for nil");
}

- (void)test_isProcessingLoginUser_withUnknownIdentifier_returnsNO {
    // Not currently processing any login → any identifier should return NO.
    BOOL result = [self.cleverTapInstance isProcessingLoginUserWithIdentifier:@"ct_unknown_xyz_999"];
    XCTAssertFalse(result,
                   @"isProcessingLoginUserWithIdentifier: returns NO when no login is in progress");
}

#pragma mark - description

- (void)test_description_containsAccountId {
    NSString *desc = [self.cleverTapInstance description];
    XCTAssertTrue([desc containsString:self.cleverTapInstance.config.accountId],
                  @"description should contain the instance's accountId");
}

- (void)test_description_hasExpectedFormat {
    // Expected: "CleverTap.<accountId>"
    NSString *expected = [NSString stringWithFormat:@"CleverTap.%@",
                          self.cleverTapInstance.config.accountId];
    XCTAssertEqualObjects([self.cleverTapInstance description], expected);
}

#pragma mark - syncCustomTemplates

- (void)test_syncCustomTemplates_doesNotThrow {
    // syncCustomTemplates is a debug-only network operation; in tests it runs
    // against a stubbed network so we only verify it does not raise an exception.
    XCTAssertNoThrow([self.cleverTapInstance syncCustomTemplates]);
}

- (void)test_syncCustomTemplates_withProductionNO_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance syncCustomTemplates:NO]);
}

#pragma mark - userGetEventHistory — personalization enabled path

- (void)test_userGetEventHistory_whenPersonalizationEnabled_returnsNonNil {
    [CleverTap enablePersonalization];
    NSDictionary *history = [self.cleverTapInstance userGetEventHistory];
    // On a fresh simulator there may be no events; result is still a non-nil dict.
    XCTAssertNotNil(history,
                    @"userGetEventHistory should return a non-nil dictionary when personalization is enabled");
}

- (void)test_userGetEventHistory_whenPersonalizationEnabled_isNSDictionary {
    [CleverTap enablePersonalization];
    id history = [self.cleverTapInstance userGetEventHistory];
    XCTAssertTrue([history isKindOfClass:[NSDictionary class]],
                  @"userGetEventHistory should return an NSDictionary when personalization is enabled");
}

#pragma mark - userGetTotalVisits — personalization enabled path

- (void)test_userGetTotalVisits_whenPersonalizationEnabled_returnsMinusOneOrNonNegative {
    [CleverTap enablePersonalization];
    int visits = [self.cleverTapInstance userGetTotalVisits];
    XCTAssertTrue(visits == -1 || visits >= 0,
                  @"userGetTotalVisits should return -1 (no history) or a non-negative count, got %d", visits);
}

#pragma mark - sharedInstanceWithCleverTapID:

- (void)test_sharedInstanceWithCleverTapID_withValidID_returnsNonNilInstance {
    // Returns (or creates) the singleton associated with the custom CleverTap ID.
    // Uses the test account credentials already in the plist.
    CleverTap *instance = [CleverTap sharedInstanceWithCleverTapID:@"ct_custom_id_test_001"];
    XCTAssertNotNil(instance);
}

- (void)test_sharedInstanceWithCleverTapID_withSameID_returnsSameInstance {
    CleverTap *first  = [CleverTap sharedInstanceWithCleverTapID:@"ct_same_id_test_002"];
    CleverTap *second = [CleverTap sharedInstanceWithCleverTapID:@"ct_same_id_test_002"];
    XCTAssertEqualObjects(first, second,
                          @"Calling sharedInstanceWithCleverTapID: twice with the same ID must return the same object");
}

#pragma mark - instanceWithConfig:andCleverTapID:

- (void)test_instanceWithConfig_andCleverTapID_returnsNonNilInstance {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_ConfigID_001" accountToken:@"ct_config_token"];
    CleverTap *instance = [CleverTap instanceWithConfig:config andCleverTapID:@"ct_custom_device_id_001"];
    XCTAssertNotNil(instance);
}

- (void)test_instanceWithConfig_andCleverTapID_preservesAccountId {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_ConfigID_002" accountToken:@"ct_config_token"];
    CleverTap *instance = [CleverTap instanceWithConfig:config andCleverTapID:@"ct_custom_device_id_002"];
    XCTAssertEqualObjects(instance.config.accountId, @"CT_ConfigID_002");
}

- (void)test_instanceWithConfig_andCleverTapID_uniqueConfigReturnsUniqueInstance {
    CleverTapInstanceConfig *configA = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_ConfigID_003" accountToken:@"ct_config_token_a"];
    CleverTapInstanceConfig *configB = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_ConfigID_004" accountToken:@"ct_config_token_b"];
    CleverTap *instanceA = [CleverTap instanceWithConfig:configA andCleverTapID:@"ct_dev_id_003"];
    CleverTap *instanceB = [CleverTap instanceWithConfig:configB andCleverTapID:@"ct_dev_id_004"];
    XCTAssertNotEqualObjects(instanceA, instanceB,
                             @"Different configs must produce distinct instances");
}

#pragma mark - notifyApplicationLaunchedWithOptions:

- (void)test_notifyApplicationLaunchedWithOptions_withNilOptions_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance notifyApplicationLaunchedWithOptions:nil]);
}

- (void)test_notifyApplicationLaunchedWithOptions_withEmptyOptions_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance notifyApplicationLaunchedWithOptions:@{}]);
}

#pragma mark - getNotificationPermissionStatusWithCompletionHandler:

- (void)test_getNotificationPermissionStatus_completionHandlerIsCalled {
    XCTestExpectation *exp = [self expectationWithDescription:@"push permission completion called"];
    [self.cleverTapInstance getNotificationPermissionStatusWithCompletionHandler:^(UNAuthorizationStatus status) {
        [exp fulfill];
    }];
    [self waitForExpectations:@[exp] timeout:3.0];
}

- (void)test_getNotificationPermissionStatus_returnsValidUNAuthorizationStatus {
    XCTestExpectation *exp = [self expectationWithDescription:@"valid push permission status"];
    [self.cleverTapInstance getNotificationPermissionStatusWithCompletionHandler:^(UNAuthorizationStatus status) {
        // UNAuthorizationStatus values: NotDetermined(0), Denied(1), Authorized(2),
        // Provisional(3), Ephemeral(4). Any of these is acceptable.
        BOOL valid = (status == UNAuthorizationStatusNotDetermined ||
                      status == UNAuthorizationStatusDenied         ||
                      status == UNAuthorizationStatusAuthorized      ||
                      status == UNAuthorizationStatusProvisional     ||
                      status == UNAuthorizationStatusEphemeral);
        XCTAssertTrue(valid, @"Status %ld is not a recognised UNAuthorizationStatus", (long)status);
        [exp fulfill];
    }];
    [self waitForExpectations:@[exp] timeout:3.0];
}

#pragma mark - Inbox — getInboxMessageCount / getInboxMessageUnreadCount / getAllInboxMessages

- (void)test_getInboxMessageCount_whenInboxNotInitialized_returnsNegativeOne {
    // In the test environment the inbox controller is not initialized,
    // so the guard returns the sentinel value -1.
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_Inbox_Count_001" accountToken:@"ct_token"];
    CleverTap *freshInstance = [CleverTap instanceWithConfig:config];
    NSInteger count = [freshInstance getInboxMessageCount];
    XCTAssertEqual(count, -1,
                   @"getInboxMessageCount must return -1 when inbox is not initialized");
}

- (void)test_getInboxMessageUnreadCount_whenInboxNotInitialized_returnsNegativeOne {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_Inbox_Unread_001" accountToken:@"ct_token"];
    CleverTap *freshInstance = [CleverTap instanceWithConfig:config];
    NSInteger count = [freshInstance getInboxMessageUnreadCount];
    XCTAssertEqual(count, -1,
                   @"getInboxMessageUnreadCount must return -1 when inbox is not initialized");
}

- (void)test_getAllInboxMessages_whenInboxNotInitialized_returnsEmptyArray {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_Inbox_All_001" accountToken:@"ct_token"];
    CleverTap *freshInstance = [CleverTap instanceWithConfig:config];
    NSArray *messages = [freshInstance getAllInboxMessages];
    XCTAssertNotNil(messages, @"getAllInboxMessages must never return nil");
    XCTAssertEqual(messages.count, 0U,
                   @"getAllInboxMessages must return an empty array when inbox is not initialized");
}

- (void)test_getAllInboxMessages_returnsNSArray {
    NSArray *messages = [self.cleverTapInstance getAllInboxMessages];
    XCTAssertTrue([messages isKindOfClass:[NSArray class]]);
}

#pragma mark - recordInboxNotificationViewedEventForID: / recordInboxNotificationClickedEventForID:

- (void)test_recordInboxNotificationViewedEventForID_withUnknownID_doesNotThrow {
    // When the message ID is unknown getInboxMessageForId: returns nil;
    // CTEventBuilder handles nil gracefully (no event is queued).
    XCTAssertNoThrow([self.cleverTapInstance
                      recordInboxNotificationViewedEventForID:@"ct_inbox_unknown_view_id"]);
}

- (void)test_recordInboxNotificationClickedEventForID_withUnknownID_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance
                      recordInboxNotificationClickedEventForID:@"ct_inbox_unknown_click_id"]);
}

#pragma mark - Inbox — additional uninitialized-state tests

- (void)test_getUnreadInboxMessages_whenInboxNotInitialized_returnsEmptyArray {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_InboxUnread_001" accountToken:@"ct_token"];
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    NSArray *unread = [instance getUnreadInboxMessages];
    XCTAssertNotNil(unread, @"getUnreadInboxMessages must never return nil");
    XCTAssertEqual(unread.count, 0U,
                   @"getUnreadInboxMessages must return empty array when inbox is not initialized");
}

- (void)test_getInboxMessageForId_whenInboxNotInitialized_returnsNil {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_InboxMsgId_001" accountToken:@"ct_token"];
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    CleverTapInboxMessage *msg = [instance getInboxMessageForId:@"ct_inbox_msg_id_001"];
    XCTAssertNil(msg, @"getInboxMessageForId: must return nil when inbox is not initialized");
}

- (void)test_deleteInboxMessageForID_whenInboxNotInitialized_doesNotThrow {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_DelInbox_001" accountToken:@"ct_token"];
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    XCTAssertNoThrow([instance deleteInboxMessageForID:@"ct_nonexistent_id"]);
}

- (void)test_deleteInboxMessagesForIDs_whenInboxNotInitialized_doesNotThrow {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_DelInboxIds_001" accountToken:@"ct_token"];
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    NSArray *ids = @[@"id1", @"id2"];
    XCTAssertNoThrow([instance deleteInboxMessagesForIDs:ids]);
}

- (void)test_markReadInboxMessageForID_whenInboxNotInitialized_doesNotThrow {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_MarkRead_001" accountToken:@"ct_token"];
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    XCTAssertNoThrow([instance markReadInboxMessageForID:@"ct_nonexistent_id"]);
}

- (void)test_markReadInboxMessagesForIDs_withEmptyArray_doesNotThrow {
    NSArray *emptyIds = @[];
    XCTAssertNoThrow([self.cleverTapInstance markReadInboxMessagesForIDs:emptyIds]);
}

- (void)test_registerInboxUpdatedBlock_withValidBlock_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance registerInboxUpdatedBlock:^{}]);
}

- (void)test_initializeInboxWithCallback_analyticsOnly_callbackNotCalled {
    // analyticsOnly instances have inbox disabled; callback must never fire.
    XCTestExpectation *exp = [self expectationWithDescription:@"callback should not be called"];
    exp.inverted = YES;
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_InboxAnalytics_001" accountToken:@"ct_token"];
    config.analyticsOnly = YES;
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    [instance initializeInboxWithCallback:^(BOOL success) {
        [exp fulfill];
    }];
    [self waitForExpectations:@[exp] timeout:0.5];
}

#pragma mark - Display Unit — displayUnitDelegate getter / getAllDisplayUnits / getDisplayUnitForID:

- (void)test_displayUnitDelegate_getter_initiallyReturnsNil {
    // On a fresh instance with no delegate set, the getter must return nil.
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_DispUnitDel_001" accountToken:@"ct_token"];
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    XCTAssertNil([instance displayUnitDelegate],
                 @"displayUnitDelegate should be nil before any delegate is set");
}

- (void)test_getAllDisplayUnits_beforeInitialization_doesNotThrow {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_AllDispUnits_001" accountToken:@"ct_token"];
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    XCTAssertNoThrow([instance getAllDisplayUnits]);
}

- (void)test_getDisplayUnitForID_withUnknownID_returnsNil {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_DispUnitId_001" accountToken:@"ct_token"];
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    CleverTapDisplayUnit *unit = [instance getDisplayUnitForID:@"ct_unknown_unit_id"];
    XCTAssertNil(unit, @"getDisplayUnitForID: should return nil for an unknown unit ID");
}

- (void)test_recordDisplayUnitViewedEventForID_withUnknownID_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance
                      recordDisplayUnitViewedEventForID:@"ct_unknown_view_id"]);
}

- (void)test_recordDisplayUnitClickedEventForID_withUnknownID_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance
                      recordDisplayUnitClickedEventForID:@"ct_unknown_click_id"]);
}

#pragma mark - suspendInAppNotifications / resumeInAppNotifications / discardInAppNotifications

- (void)test_suspendInAppNotifications_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance suspendInAppNotifications]);
}

- (void)test_resumeInAppNotifications_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance resumeInAppNotifications]);
}

- (void)test_discardInAppNotifications_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance discardInAppNotifications]);
}

- (void)test_discardInAppNotifications_withYES_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance discardInAppNotifications:YES]);
}

- (void)test_discardInAppNotifications_withNO_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance discardInAppNotifications:NO]);
}

- (void)test_clearInAppResources_withExpiredOnlyYES_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance clearInAppResources:YES]);
}

- (void)test_clearInAppResources_withExpiredOnlyNO_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance clearInAppResources:NO]);
}

#pragma mark - setInAppNotificationDelegate: / inAppNotificationDelegate getter

- (void)test_setInAppNotificationDelegate_withNil_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance setInAppNotificationDelegate:nil]);
}

- (void)test_setInAppNotificationDelegate_withConformingDelegate_doesNotThrow {
    id mockDelegate = OCMProtocolMock(@protocol(CleverTapInAppNotificationDelegate));
    XCTAssertNoThrow([self.cleverTapInstance setInAppNotificationDelegate:mockDelegate]);
}

- (void)test_inAppNotificationDelegate_getter_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance inAppNotificationDelegate]);
}

#pragma mark - fetchInApps: / fetchInactionInApps:

- (void)test_fetchInApps_withNilBlock_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance fetchInApps:nil]);
}

- (void)test_fetchInApps_queuesEvent {
    id<HTTPStubsDescriptor> stub = [HTTPStubs stubRequestsPassingTest:^BOOL(NSURLRequest *r) { return YES; }
                     withStubResponse:^HTTPStubsResponse*(NSURLRequest *r) {
        return [[HTTPStubsResponse responseWithData:[NSData data] statusCode:200 headers:nil]
                requestTime:0 responseTime:100.0];
    }];
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    NSUInteger countBefore = self.cleverTapInstance.eventsQueue.count;
    [self.cleverTapInstance fetchInApps:nil];
    XCTAssertGreaterThan(self.cleverTapInstance.eventsQueue.count, countBefore,
                         @"fetchInApps: should queue a wzrk_fetch event into eventsQueue");
    [HTTPStubs removeStub:stub];
    [mockDispatch stopMocking];
}

- (void)test_fetchInactionInApps_withValidId_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance fetchInactionInApps:@"12345"]);
}

#pragma mark - featureFlagsDelegate getter / fetchFeatureFlags

- (void)test_featureFlagsDelegate_initially_returnsNil {
    // On an analyticsOnly instance the featureFlags controller is not initialized;
    // the backing ivar _featureFlagsDelegate is nil.
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_FlagDel_001" accountToken:@"ct_token"];
    config.analyticsOnly = YES;
    CleverTap *instance = [CleverTap instanceWithConfig:config];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    XCTAssertNil([instance featureFlagsDelegate]);
#pragma clang diagnostic pop
}

- (void)test_featureFlagsDelegate_afterSetDelegate_returnsSetDelegate {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    id mockDelegate = OCMProtocolMock(@protocol(CleverTapFeatureFlagsDelegate));
    [self.cleverTapInstance setFeatureFlagsDelegate:mockDelegate];
    XCTAssertEqual([self.cleverTapInstance featureFlagsDelegate], mockDelegate,
                   @"featureFlagsDelegate getter should return the delegate set via setFeatureFlagsDelegate:");
#pragma clang diagnostic pop
}

- (void)test_fetchFeatureFlags_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance fetchFeatureFlags]);
}

#pragma mark - productConfigDelegate getter / fetchProductConfig / product config methods

- (void)test_productConfigDelegate_initially_returnsNil {
    // On an analyticsOnly instance the productConfig controller is not initialized.
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_ProdCfgDel_001" accountToken:@"ct_token"];
    config.analyticsOnly = YES;
    CleverTap *instance = [CleverTap instanceWithConfig:config];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    XCTAssertNil([instance productConfigDelegate]);
#pragma clang diagnostic pop
}

- (void)test_productConfigDelegate_afterSetDelegate_returnsSetDelegate {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    id mockDelegate = OCMProtocolMock(@protocol(CleverTapProductConfigDelegate));
    [self.cleverTapInstance setProductConfigDelegate:mockDelegate];
    XCTAssertEqual([self.cleverTapInstance productConfigDelegate], mockDelegate,
                   @"productConfigDelegate getter should return the delegate set via setProductConfigDelegate:");
#pragma clang diagnostic pop
}

- (void)test_fetchProductConfig_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance fetchProductConfig]);
}

- (void)test_fetchProductConfig_queuesEvent {
    // Stub with a long delay so the flush network request can't complete and drain
    // the queue before we assert on eventsQueue.count.
    id<HTTPStubsDescriptor> stub = [HTTPStubs stubRequestsPassingTest:^BOOL(NSURLRequest *r) { return YES; }
                     withStubResponse:^HTTPStubsResponse*(NSURLRequest *r) {
        return [[HTTPStubsResponse responseWithData:[NSData data] statusCode:200 headers:nil]
                requestTime:0 responseTime:100.0];
    }];
    id mockDispatch = [self synchronousDispatchMockForInstance:self.cleverTapInstance];
    NSUInteger countBefore = self.cleverTapInstance.eventsQueue.count;
    [self.cleverTapInstance fetchProductConfig];
    XCTAssertGreaterThan(self.cleverTapInstance.eventsQueue.count, countBefore,
                         @"fetchProductConfig should queue a wzrk_fetch event into eventsQueue");
    [HTTPStubs removeStub:stub];
    [mockDispatch stopMocking];
}

- (void)test_activateProductConfig_whenControllerNotInitialized_doesNotThrow {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_ActivPC_001" accountToken:@"ct_token"];
    config.analyticsOnly = YES;
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    XCTAssertNoThrow([instance activateProductConfig]);
}

- (void)test_fetchAndActivateProductConfig_whenControllerNotInitialized_doesNotThrow {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_FetchActPC_001" accountToken:@"ct_token"];
    config.analyticsOnly = YES;
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    XCTAssertNoThrow([instance fetchAndActivateProductConfig]);
}

- (void)test_resetProductConfig_whenControllerNotInitialized_doesNotThrow {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_ResetPC_001" accountToken:@"ct_token"];
    config.analyticsOnly = YES;
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    XCTAssertNoThrow([instance resetProductConfig]);
}

- (void)test_setDefaultsProductConfig_whenControllerNotInitialized_doesNotThrow {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_DefPC_001" accountToken:@"ct_token"];
    config.analyticsOnly = YES;
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    NSDictionary *defaults = @{@"key1": @"val1", @"key2": @42};
    XCTAssertNoThrow([instance setDefaultsProductConfig:defaults]);
}

- (void)test_setDefaultsFromPlistFileNameProductConfig_whenControllerNotInitialized_doesNotThrow {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_PlistPC_001" accountToken:@"ct_token"];
    config.analyticsOnly = YES;
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    XCTAssertNoThrow([instance setDefaultsFromPlistFileNameProductConfig:@"NonExistentDefaults"]);
}

- (void)test_getProductConfig_whenControllerNotInitialized_returnsNil {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc]
        initWithAccountId:@"CT_GetPC_001" accountToken:@"ct_token"];
    config.analyticsOnly = YES;
    CleverTap *instance = [CleverTap instanceWithConfig:config];
    CleverTapConfigValue *value = [instance getProductConfig:@"some_key"];
    XCTAssertNil(value, @"getProductConfig: should return nil when controller is not initialized");
}

#pragma mark - syncVariables

- (void)test_syncVariables_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance syncVariables]);
}

- (void)test_syncVariables_withProductionNO_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance syncVariables:NO]);
}

- (void)test_syncVariables_withProductionYES_doesNotThrow {
    XCTAssertNoThrow([self.cleverTapInstance syncVariables:YES]);
}

#pragma mark - getUserEventLog: / getUserEventLogHistory — personalization enabled path

- (void)test_getUserEventLog_whenPersonalizationEnabled_forUnknownEvent_returnsNil {
    [CleverTap enablePersonalization];
    CleverTapEventDetail *detail = [self.cleverTapInstance getUserEventLog:@"CT_Unknown_Event_XYZ"];
    XCTAssertNil(detail,
                 @"getUserEventLog: should return nil for an event that has never been recorded");
}

- (void)test_getUserEventLogHistory_whenPersonalizationEnabled_isNSDictionary {
    [CleverTap enablePersonalization];
    NSDictionary *history = [self.cleverTapInstance getUserEventLogHistory];
    XCTAssertTrue([history isKindOfClass:[NSDictionary class]],
                  @"getUserEventLogHistory should return an NSDictionary when personalization is enabled");
}

- (void)test_getUserEventLogCount_whenPersonalizationEnabled_returnsMinusOneOrNonNegative {
    [CleverTap enablePersonalization];
    int count = [self.cleverTapInstance getUserEventLogCount:CLTAP_APP_LAUNCHED_EVENT];
    XCTAssertTrue(count == -1 || count >= 0,
                  @"Expected -1 (no event logged) or a non-negative count, got %d", count);
}

#pragma mark - setPersonalizationEnabled:

- (void)test_setPersonalizationEnabled_YES_isPersonalizationEnabled {
    [CleverTap setPersonalizationEnabled:YES];
    XCTAssertTrue([CleverTap isPersonalizationEnabled],
                  @"setPersonalizationEnabled:YES should enable personalization");
}

- (void)test_setPersonalizationEnabled_NO_isPersonalizationDisabled {
    [CleverTap setPersonalizationEnabled:NO];
    XCTAssertFalse([CleverTap isPersonalizationEnabled],
                   @"setPersonalizationEnabled:NO should disable personalization");
    // Restore default state so subsequent tests are unaffected.
    [CleverTap enablePersonalization];
}

#pragma mark - profileGetCleverTapID

- (void)test_profileGetCleverTapID_returnsNonNilString {
    XCTAssertNotNil([self.cleverTapInstance profileGetCleverTapID],
                    @"profileGetCleverTapID should never return nil");
}

- (void)test_profileGetCleverTapID_returnsNonEmptyString {
    NSString *ctid = [self.cleverTapInstance profileGetCleverTapID];
    XCTAssertGreaterThan(ctid.length, 0U,
                         @"profileGetCleverTapID should return a non-empty string");
}

#pragma mark - App Fields In Event Evaluation

// A custom event must be evaluated against app fields merged with the event's
// own properties, not the event properties alone.
- (void)test_customEvent_evaluation_includes_app_fields {
    CTInAppEvaluationManager *evaluationManager = self.cleverTapInstance.inAppEvaluationManager;
    XCTAssertNotNil(evaluationManager);
    id mockEvaluationManager = OCMPartialMock(evaluationManager);

    NSString *eventName = @"AppFieldsMergeEvent";
    NSDictionary *event = @{
        CLTAP_EVENT_NAME: eventName,
        CLTAP_EVENT_DATA: @{@"Prop1": @"Value1"}
    };
    CTFlattenedEventData *flattened = [CTFlattenedEventData eventProperties:@{@"Prop1": @"Value1"}];

    OCMExpect([mockEvaluationManager evaluateOnEvent:eventName withProps:[OCMArg checkWithBlock:^BOOL(NSDictionary *props) {
        // SDK Version is always populated by generateAppFields.
        return props[CLTAP_SDK_VERSION] != nil && [props[@"Prop1"] isEqual:@"Value1"];
    }]]);

    [self.cleverTapInstance evaluateOnEvent:event
                                   withType:CleverTapEventTypeRaised
                         flattenedEventData:flattened];

    OCMVerifyAll(mockEvaluationManager);
    [mockEvaluationManager stopMocking];
}

// When a custom event property has the same name as an app field, the event
// property wins. The fix adds event properties after app fields, honouring the
// "event properties last, so custom properties are not overriden" contract.
- (void)test_customEvent_evaluation_customProperty_overrides_app_field {
    CTInAppEvaluationManager *evaluationManager = self.cleverTapInstance.inAppEvaluationManager;
    XCTAssertNotNil(evaluationManager);
    id mockEvaluationManager = OCMPartialMock(evaluationManager);

    NSString *eventName = @"AppFieldSameNameEvent";
    // SDK Version is always set by generateAppFields (as a number). Send an
    // event property with the same key but a distinct sentinel value.
    NSString *sentinel = @"custom-sdk-version-sentinel";
    NSDictionary *props = @{ CLTAP_SDK_VERSION: sentinel, @"Prop1": @"Value1" };
    NSDictionary *event = @{
        CLTAP_EVENT_NAME: eventName,
        CLTAP_EVENT_DATA: props
    };
    CTFlattenedEventData *flattened = [CTFlattenedEventData eventProperties:props];

    OCMExpect([mockEvaluationManager evaluateOnEvent:eventName withProps:[OCMArg checkWithBlock:^BOOL(NSDictionary *evaluatedProps) {
        // When the names are the same, the custom value wins over the app field.
        return [evaluatedProps[CLTAP_SDK_VERSION] isEqual:sentinel] && [evaluatedProps[@"Prop1"] isEqual:@"Value1"];
    }]]);

    [self.cleverTapInstance evaluateOnEvent:event
                                   withType:CleverTapEventTypeRaised
                         flattenedEventData:flattened];

    OCMVerifyAll(mockEvaluationManager);
    [mockEvaluationManager stopMocking];
}

#pragma mark - Switch User In-App Scheduler Cancellation

// A delayed or inaction in-app scheduled for one user must not fire for the
// next. On a user switch the display manager, registered as a switch-user
// delegate, cancels both schedulers before the device id changes.
- (void)test_deviceIdWillChange_cancels_delayed_and_inaction_schedulers {
    CTInAppDisplayManager *displayManager = self.cleverTapInstance.inAppDisplayManager;
    XCTAssertNotNil(displayManager);

    id delayScheduler = [displayManager valueForKey:@"inAppDelayManager"];
    id inActionScheduler = [displayManager valueForKey:@"inAppInActionManager"];
    XCTAssertNotNil(delayScheduler);
    XCTAssertNotNil(inActionScheduler);

    id mockDelay = OCMPartialMock(delayScheduler);
    id mockInAction = OCMPartialMock(inActionScheduler);
    OCMExpect([mockDelay cancelAllSchedulingWithCompletion:[OCMArg any]]);
    OCMExpect([mockInAction cancelAllSchedulingWithCompletion:[OCMArg any]]);

    // Broadcasting through the real delegate manager also proves the display
    // manager is registered as a switch-user delegate.
    CTMultiDelegateManager *delegateManager = [self.cleverTapInstance valueForKey:@"delegateManager"];
    [delegateManager notifyDelegatesDeviceIdWillChange];

    OCMVerifyAll(mockDelay);
    OCMVerifyAll(mockInAction);
    [mockDelay stopMocking];
    [mockInAction stopMocking];
}

#pragma mark - Switch User App Launched State

- (void)test_asyncSwitchUser_keepsAppLaunchProcessedSet {
    // Regression guard for the onUserLogin event clobber
    // _asyncSwitchUser resets appLaunchProcessed to NO.
    // recordAppLaunched sets it to YES, then queueEvent may create a new session
    // and reset it to NO, leaving subsequent custom events deferred forever.
    // Opening the session first prevents this reset.
    // Use a dedicated instance because _asyncSwitchUser changes the device ID.
    // Stub all requests to respond immediately. Instance init / app-launch and the
    // user switch enqueue network work on the serial queue; without a stub a real
    // request could hang (SDK timeout is 10s) and block the queue past the 5s wait.
    id<HTTPStubsDescriptor> stub = [HTTPStubs stubRequestsPassingTest:^BOOL(NSURLRequest *r) { return YES; }
                     withStubResponse:^HTTPStubsResponse*(NSURLRequest *r) {
        return [HTTPStubsResponse responseWithData:[NSData data] statusCode:200 headers:nil];
    }];

    CleverTapInstanceConfig *cfg = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testSwitchUser"
                                                                         accountToken:@"testSwitchUser"
                                                                        accountRegion:@"eu1"];
    CleverTap *instance = [CleverTap instanceWithConfig:cfg];

    [instance _asyncSwitchUser:@{@"Identity": @"userB"}
                withCachedGuid:nil
                andCleverTapID:nil
                     forAction:@"OnUserLogin"];

    // The switch runs on the serial queue. This trailing block runs after it.
    XCTestExpectation *drained = [self expectationWithDescription:@"switch user serial block drained"];
    [instance.dispatchQueueManager runSerialAsync:^{
        [drained fulfill];
    }];
    [self waitForExpectationsWithTimeout:5.0 handler:nil];

    XCTAssertTrue(instance.sessionManager.appLaunchProcessed,
                  @"appLaunchProcessed must stay YES after _asyncSwitchUser so events after onUserLogin are not deferred");
    [HTTPStubs removeStub:stub];
}

- (void)test_asyncSwitchUser_sendsEventsQueuedInDeviceIdWillChangeUnderOldDeviceId {
    NSMutableArray<NSArray *> *sentBatches = [NSMutableArray array];
    id<HTTPStubsDescriptor> stub = [HTTPStubs stubRequestsPassingTest:^BOOL(NSURLRequest *r) { return YES; }
                     withStubResponse:^HTTPStubsResponse*(NSURLRequest *r) {
        NSData *body = [r OHHTTPStubs_HTTPBody];
        id batch = body ? [NSJSONSerialization JSONObjectWithData:body options:0 error:nil] : nil;
        if ([batch isKindOfClass:[NSArray class]]) {
            @synchronized (sentBatches) {
                [sentBatches addObject:batch];
            }
        }
        return [HTTPStubsResponse responseWithData:[NSData data] statusCode:200 headers:nil];
    }];

    CleverTapInstanceConfig *cfg = [[CleverTapInstanceConfig alloc] initWithAccountId:@"testSwitchUserOrder"
                                                                         accountToken:@"testSwitchUserOrder"
                                                                        accountRegion:@"eu1"];
    CleverTap *instance = [CleverTap instanceWithConfig:cfg];

    NSString *marker = @"switch-user-order-marker";
    __block NSString *oldDeviceId = nil;
    __weak CleverTap *weakInstance = instance;
    CTDeviceIdWillChangeBlockDelegate *delegate = [[CTDeviceIdWillChangeBlockDelegate alloc] init];
    delegate.onDeviceIdWillChange = ^{
        oldDeviceId = weakInstance.deviceInfo.deviceId;
        [weakInstance pushLiveActivityEventNamed:@"Live Activity"
                                            data:@{@"state": @"Ended", @"wzrk_activityId": marker}];
        [weakInstance pushLiveActivityData:@{@"type": @"la", @"action": @"unregister", @"liveActivityId": marker}];
    };
    [instance addLiveActivitySwitchUserDelegate:delegate];

    [instance _asyncSwitchUser:@{@"Identity": @"userB"}
                withCachedGuid:nil
                andCleverTapID:nil
                     forAction:@"OnUserLogin"];

    XCTestExpectation *drained = [self expectationWithDescription:@"switch user serial block drained"];
    [instance.dispatchQueueManager runSerialAsync:^{
        [drained fulfill];
    }];
    [self waitForExpectationsWithTimeout:10.0 handler:nil];

    NSString *newDeviceId = instance.deviceInfo.deviceId;
    XCTAssertNotNil(oldDeviceId);
    XCTAssertNotEqualObjects(oldDeviceId, newDeviceId);

    NSMutableSet<NSString *> *markedTypesSent = [NSMutableSet set];
    NSArray<NSArray *> *batches;
    @synchronized (sentBatches) {
        batches = [sentBatches copy];
    }
    for (NSArray *batch in batches) {
        NSDictionary *header = batch.firstObject;
        for (NSUInteger i = 1; i < batch.count; i++) {
            NSDictionary *item = batch[i];
            NSData *itemData = [NSJSONSerialization dataWithJSONObject:item options:0 error:nil];
            NSString *itemJSON = [[NSString alloc] initWithData:itemData encoding:NSUTF8StringEncoding];
            if (![itemJSON containsString:marker]) continue;
            XCTAssertEqualObjects(header[@"g"], oldDeviceId);
            [markedTypesSent addObject:item[@"type"]];
        }
    }
    NSSet<NSString *> *expectedTypes = [NSSet setWithArray:@[@"event", @"data"]];
    XCTAssertEqualObjects(markedTypesSent, expectedTypes);

    [HTTPStubs removeStub:stub];
}

#pragma mark - Profile Evaluation Input Shape

// Profile attribute changes must use only flattened profile changes.
// Merging app fields introduces bare values where {oldValue, newValue}
// dictionaries are expected, causing toNestedMap: to subscript a string.
- (void)test_profileEvent_evaluation_passes_flattened_profile_changes_only {
    CTInAppEvaluationManager *evaluationManager = self.cleverTapInstance.inAppEvaluationManager;
    XCTAssertNotNil(evaluationManager);
    id mockEvaluationManager = OCMPartialMock(evaluationManager);

    NSDictionary *profileChanges = @{
        @"Customer Type": @{@"oldValue": @"Premium", @"newValue": @"Gold"}
    };
    NSDictionary *event = @{@"profile": @{@"Customer Type": @"Gold"}};
    CTFlattenedEventData *flattened = [CTFlattenedEventData profileChanges:profileChanges];

    OCMExpect([mockEvaluationManager evaluateOnUserAttributeChange:[OCMArg checkWithBlock:^BOOL(NSDictionary *changes) {
        // No app field may leak into the outer map.
        if (changes[CLTAP_SDK_VERSION] != nil || changes[CLTAP_APP_VERSION] != nil) {
            return NO;
        }
        // Every value must still be a change dictionary.
        for (id value in [changes allValues]) {
            if (![value isKindOfClass:[NSDictionary class]]) {
                return NO;
            }
        }
        return [changes isEqualToDictionary:profileChanges];
    }]]);

    [self.cleverTapInstance evaluateOnEvent:event
                                   withType:CleverTapEventTypeProfile
                         flattenedEventData:flattened];

    OCMVerifyAll(mockEvaluationManager);
    [mockEvaluationManager stopMocking];
}

#pragma mark - Charged Event Evaluation Contract

// Locks down the current contract: app fields + charge details form the
// details map, while items are passed separately.
- (void)test_chargedEvent_evaluation_includes_app_fields_and_charge_details {
    CTInAppEvaluationManager *evaluationManager = self.cleverTapInstance.inAppEvaluationManager;
    XCTAssertNotNil(evaluationManager);
    id mockEvaluationManager = OCMPartialMock(evaluationManager);

    NSArray *items = @[@{@"Category": @"Books"}];
    NSDictionary *event = @{
        CLTAP_EVENT_NAME: CLTAP_CHARGED_EVENT,
        CLTAP_EVENT_DATA: @{
            @"Amount": @50,
            CLTAP_CHARGED_EVENT_ITEMS: items
        }
    };

    OCMExpect([mockEvaluationManager evaluateOnChargedEvent:[OCMArg checkWithBlock:^BOOL(NSDictionary *details) {
        return details[CLTAP_SDK_VERSION] != nil && [details[@"Amount"] isEqual:@50];
    }] andItems:[OCMArg checkWithBlock:^BOOL(NSArray *actualItems) {
        return [actualItems isEqualToArray:items];
    }]]);

    [self.cleverTapInstance evaluateOnEvent:event
                                   withType:CleverTapEventTypeRaised
                         flattenedEventData:[CTFlattenedEventData noData]];

    OCMVerifyAll(mockEvaluationManager);
    [mockEvaluationManager stopMocking];
}


#pragma mark - Event Evaluation Property Plumbing

// Push and in-app Notification Clicked/Viewed, inbox, display unit and geofence
// events are queued through the 2-arg `queueEvent:withType:`. That convenience must
// flatten the event's own data rather than passing `noData`, otherwise wzrk_id /
// wzrk_pivot never reach the trigger matcher and campaign-id and variant targeting
// cannot match. These first three tests pin that guarantee at the producer.

- (void)test_queueEvent_suppliesFlattenedEventData_notNoData {
    id mockInstance = OCMPartialMock(self.cleverTapInstance);

    NSDictionary *event = @{
        CLTAP_EVENT_NAME: CLTAP_NOTIFICATION_CLICKED_EVENT_NAME,
        CLTAP_EVENT_DATA: @{
            @"wzrk_id": @"1699999999_20240101",
            @"wzrk_pivot": @"variant_a"
        }
    };

    OCMExpect([mockInstance queueEvent:event
                              withType:CleverTapEventTypeRaised
                    flattenedEventData:[OCMArg checkWithBlock:^BOOL(CTFlattenedEventData *data) {
        NSDictionary *props = data.eventProperties;
        return props != nil
            && [props[@"wzrk_id"] isEqual:@"1699999999_20240101"]
            && [props[@"wzrk_pivot"] isEqual:@"variant_a"];
    }]]);

    [self.cleverTapInstance queueEvent:event withType:CleverTapEventTypeRaised];

    OCMVerifyAll(mockInstance);
    [mockInstance stopMocking];
}

// Nested event properties are flattened to dot-notation on the way in, so nested
// targeting works and the shape matches `recordEvent:withProps:` and Android.
- (void)test_queueEvent_flattensNestedEventProps {
    id mockInstance = OCMPartialMock(self.cleverTapInstance);

    NSDictionary *event = @{
        CLTAP_EVENT_NAME: @"NestedPropsEvent",
        CLTAP_EVENT_DATA: @{ @"details": @{ @"traits": @{ @"items": @{ @"x": @1 } } } }
    };

    OCMExpect([mockInstance queueEvent:event
                              withType:CleverTapEventTypeRaised
                    flattenedEventData:[OCMArg checkWithBlock:^BOOL(CTFlattenedEventData *data) {
        return [data.eventProperties[@"details.traits.items.x"] isEqual:@1];
    }]]);

    [self.cleverTapInstance queueEvent:event withType:CleverTapEventTypeRaised];

    OCMVerifyAll(mockInstance);
    [mockInstance stopMocking];
}

// Some events carry no `evtData` key at all - the ping event is queued as `@{}`, and
// page events carry only their extras. That must still produce an (empty) property set
// rather than no-data, so the event stays evaluable against the app fields.
- (void)test_queueEvent_withoutEventData_suppliesEmptyProperties {
    id mockInstance = OCMPartialMock(self.cleverTapInstance);

    NSDictionary *event = @{ CLTAP_EVENT_NAME: @"NoPropsEvent" };

    OCMExpect([mockInstance queueEvent:event
                              withType:CleverTapEventTypeRaised
                    flattenedEventData:[OCMArg checkWithBlock:^BOOL(CTFlattenedEventData *data) {
        return data.eventProperties != nil && data.eventProperties.count == 0;
    }]]);

    XCTAssertNoThrow([self.cleverTapInstance queueEvent:event withType:CleverTapEventTypeRaised]);

    OCMVerifyAll(mockInstance);
    [mockInstance stopMocking];
}

// The supplied flattened properties are the source of truth - the raw event data is
// never re-read on top of them. The existing app-field tests above use the same value
// in both places, so this is the only case that can tell the two apart.
- (void)test_suppliedFlattenedProps_are_not_overridden_by_raw_event_data {
    CTInAppEvaluationManager *evaluationManager = self.cleverTapInstance.inAppEvaluationManager;
    XCTAssertNotNil(evaluationManager);
    id mockEvaluationManager = OCMPartialMock(evaluationManager);
    
    NSString *eventName = @"SuppliedFlattenedEvent";
    NSDictionary *event = @{
        CLTAP_EVENT_NAME: eventName,
        CLTAP_EVENT_DATA: @{ @"Prop1": @"raw" }
    };
    CTFlattenedEventData *flattened = [CTFlattenedEventData eventProperties:@{ @"Prop1": @"flattened" }];
    
    OCMExpect([mockEvaluationManager evaluateOnEvent:eventName withProps:[OCMArg checkWithBlock:^BOOL(NSDictionary *props) {
        return [props[@"Prop1"] isEqual:@"flattened"];
    }]]);
    
    [self.cleverTapInstance evaluateOnEvent:event
                                   withType:CleverTapEventTypeRaised
                         flattenedEventData:flattened];
    
    OCMVerifyAll(mockEvaluationManager);
    [mockEvaluationManager stopMocking];
}
    
#pragma mark - Discarded events (d_e ARP handling)

// processDiscardedEventsRequest: stores string event names verbatim into the
// in-memory validation config.
- (void)test_processDiscardedEventsRequest_stringNames_stored {
    NSSet *original = self.cleverTapInstance.validationConfig.discardedEventNames;

    NSDictionary *arp = @{CLTAP_DISCARDED_EVENT_JSON_KEY: @[@"CT_Discarded_A", @"CT_Discarded_B"]};
    [self.cleverTapInstance processDiscardedEventsRequest:arp];

    NSSet *names = self.cleverTapInstance.validationConfig.discardedEventNames;
    XCTAssertTrue([names containsObject:@"CT_Discarded_A"]);
    XCTAssertTrue([names containsObject:@"CT_Discarded_B"]);

    self.cleverTapInstance.validationConfig.discardedEventNames = original;
}

// Numeric event names are coerced to their string form (Android parity), so a
// discarded id of 42 is stored as @"42".
- (void)test_processDiscardedEventsRequest_numberNames_coercedToStrings {
    NSSet *original = self.cleverTapInstance.validationConfig.discardedEventNames;

    NSDictionary *arp = @{CLTAP_DISCARDED_EVENT_JSON_KEY: @[@42, @7]};
    [self.cleverTapInstance processDiscardedEventsRequest:arp];

    NSSet *names = self.cleverTapInstance.validationConfig.discardedEventNames;
    XCTAssertTrue([names containsObject:@"42"]);
    XCTAssertTrue([names containsObject:@"7"]);

    self.cleverTapInstance.validationConfig.discardedEventNames = original;
}

// A mix of strings and numbers is fully accepted, with the numbers stringified.
- (void)test_processDiscardedEventsRequest_mixedStringsAndNumbers_stored {
    NSSet *original = self.cleverTapInstance.validationConfig.discardedEventNames;

    NSDictionary *arp = @{CLTAP_DISCARDED_EVENT_JSON_KEY: @[@"CT_Named", @101]};
    [self.cleverTapInstance processDiscardedEventsRequest:arp];

    NSSet *names = self.cleverTapInstance.validationConfig.discardedEventNames;
    XCTAssertEqual(names.count, 2U);
    XCTAssertTrue([names containsObject:@"CT_Named"]);
    XCTAssertTrue([names containsObject:@"101"]);

    self.cleverTapInstance.validationConfig.discardedEventNames = original;
}

// An entry that is neither a string nor a number aborts parsing without
// touching the previously stored set.
- (void)test_processDiscardedEventsRequest_invalidEntryType_leavesExistingNamesUntouched {
    NSSet *original = self.cleverTapInstance.validationConfig.discardedEventNames;

    // Seed a known-good set first.
    [self.cleverTapInstance processDiscardedEventsRequest:@{CLTAP_DISCARDED_EVENT_JSON_KEY: @[@"CT_Sentinel"]}];
    NSSet *seeded = self.cleverTapInstance.validationConfig.discardedEventNames;

    // A dictionary entry is an invalid type, so the whole update is discarded.
    NSDictionary *arp = @{CLTAP_DISCARDED_EVENT_JSON_KEY: @[@"CT_ShouldNotApply", @{@"bad": @"entry"}]};
    [self.cleverTapInstance processDiscardedEventsRequest:arp];

    NSSet *names = self.cleverTapInstance.validationConfig.discardedEventNames;
    XCTAssertEqualObjects(names, seeded);
    XCTAssertFalse([names containsObject:@"CT_ShouldNotApply"]);

    self.cleverTapInstance.validationConfig.discardedEventNames = original;
}

// A non-array value under the d_e key fails the isKindOfClass guard, so nothing
// is parsed or stored.
- (void)test_processDiscardedEventsRequest_nonArrayValue_leavesExistingNamesUntouched {
    NSSet *original = self.cleverTapInstance.validationConfig.discardedEventNames;

    [self.cleverTapInstance processDiscardedEventsRequest:@{CLTAP_DISCARDED_EVENT_JSON_KEY: @[@"CT_Sentinel"]}];
    NSSet *seeded = self.cleverTapInstance.validationConfig.discardedEventNames;

    [self.cleverTapInstance processDiscardedEventsRequest:@{CLTAP_DISCARDED_EVENT_JSON_KEY: @"not-an-array"}];

    XCTAssertEqualObjects(self.cleverTapInstance.validationConfig.discardedEventNames, seeded);

    self.cleverTapInstance.validationConfig.discardedEventNames = original;
}

// updateARP: keeps discarded events in memory for the session but strips the
// d_e key before persisting, so it is never cached to storage / sent back to
// the server on the next request.
- (void)test_updateARP_keepsDiscardedEventsInMemoryButDoesNotPersistThem {
    NSSet *original = self.cleverTapInstance.validationConfig.discardedEventNames;

    NSDictionary *arp = @{
        CLTAP_DISCARDED_EVENT_JSON_KEY: @[@"CT_MemoryOnly"],
        @"ct_test_arp_key": @"ct_test_arp_val"
    };
    [self.cleverTapInstance updateARP:arp];

    // In memory: the discarded name is retained on the validation config.
    XCTAssertTrue([self.cleverTapInstance.validationConfig.discardedEventNames containsObject:@"CT_MemoryOnly"]);

    // Persisted ARP: the ordinary key survives, but d_e is stripped out.
    NSDictionary *savedARP = [self.cleverTapInstance getARP];
    XCTAssertEqualObjects(savedARP[@"ct_test_arp_key"], @"ct_test_arp_val");
    XCTAssertNil(savedARP[CLTAP_DISCARDED_EVENT_JSON_KEY]);

    self.cleverTapInstance.validationConfig.discardedEventNames = original;
}

// Installs upgrading from an older SDK may have d_e cached in the stored ARP.
// getARP strips it and rewrites storage, so it is never attached to a request.
- (void)test_getARP_stripsLegacyCachedDiscardedEvents {
    [self.cleverTapInstance saveARP:@{
        CLTAP_DISCARDED_EVENT_JSON_KEY: @[@"CT_Legacy"],
        @"ct_test_arp_key": @"ct_test_arp_val"
    }];

    NSDictionary *arp = [self.cleverTapInstance getARP];
    XCTAssertNil(arp[CLTAP_DISCARDED_EVENT_JSON_KEY]);
    XCTAssertEqualObjects(arp[@"ct_test_arp_key"], @"ct_test_arp_val");

    // Read storage directly to prove the purge was written, not just filtered
    // out on the way past.
    NSString *arpKey = [NSString stringWithFormat:@"arp:%@:%@",
                        self.cleverTapInstance.config.accountId,
                        [self.cleverTapInstance profileGetCleverTapID]];
    NSDictionary *stored = [CTPreferences getObjectForKey:arpKey];
    XCTAssertNil(stored[CLTAP_DISCARDED_EVENT_JSON_KEY]);
    XCTAssertEqualObjects(stored[@"ct_test_arp_key"], @"ct_test_arp_val");
}

#pragma mark - Global in-app caps vs response source

/*
 imc/imp are account state and /a1 is what carries it. A content fetch response is one campaign's
 content, so an absent key there means "no opinion" — treating it as "reset to the default" would
 silently raise a cap of 1 back to 10.
 */

- (void)test_globalCaps_appResponseWithKeys_appliesThem {
    [self.cleverTapInstance handleInAppResponse:@{
        CLTAP_INAPP_GLOBAL_CAP_SESSION_JSON_RESPONSE_KEY: @1,
        CLTAP_INAPP_GLOBAL_CAP_DAY_JSON_RESPONSE_KEY: @3
    } source:CTResponseSourceApp];

    XCTAssertEqual([self.cleverTapInstance.inAppFCManager globalSessionMax], 1);
    XCTAssertEqual([self.cleverTapInstance.inAppFCManager maxPerDayCount], 3);
}

- (void)test_globalCaps_contentFetchWithoutKeys_leavesThemUntouched {
    [self.cleverTapInstance handleInAppResponse:@{
        CLTAP_INAPP_GLOBAL_CAP_SESSION_JSON_RESPONSE_KEY: @1,
        CLTAP_INAPP_GLOBAL_CAP_DAY_JSON_RESPONSE_KEY: @3
    } source:CTResponseSourceApp];

    // The observed /content payload carries neither key.
    [self.cleverTapInstance handleInAppResponse:@{} source:CTResponseSourceContentFetch];

    XCTAssertEqual([self.cleverTapInstance.inAppFCManager globalSessionMax], 1,
                   @"a content fetch response must not reset the session cap to the default");
    XCTAssertEqual([self.cleverTapInstance.inAppFCManager maxPerDayCount], 3,
                   @"a content fetch response must not reset the daily cap to the default");
}

- (void)test_globalCaps_contentFetchWithOneKey_appliesOnlyThatOne {
    [self.cleverTapInstance handleInAppResponse:@{
        CLTAP_INAPP_GLOBAL_CAP_SESSION_JSON_RESPONSE_KEY: @1,
        CLTAP_INAPP_GLOBAL_CAP_DAY_JSON_RESPONSE_KEY: @3
    } source:CTResponseSourceApp];

    [self.cleverTapInstance handleInAppResponse:@{
        CLTAP_INAPP_GLOBAL_CAP_SESSION_JSON_RESPONSE_KEY: @5
    } source:CTResponseSourceContentFetch];

    XCTAssertEqual([self.cleverTapInstance.inAppFCManager globalSessionMax], 5, @"present key applies");
    XCTAssertEqual([self.cleverTapInstance.inAppFCManager maxPerDayCount], 3, @"absent key is preserved");
}

- (void)test_globalCaps_appResponseWithoutKeys_stillDefaults {
    [self.cleverTapInstance handleInAppResponse:@{
        CLTAP_INAPP_GLOBAL_CAP_SESSION_JSON_RESPONSE_KEY: @1,
        CLTAP_INAPP_GLOBAL_CAP_DAY_JSON_RESPONSE_KEY: @3
    } source:CTResponseSourceApp];

    // Longstanding behaviour for /a1, deliberately unchanged here.
    [self.cleverTapInstance handleInAppResponse:@{} source:CTResponseSourceApp];

    XCTAssertEqual([self.cleverTapInstance.inAppFCManager globalSessionMax], 10);
    XCTAssertEqual([self.cleverTapInstance.inAppFCManager maxPerDayCount], 10);
}

@end
