//
//  CleverTapInstanceConfigTest.m
//  CleverTapSDKTests
//
//  Copyright © 2026 CleverTap. All rights reserved.
//

#import <XCTest/XCTest.h>
#import <objc/runtime.h>
#import "CleverTapInstanceConfig.h"
#import "CleverTapInstanceConfigPrivate.h"

@interface CleverTapInstanceConfigTest : XCTestCase
@end

@implementation CleverTapInstanceConfigTest

#pragma mark - initWithAccountId:accountToken:

- (void)test_initWithAccountId_token_setsAccountIdAndToken {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1"];
    XCTAssertEqualObjects(config.accountId, @"acc1");
    XCTAssertEqualObjects(config.accountToken, @"tok1");
}

- (void)test_initWithAccountId_token_regionIsNil {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1"];
    XCTAssertNil(config.accountRegion);
}

- (void)test_initWithAccountId_token_enablePersonalizationIsYes {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1"];
    XCTAssertTrue(config.enablePersonalization);
}

- (void)test_initWithAccountId_token_queueLabelContainsAccountId {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1"];
    XCTAssertTrue([config.queueLabel containsString:@"acc1"]);
}

#pragma mark - initWithAccountId:accountToken:accountRegion:

- (void)test_initWithAccountId_token_region_setsRegion {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1" accountRegion:@"eu1"];
    XCTAssertEqualObjects(config.accountRegion, @"eu1");
}

#pragma mark - initWithAccountId:accountToken:proxyDomain:

- (void)test_initWithAccountId_token_proxyDomain_setsProxyDomain {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1" proxyDomain:@"proxy.example.com"];
    XCTAssertEqualObjects(config.proxyDomain, @"proxy.example.com");
}

#pragma mark - initWithAccountId:accountToken:proxyDomain:spikyProxyDomain:

- (void)test_initWithAccountId_token_proxyDomain_spikyProxy_setsBoth {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1" proxyDomain:@"proxy.example.com" spikyProxyDomain:@"spiky.example.com"];
    XCTAssertEqualObjects(config.proxyDomain, @"proxy.example.com");
    XCTAssertEqualObjects(config.spikyProxyDomain, @"spiky.example.com");
}

#pragma mark - dataArchiveFileNameWithAccountId:

- (void)test_dataArchiveFileName_containsAccountId {
    NSString *filename = [CleverTapInstanceConfig dataArchiveFileNameWithAccountId:@"myAccount"];
    XCTAssertTrue([filename containsString:@"myAccount"]);
    XCTAssertTrue([filename hasSuffix:@".plist"]);
}

#pragma mark - setIdentityKeys:

- (void)test_setIdentityKeys_nonDefault_filtersToSupportedKeys {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1"];
    // "Identity" and "Email" are supported; "Custom" is not
    NSArray *keys = @[@"Identity", @"Email", @"Custom"];
    config.identityKeys = keys;
    XCTAssertTrue([config.identityKeys containsObject:@"Identity"]);
    XCTAssertTrue([config.identityKeys containsObject:@"Email"]);
    XCTAssertFalse([config.identityKeys containsObject:@"Custom"]);
}

- (void)test_setIdentityKeys_nonDefault_phoneIsSupported {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1"];
    NSArray *keys = @[@"Phone"];
    config.identityKeys = keys;
    XCTAssertTrue([config.identityKeys containsObject:@"Phone"]);
}

#pragma mark - setEncryptionLevel:

- (void)test_setEncryptionLevel_nonDefault_updatesLevel {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1"];
    [config setEncryptionLevel:CleverTapEncryptionMedium];
    XCTAssertEqual(config.encryptionLevel, CleverTapEncryptionMedium);
}

#pragma mark - setHandshakeDomain: / setEnableFileProtection: / setEncryptionInTransitEnabled:

- (void)test_setHandshakeDomain_nonDefault_updatesValue {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1"];
    config.handshakeDomain = @"handshake.example.com";
    XCTAssertEqualObjects(config.handshakeDomain, @"handshake.example.com");
}

- (void)test_setEnableFileProtection_nonDefault_updatesValue {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1"];
    config.enableFileProtection = YES;
    XCTAssertTrue(config.enableFileProtection);
}

- (void)test_setEncryptionInTransitEnabled_nonDefault_updatesValue {
    CleverTapInstanceConfig *config = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1"];
    config.encryptionInTransitEnabled = YES;
    XCTAssertTrue(config.encryptionInTransitEnabled);
}

#pragma mark - copyWithZone:

- (void)test_copy_preservesAccountIdAndToken {
    CleverTapInstanceConfig *original = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1" accountRegion:@"eu1"];
    CleverTapInstanceConfig *copy = [original copy];
    XCTAssertEqualObjects(copy.accountId, original.accountId);
    XCTAssertEqualObjects(copy.accountToken, original.accountToken);
    XCTAssertEqualObjects(copy.accountRegion, original.accountRegion);
}

- (void)test_copy_returnsDistinctObject {
    CleverTapInstanceConfig *original = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1"];
    CleverTapInstanceConfig *copy = [original copy];
    XCTAssertFalse(copy == original);
}

- (void)test_copy_withProxyDomains_preservesThem {
    CleverTapInstanceConfig *original = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1" proxyDomain:@"proxy.example.com" spikyProxyDomain:@"spiky.example.com"];
    CleverTapInstanceConfig *copy = [original copy];
    XCTAssertEqualObjects(copy.proxyDomain, @"proxy.example.com");
    XCTAssertEqualObjects(copy.spikyProxyDomain, @"spiky.example.com");
}

- (void)test_copy_nonDefault_preservesEncryptionInTransitEnabled {
    CleverTapInstanceConfig *original = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1"];
    original.encryptionInTransitEnabled = YES;
    CleverTapInstanceConfig *copy = [original copy];
    XCTAssertTrue(copy.encryptionInTransitEnabled);
}

// CleverTap runs on [config copy], so a property missing from copyWithZone: is silently
// reset for custom instances. This sets every settable property and fails when a new one
// is not copied.
- (void)test_copy_nonDefault_preservesEverySettableProperty {
    // Set by the SDK on the instance's own copy after it is made, not by the host.
    NSSet *runtimeOnly = [NSSet setWithArray:@[@"isCreatedPostAppLaunched", @"wv_init"]];

    CleverTapInstanceConfig *original = [[CleverTapInstanceConfig alloc] initWithAccountId:@"acc1" accountToken:@"tok1" accountRegion:@"eu1"];
    NSMutableArray<NSString *> *names = [NSMutableArray array];

    unsigned int count = 0;
    objc_property_t *props = class_copyPropertyList([CleverTapInstanceConfig class], &count);
    for (unsigned int i = 0; i < count; i++) {
        NSString *name = @(property_getName(props[i]));
        if ([runtimeOnly containsObject:name]) continue;
        [names addObject:name];

        char *readonly = property_copyAttributeValue(props[i], "R");
        char *type = property_copyAttributeValue(props[i], "T");
        NSString *typeString = @(type);
        BOOL isReadonly = (readonly != NULL);
        free(readonly);
        free(type);
        if (isReadonly) continue; // comes from the init arguments

        // Give each property a value that differs from its default.
        id current = [original valueForKey:name];
        if ([typeString isEqualToString:@"B"] || [typeString isEqualToString:@"c"]) {
            [original setValue:@(![current boolValue]) forKey:name];
        } else if ([typeString isEqualToString:@"i"]) {
            [original setValue:@([current intValue] + 1) forKey:name];
        } else if ([typeString isEqualToString:@"@\"NSString\""]) {
            [original setValue:@"copy-test.example.com" forKey:name];
        } else if ([typeString isEqualToString:@"@\"NSArray\""]) {
            [original setValue:@[@"Email"] forKey:name];
        } else if ([typeString isEqualToString:@"@\"CTEncryptionManager\""]) {
            // Replaced by setEncryptionLevel:, compared below as the same object.
        } else {
            XCTFail(@"Property %@ has type %@ that this test does not handle yet", name, typeString);
        }
    }
    free(props);

    CleverTapInstanceConfig *copy = [original copy];
    for (NSString *name in names) {
        id expected = [original valueForKey:name];
        id actual = [copy valueForKey:name];
        XCTAssertTrue(expected == actual || [expected isEqual:actual],
                      @"copyWithZone: does not copy %@ (original %@, copy %@)", name, expected, actual);
    }
}

#pragma mark - supportsSecureCoding

- (void)test_supportsSecureCoding_returnsYes {
    XCTAssertTrue([CleverTapInstanceConfig supportsSecureCoding]);
}

@end
