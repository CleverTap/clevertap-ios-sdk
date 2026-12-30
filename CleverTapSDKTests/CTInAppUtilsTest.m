//
//  CTInAppUtilsTest.m
//  CleverTapSDKTests
//
//  Copyright © 2026 CleverTap. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "CTInAppUtils.h"
#import "CTConstants.h"

@interface CTInAppUtilsTest : XCTestCase
@end

@implementation CTInAppUtilsTest

#pragma mark - inAppTypeString:

- (void)test_inAppTypeString_interstitialType {
    NSString *result = [CTInAppUtils inAppTypeString:CTInAppTypeInterstitial];
    XCTAssertEqualObjects(result, @"interstitial");
}

- (void)test_inAppTypeString_htmlType {
    NSString *result = [CTInAppUtils inAppTypeString:CTInAppTypeHTML];
    XCTAssertNotNil(result);
    XCTAssertGreaterThan(result.length, 0u);
}

- (void)test_inAppTypeString_customType {
    NSString *result = [CTInAppUtils inAppTypeString:CTInAppTypeCustom];
    XCTAssertEqualObjects(result, @"custom-code");
}

#pragma mark - inAppActionTypeFromString:

- (void)test_inAppActionTypeFromString_nilInput {
    CTInAppActionType result = [CTInAppUtils inAppActionTypeFromString:nil];
    XCTAssertEqual(result, CTInAppActionTypeUnknown);
}

- (void)test_inAppActionTypeFromString_unknownString {
    CTInAppActionType result = [CTInAppUtils inAppActionTypeFromString:@"not-a-valid-type"];
    XCTAssertEqual(result, CTInAppActionTypeUnknown);
}

#pragma mark - getParametersFromURL:

- (void)test_getParametersFromURL_withDeepLink {
    // URL with wzrk_c2a containing __dl__ separator
    NSString *url = @"https://example.com/page?wzrk_c2a=btn__dl__https%3A%2F%2Fexample.com%2Fdeep";
    NSMutableDictionary *result = [CTInAppUtils getParametersFromURL:url];

    XCTAssertNotNil(result[@"deeplink"]);
    NSDictionary *params = result[@"params"];
    XCTAssertEqualObjects(params[CLTAP_PROP_WZRK_CTA], @"btn");
}

- (void)test_getParametersFromURL_noQueryString {
    NSString *url = @"https://example.com/page";
    NSMutableDictionary *result = [CTInAppUtils getParametersFromURL:url];
    XCTAssertNil(result[@"params"]);
    XCTAssertNil(result[@"deeplink"]);
}

- (void)test_getParametersFromURL_multipleParams_parsesAll {
    NSString *url = @"https://example.com/page?key1=val1&key2=val2";
    NSMutableDictionary *result = [CTInAppUtils getParametersFromURL:url];
    NSDictionary *params = result[@"params"];
    XCTAssertEqualObjects(params[@"key1"], @"val1");
    XCTAssertEqualObjects(params[@"key2"], @"val2");
    XCTAssertNil(result[@"deeplink"]);
}

- (void)test_getParametersFromURL_c2aWithoutDeepLink_noDeeplink {
    // wzrk_c2a present but no __dl__ separator → no deeplink extracted
    NSString *url = @"https://example.com/page?wzrk_c2a=btnLabel";
    NSMutableDictionary *result = [CTInAppUtils getParametersFromURL:url];
    XCTAssertNil(result[@"deeplink"]);
    XCTAssertEqualObjects(result[@"params"][@"wzrk_c2a"], @"btnLabel");
}

#pragma mark - inAppTypeFromString: (not yet tested)

- (void)test_inAppTypeFromString_knownTypes_roundTrip {
    NSArray *typeStrings = @[
        @"interstitial", @"cover", @"header-template", @"footer-template",
        @"half-interstitial", @"alert-template", @"interstitial-image",
        @"half-interstitial-image", @"cover-image", @"custom-code"
    ];
    for (NSString *typeStr in typeStrings) {
        CTInAppType type = [CTInAppUtils inAppTypeFromString:typeStr];
        XCTAssertNotEqual(type, CTInAppTypeUnknown, @"Expected known type for '%@'", typeStr);
        NSString *back = [CTInAppUtils inAppTypeString:type];
        XCTAssertEqualObjects(back, typeStr, @"Round-trip failed for '%@'", typeStr);
    }
}

- (void)test_inAppTypeFromString_unknownString_returnsUnknown {
    CTInAppType type = [CTInAppUtils inAppTypeFromString:@"not-a-type"];
    XCTAssertEqual(type, CTInAppTypeUnknown);
}

- (void)test_inAppTypeFromString_nilInput_returnsUnknown {
    CTInAppType type = [CTInAppUtils inAppTypeFromString:nil];
    XCTAssertEqual(type, CTInAppTypeUnknown);
}

#pragma mark - inAppActionTypeString: / inAppActionTypeFromString: round-trips

- (void)test_inAppActionTypeFromString_close_returnsClose {
    XCTAssertEqual([CTInAppUtils inAppActionTypeFromString:@"close"], CTInAppActionTypeClose);
}

- (void)test_inAppActionTypeFromString_url_returnsOpenURL {
    XCTAssertEqual([CTInAppUtils inAppActionTypeFromString:@"url"], CTInAppActionTypeOpenURL);
}

- (void)test_inAppActionTypeFromString_kv_returnsKeyValues {
    XCTAssertEqual([CTInAppUtils inAppActionTypeFromString:@"kv"], CTInAppActionTypeKeyValues);
}

- (void)test_inAppActionTypeFromString_rfp_returnsRequestForPermission {
    XCTAssertEqual([CTInAppUtils inAppActionTypeFromString:@"rfp"], CTInAppActionTypeRequestForPermission);
}

- (void)test_inAppActionTypeString_roundTrip {
    NSArray *actionTypeStrings = @[@"close", @"url", @"kv", @"custom-code", @"rfp"];
    for (NSString *typeStr in actionTypeStrings) {
        CTInAppActionType t = [CTInAppUtils inAppActionTypeFromString:typeStr];
        NSString *back = [CTInAppUtils inAppActionTypeString:t];
        XCTAssertEqualObjects(back, typeStr, @"Round-trip failed for action type '%@'", typeStr);
    }
}

#pragma mark - htmlByAddingTextScale:toHTML:

static NSString *const kPage = @"<html><head><title>T</title></head><body><p>Hi</p></body></html>";

- (void)test_htmlByAddingTextScale_defaultOrSmallerSize_leavesPageAsIs {
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:1.0 toHTML:kPage], kPage);
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:0.82 toHTML:kPage], kPage);
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:1.004 toHTML:kPage], kPage);
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:NAN toHTML:kPage], kPage);
}

- (void)test_htmlByAddingTextScale_largerSize_addsTagRightAfterHead {
    NSString *result = [CTInAppUtils htmlByAddingTextScale:1.5 toHTML:kPage];
    XCTAssertEqualObjects(result, @"<html><head><style data-ct-font-scale>:root{--ct-font-scale:1.5}html{font-size:150%}</style>"
                                  @"<title>T</title></head><body><p>Hi</p></body></html>");
}

- (void)test_htmlByAddingTextScale_roundsToWholePercent {
    NSString *result = [CTInAppUtils htmlByAddingTextScale:1.8235 toHTML:@"<head></head>"];
    XCTAssertEqualObjects(result, @"<head><style data-ct-font-scale>:root{--ct-font-scale:1.82}html{font-size:182%}</style></head>");
}

- (void)test_htmlByAddingTextScale_capsAtTwice {
    NSString *capped = @"<head><style data-ct-font-scale>:root{--ct-font-scale:2}html{font-size:200%}</style></head>";
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:2.0 toHTML:@"<head></head>"], capped);
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:2.5 toHTML:@"<head></head>"], capped);
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:4.0 toHTML:@"<head></head>"], capped);
}

- (void)test_htmlByAddingTextScale_matchesAnyHeadTagButNotHeader {
    NSString *tag = @"<style data-ct-font-scale>:root{--ct-font-scale:1.5}html{font-size:150%}</style>";
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:1.5 toHTML:@"<HTML><HEAD></HEAD></HTML>"],
                          ([NSString stringWithFormat:@"<HTML><HEAD>%@</HEAD></HTML>", tag]));
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:1.5 toHTML:@"<head lang=\"en\"><meta charset=\"utf-8\"></head>"],
                          ([NSString stringWithFormat:@"<head lang=\"en\">%@<meta charset=\"utf-8\"></head>", tag]));
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:1.5 toHTML:@"<head data-label=\"a > b\"><title>T</title></head>"],
                          ([NSString stringWithFormat:@"<head data-label=\"a > b\">%@<title>T</title></head>", tag]));
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:1.5 toHTML:@"<html class='a > b'><body>Hi</body></html>"],
                          ([NSString stringWithFormat:@"<html class='a > b'>%@<body>Hi</body></html>", tag]));
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:1.5 toHTML:@"<html><body><header>H</header></body></html>"],
                          ([NSString stringWithFormat:@"<html>%@<body><header>H</header></body></html>", tag]));
}

- (void)test_htmlByAddingTextScale_onlyFirstHead {
    NSString *result = [CTInAppUtils htmlByAddingTextScale:1.5 toHTML:@"<head></head><head></head>"];
    XCTAssertEqual([result componentsSeparatedByString:@"<style data-ct-font-scale>"].count, 2u);
    XCTAssertTrue([result hasPrefix:@"<head><style data-ct-font-scale>"]);
}

- (void)test_htmlByAddingTextScale_noHead_addsTagAfterHtml {
    NSString *result = [CTInAppUtils htmlByAddingTextScale:1.5 toHTML:@"<!doctype html><html lang=\"en\"><body>Hi</body></html>"];
    XCTAssertEqualObjects(result, @"<!doctype html><html lang=\"en\"><style data-ct-font-scale>:root{--ct-font-scale:1.5}html{font-size:150%}</style>"
                                  @"<body>Hi</body></html>");
}

- (void)test_htmlByAddingTextScale_onlyDoctype_addsTagAfterDoctype {
    NSString *result = [CTInAppUtils htmlByAddingTextScale:1.5 toHTML:@"\n<!DOCTYPE html><p>Hi</p>"];
    XCTAssertEqualObjects(result, @"\n<!DOCTYPE html><style data-ct-font-scale>:root{--ct-font-scale:1.5}html{font-size:150%}</style><p>Hi</p>");
}

- (void)test_htmlByAddingTextScale_skipsHeadInCommentsAndScripts {
    NSString *tag = @"<style data-ct-font-scale>:root{--ct-font-scale:1.5}html{font-size:150%}</style>";
    NSString *commented = @"<!-- copied from <head> --><html><head></head></html>";
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:1.5 toHTML:commented],
                          ([NSString stringWithFormat:@"<!-- copied from <head> --><html><head>%@</head></html>", tag]));
    NSString *scripted = @"<script>var s = '<head><html>';</script><html><head></head></html>";
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:1.5 toHTML:scripted],
                          ([NSString stringWithFormat:@"<script>var s = '<head><html>';</script><html><head>%@</head></html>", tag]));
}

- (void)test_htmlByAddingTextScale_commentOrBOMBeforeDoctype_addsTagAfterDoctype {
    NSString *tag = @"<style data-ct-font-scale>:root{--ct-font-scale:1.5}html{font-size:150%}</style>";
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:1.5 toHTML:@"<!-- built --><!DOCTYPE html><p>Hi</p>"],
                          ([NSString stringWithFormat:@"<!-- built --><!DOCTYPE html>%@<p>Hi</p>", tag]));
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:1.5 toHTML:@"﻿<!doctype html><p>Hi</p>"],
                          ([NSString stringWithFormat:@"﻿<!doctype html>%@<p>Hi</p>", tag]));
}

- (void)test_htmlByAddingTextScale_unclosedCommentHidesEverything_addsTagAtStart {
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:1.5 toHTML:@"<!-- <head><p>Hi</p>"],
                          @"<style data-ct-font-scale>:root{--ct-font-scale:1.5}html{font-size:150%}</style><!-- <head><p>Hi</p>");
}

- (void)test_htmlByAddingTextScale_noTags_addsTagAtStart {
    NSString *result = [CTInAppUtils htmlByAddingTextScale:1.5 toHTML:@"<p>Hi</p>"];
    XCTAssertEqualObjects(result, @"<style data-ct-font-scale>:root{--ct-font-scale:1.5}html{font-size:150%}</style><p>Hi</p>");
}

- (void)test_htmlByAddingTextScale_emptyOrNilHTML {
    XCTAssertNil([CTInAppUtils htmlByAddingTextScale:2.0 toHTML:nil]);
    XCTAssertEqualObjects([CTInAppUtils htmlByAddingTextScale:2.0 toHTML:@""], @"");
}

#pragma mark - javaScriptToApplyTextScale:

- (void)test_javaScriptToApplyTextScale_largerSize_passesTheSameCSSAsTheTag {
    XCTAssertTrue([[CTInAppUtils javaScriptToApplyTextScale:1.5] hasSuffix:@"})(':root{--ct-font-scale:1.5}html{font-size:150%}');"]);
    XCTAssertTrue([[CTInAppUtils javaScriptToApplyTextScale:4.0] hasSuffix:@"})(':root{--ct-font-scale:2}html{font-size:200%}');"]);
}

- (void)test_javaScriptToApplyTextScale_findsTheTagByItsMarker {
    NSString *js = [CTInAppUtils javaScriptToApplyTextScale:1.5];
    XCTAssertTrue([js containsString:@"document.querySelector('style[data-ct-font-scale]')"]);
    XCTAssertTrue([js containsString:@"tag.setAttribute('data-ct-font-scale','')"]);
    XCTAssertFalse([js containsString:@"indexOf"]);
}

- (void)test_javaScriptToApplyTextScale_defaultOrSmallerSize_passesNoCSS {
    XCTAssertTrue([[CTInAppUtils javaScriptToApplyTextScale:1.0] hasSuffix:@"})('');"]);
    XCTAssertTrue([[CTInAppUtils javaScriptToApplyTextScale:0.82] hasSuffix:@"})('');"]);
    XCTAssertTrue([[CTInAppUtils javaScriptToApplyTextScale:NAN] hasSuffix:@"})('');"]);
}

@end
