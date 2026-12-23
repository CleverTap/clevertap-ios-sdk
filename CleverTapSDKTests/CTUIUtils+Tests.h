//
//  CTUIUtils+Tests.h
//  CleverTapSDKTests
//
//  Copyright © 2026 CleverTap. All rights reserved.
//

#import "CTUIUtils.h"

NS_ASSUME_NONNULL_BEGIN

@interface CTUIUtils (Tests)

+ (UIFont *)ct_scaledFont:(UIFont *)font forTextStyle:(UIFontTextStyle)textStyle compatibleWithTraitCollection:(UITraitCollection * _Nullable)traitCollection;

@end

NS_ASSUME_NONNULL_END
