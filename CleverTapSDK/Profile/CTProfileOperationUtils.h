//
//  CTProfileOperationUtils.h
//  CleverTapSDK
//
//  Copyright © 2026 CleverTap. All rights reserved.
//
//  Extracted from CTProfileChangeTracker.h so the small, dependency-free utility can be exposed to
//  the Swift side of the framework (CTDataFlattener.swift uses +processDatePrefixes:) without pulling
//  the whole CTProfileChangeTracker header — and its transitive deps — into the module's public
//  surface. CTProfileChangeTracker.h re-imports this header, so existing ObjC importers are unaffected.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface CTProfileOperationUtils : NSObject
+ (BOOL)isDeleteMarker:(id)value;
+ (id)processDatePrefixes:(id)value;
@end

NS_ASSUME_NONNULL_END
