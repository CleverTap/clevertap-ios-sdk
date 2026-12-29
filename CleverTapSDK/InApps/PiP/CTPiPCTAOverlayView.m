#import "CTPiPCTAOverlayView.h"

@implementation CTPiPCTAOverlayView

- (instancetype)init {
    self = [super init];
    if (self) {
        self.backgroundColor = UIColor.clearColor;
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap)];
        [self addGestureRecognizer:tap];
    }
    return self;
}

- (void)handleTap {
    [self.delegate pipCTAOverlayDidTap];
}

- (void)setAccessibleAsButton:(BOOL)accessible label:(nullable NSString *)label {
    self.isAccessibilityElement = accessible;
    if (accessible) {
        self.accessibilityTraits |= UIAccessibilityTraitButton;
        self.accessibilityLabel = (label.length > 0) ? label : @"Open";
    } else {
        self.accessibilityTraits &= ~UIAccessibilityTraitButton;
        self.accessibilityLabel = nil;
    }
}

- (BOOL)accessibilityActivate {
    [self handleTap];
    return YES;
}

@end
