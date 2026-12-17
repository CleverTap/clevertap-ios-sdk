//
//  CTUIUtilsTest.m
//  CleverTapSDKTests
//
//  Copyright © 2026 CleverTap. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "CTUIUtils.h"

@interface CTUIUtilsTest : XCTestCase
@end

@implementation CTUIUtilsTest

// Helper: extract RGBA components from a UIColor
- (void)getR:(CGFloat *)r g:(CGFloat *)g b:(CGFloat *)b a:(CGFloat *)a fromColor:(UIColor *)color {
    BOOL success = [color getRed:r green:g blue:b alpha:a];
    if (!success) {
        // Fallback for device-RGB colors
        *r = *g = *b = *a = 0;
    }
}

#pragma mark - ct_colorWithHexString: (no alpha param)

- (void)test_colorWithHexString_nilInput_returnsBlack {
    UIColor *color = [CTUIUtils ct_colorWithHexString:nil];
    CGFloat r, g, b, a;
    [self getR:&r g:&g b:&b a:&a fromColor:color];
    XCTAssertEqualWithAccuracy(r, 0.0, 0.001);
    XCTAssertEqualWithAccuracy(g, 0.0, 0.001);
    XCTAssertEqualWithAccuracy(b, 0.0, 0.001);
    XCTAssertEqualWithAccuracy(a, 1.0, 0.001);
}

- (void)test_colorWithHexString_emptyString_returnsBlack {
    UIColor *color = [CTUIUtils ct_colorWithHexString:@""];
    CGFloat r, g, b, a;
    [self getR:&r g:&g b:&b a:&a fromColor:color];
    XCTAssertEqualWithAccuracy(r, 0.0, 0.001);
    XCTAssertEqualWithAccuracy(g, 0.0, 0.001);
    XCTAssertEqualWithAccuracy(b, 0.0, 0.001);
    XCTAssertEqualWithAccuracy(a, 1.0, 0.001);
}

- (void)test_colorWithHexString_defaultAlphaIsOne {
    UIColor *color = [CTUIUtils ct_colorWithHexString:@"FF0000"];
    CGFloat r, g, b, a;
    [self getR:&r g:&g b:&b a:&a fromColor:color];
    XCTAssertEqualWithAccuracy(a, 1.0, 0.001);
}

#pragma mark - ct_colorWithHexString:withAlpha:

- (void)test_colorWithHexString_red_parsesCorrectly {
    UIColor *color = [CTUIUtils ct_colorWithHexString:@"FF0000" withAlpha:1.0];
    CGFloat r, g, b, a;
    [self getR:&r g:&g b:&b a:&a fromColor:color];
    XCTAssertEqualWithAccuracy(r, 1.0, 0.001);
    XCTAssertEqualWithAccuracy(g, 0.0, 0.001);
    XCTAssertEqualWithAccuracy(b, 0.0, 0.001);
}

- (void)test_colorWithHexString_green_parsesCorrectly {
    UIColor *color = [CTUIUtils ct_colorWithHexString:@"00FF00" withAlpha:1.0];
    CGFloat r, g, b, a;
    [self getR:&r g:&g b:&b a:&a fromColor:color];
    XCTAssertEqualWithAccuracy(r, 0.0, 0.001);
    XCTAssertEqualWithAccuracy(g, 1.0, 0.001);
    XCTAssertEqualWithAccuracy(b, 0.0, 0.001);
}

- (void)test_colorWithHexString_blue_parsesCorrectly {
    UIColor *color = [CTUIUtils ct_colorWithHexString:@"0000FF" withAlpha:1.0];
    CGFloat r, g, b, a;
    [self getR:&r g:&g b:&b a:&a fromColor:color];
    XCTAssertEqualWithAccuracy(r, 0.0, 0.001);
    XCTAssertEqualWithAccuracy(g, 0.0, 0.001);
    XCTAssertEqualWithAccuracy(b, 1.0, 0.001);
}

- (void)test_colorWithHexString_withHashPrefix_parsesCorrectly {
    UIColor *color = [CTUIUtils ct_colorWithHexString:@"#FF0000" withAlpha:1.0];
    CGFloat r, g, b, a;
    [self getR:&r g:&g b:&b a:&a fromColor:color];
    XCTAssertEqualWithAccuracy(r, 1.0, 0.001);
    XCTAssertEqualWithAccuracy(g, 0.0, 0.001);
    XCTAssertEqualWithAccuracy(b, 0.0, 0.001);
}

- (void)test_colorWithHexString_customAlpha_setsAlpha {
    UIColor *color = [CTUIUtils ct_colorWithHexString:@"FFFFFF" withAlpha:0.5];
    CGFloat r, g, b, a;
    [self getR:&r g:&g b:&b a:&a fromColor:color];
    XCTAssertEqualWithAccuracy(a, 0.5, 0.001);
}

- (void)test_colorWithHexString_white_parsesCorrectly {
    UIColor *color = [CTUIUtils ct_colorWithHexString:@"FFFFFF" withAlpha:1.0];
    CGFloat r, g, b, a;
    [self getR:&r g:&g b:&b a:&a fromColor:color];
    XCTAssertEqualWithAccuracy(r, 1.0, 0.001);
    XCTAssertEqualWithAccuracy(g, 1.0, 0.001);
    XCTAssertEqualWithAccuracy(b, 1.0, 0.001);
}

- (void)test_colorWithHexString_midGray_parsesCorrectly {
    // 0x80 / 255 ≈ 0.502
    UIColor *color = [CTUIUtils ct_colorWithHexString:@"808080" withAlpha:1.0];
    CGFloat r, g, b, a;
    [self getR:&r g:&g b:&b a:&a fromColor:color];
    XCTAssertEqualWithAccuracy(r, 0x80 / 255.0, 0.005);
    XCTAssertEqualWithAccuracy(g, 0x80 / 255.0, 0.005);
    XCTAssertEqualWithAccuracy(b, 0x80 / 255.0, 0.005);
}

#pragma mark - ct_scaledFont:forTextStyle:

- (NSArray<UIContentSizeCategory> *)allContentSizeCategories {
    return @[UIContentSizeCategoryExtraSmall, UIContentSizeCategorySmall, UIContentSizeCategoryMedium,
             UIContentSizeCategoryLarge, UIContentSizeCategoryExtraLarge, UIContentSizeCategoryExtraExtraLarge,
             UIContentSizeCategoryExtraExtraExtraLarge, UIContentSizeCategoryAccessibilityMedium,
             UIContentSizeCategoryAccessibilityLarge, UIContentSizeCategoryAccessibilityExtraLarge,
             UIContentSizeCategoryAccessibilityExtraExtraLarge, UIContentSizeCategoryAccessibilityExtraExtraExtraLarge];
}

- (UITraitCollection *)traitsForCategory:(UIContentSizeCategory)category {
    return [UITraitCollection traitCollectionWithPreferredContentSizeCategory:category];
}

- (void)test_scaledFont_defaultSize_keepsBaseSize {
    UIFont *base = [UIFont systemFontOfSize:22];
    UIFont *scaled = [CTUIUtils ct_scaledFont:base forTextStyle:UIFontTextStyleBody
                compatibleWithTraitCollection:[self traitsForCategory:UIContentSizeCategoryLarge]];
    XCTAssertEqualWithAccuracy(scaled.pointSize, 22, 0.01);
}

- (void)test_scaledFont_largestSize_stopsAtTwiceBase {
    UITraitCollection *largest = [self traitsForCategory:UIContentSizeCategoryAccessibilityExtraExtraExtraLarge];
    for (UIFontTextStyle style in @[UIFontTextStyleBody, UIFontTextStyleHeadline]) {
        for (NSNumber *size in @[@14, @16, @18, @22, @34]) {
            UIFont *base = [UIFont systemFontOfSize:size.doubleValue];
            UIFont *uncapped = [[UIFontMetrics metricsForTextStyle:style] scaledFontForFont:base compatibleWithTraitCollection:largest];
            // Without the cap the system goes past 200%, so the cap must be what stops it.
            XCTAssertGreaterThan(uncapped.pointSize, base.pointSize * 2, @"%@ %@", style, size);
            UIFont *scaled = [CTUIUtils ct_scaledFont:base forTextStyle:style compatibleWithTraitCollection:largest];
            XCTAssertEqualWithAccuracy(scaled.pointSize, base.pointSize * 2, 0.01, @"%@ %@", style, size);
        }
    }
}

- (void)test_scaledFont_everySize_matchesSystemScalingUpToTwiceBase {
    for (UIFontTextStyle style in @[UIFontTextStyleBody, UIFontTextStyleHeadline]) {
        for (NSNumber *size in @[@14, @17, @22, @34]) {
            UIFont *base = [UIFont systemFontOfSize:size.doubleValue];
            for (UIContentSizeCategory category in [self allContentSizeCategories]) {
                UITraitCollection *traits = [self traitsForCategory:category];
                UIFont *uncapped = [[UIFontMetrics metricsForTextStyle:style] scaledFontForFont:base compatibleWithTraitCollection:traits];
                UIFont *scaled = [CTUIUtils ct_scaledFont:base forTextStyle:style compatibleWithTraitCollection:traits];
                CGFloat expected = MIN(uncapped.pointSize, base.pointSize * 2);
                XCTAssertEqualWithAccuracy(scaled.pointSize, expected, 0.01, @"%@ %@ %@", style, size, category);
            }
        }
    }
}

- (void)test_scaledFont_bodyStyle_matchesDefaultMetrics {
    // The templates used defaultMetrics before; body must scale the same way.
    UIFont *base = [UIFont systemFontOfSize:18];
    for (UIContentSizeCategory category in [self allContentSizeCategories]) {
        UITraitCollection *traits = [self traitsForCategory:category];
        UIFont *viaDefault = [UIFontMetrics.defaultMetrics scaledFontForFont:base compatibleWithTraitCollection:traits];
        UIFont *viaBody = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:base compatibleWithTraitCollection:traits];
        XCTAssertEqualWithAccuracy(viaDefault.pointSize, viaBody.pointSize, 0.01, @"%@", category);
    }
}

- (void)test_scaledFont_keepsBoldWeight {
    UIFont *base = [UIFont boldSystemFontOfSize:22];
    UIFont *scaled = [CTUIUtils ct_scaledFont:base forTextStyle:UIFontTextStyleHeadline
                compatibleWithTraitCollection:[self traitsForCategory:UIContentSizeCategoryAccessibilityExtraExtraExtraLarge]];
    XCTAssertTrue(scaled.fontDescriptor.symbolicTraits & UIFontDescriptorTraitBold);
}

- (void)test_applyScaledFontToLabel_capsAndFollowsTextSize {
    UILabel *label = [[UILabel alloc] init];
    label.font = [UIFont systemFontOfSize:22];
    [CTUIUtils ct_applyScaledFontToLabel:label forTextStyle:UIFontTextStyleBody];
    XCTAssertTrue(label.adjustsFontForContentSizeCategory);
    XCTAssertLessThanOrEqual(label.font.pointSize, 44.01);
    XCTAssertGreaterThan(label.font.pointSize, 0);
}

- (void)test_applyScaledFontToLabel_nilLabel_doesNotCrash {
    XCTAssertNoThrow([CTUIUtils ct_applyScaledFontToLabel:nil forTextStyle:UIFontTextStyleBody]);
}

#pragma mark - ct_textScaleCompatibleWithTraitCollection:

- (void)test_textScale_defaultSize_isOne {
    CGFloat scale = [CTUIUtils ct_textScaleCompatibleWithTraitCollection:[self traitsForCategory:UIContentSizeCategoryLarge]];
    XCTAssertEqualWithAccuracy(scale, 1.0, 0.001);
}

- (void)test_textScale_growsWithTextSizeAndStopsAtTwo {
    CGFloat previous = 0;
    for (UIContentSizeCategory category in [self allContentSizeCategories]) {
        CGFloat scale = [CTUIUtils ct_textScaleCompatibleWithTraitCollection:[self traitsForCategory:category]];
        XCTAssertGreaterThanOrEqual(scale, previous, @"%@", category);
        XCTAssertLessThanOrEqual(scale, 2.001, @"%@", category);
        previous = scale;
    }
    XCTAssertLessThan([CTUIUtils ct_textScaleCompatibleWithTraitCollection:[self traitsForCategory:UIContentSizeCategoryExtraSmall]], 1.0);
    XCTAssertEqualWithAccuracy([CTUIUtils ct_textScaleCompatibleWithTraitCollection:[self traitsForCategory:UIContentSizeCategoryAccessibilityExtraExtraExtraLarge]], 2.0, 0.001);
}

- (void)test_textScale_matchesNativeBodyText {
    // HTML in-apps should grow by the same amount as the message text in native templates.
    UIFont *base = [UIFont systemFontOfSize:17];
    for (UIContentSizeCategory category in [self allContentSizeCategories]) {
        UITraitCollection *traits = [self traitsForCategory:category];
        CGFloat native = [CTUIUtils ct_scaledFont:base forTextStyle:UIFontTextStyleBody compatibleWithTraitCollection:traits].pointSize / 17;
        XCTAssertEqualWithAccuracy([CTUIUtils ct_textScaleCompatibleWithTraitCollection:traits], native, 0.001, @"%@", category);
    }
}

#pragma mark - runningInsideAppExtension

- (void)test_runningInsideAppExtension_returnsFalseInTestEnvironment {
    // In a unit test host app, UIApplication.sharedApplication is available → not an extension
    XCTAssertFalse([CTUIUtils runningInsideAppExtension]);
}

@end
