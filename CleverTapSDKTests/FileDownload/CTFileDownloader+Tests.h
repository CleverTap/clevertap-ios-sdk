//
//  CTFileDownloader+Tests.h
//  CleverTapSDK
//
//  Created by Nikola Zagorchev on 23.06.24.
//  Copyright © 2024 CleverTap. All rights reserved.
//

#ifndef CTFileDownloader_Tests_h
#define CTFileDownloader_Tests_h

// CTFileDownloader is a Swift class; its @objc interface comes from the generated header.
#if __has_include(<CleverTapSDK/CleverTapSDK-Swift.h>)
#import <CleverTapSDK/CleverTapSDK-Swift.h>
#elif __has_include("CleverTapSDK-Swift.h")
#import "CleverTapSDK-Swift.h"
#endif

// Internal CTFileDownloader (Swift) surface still called from ObjC test code — now only
// CTFileDownloadTestHelper.m's cleanUpFiles:. Everything else the Swift suites reach via
// `@testable import`, so only what ObjC still calls is declared here (and kept `@objc` on the Swift side).
@interface CTFileDownloader(Tests)

- (NSString *)storageKeyWithSuffix:(NSString *)suffix;
- (void)removeAllAssetsWithCompletion:(void(^)(NSDictionary<NSString *, NSNumber *> *status))completion;

@end

#endif /* CTFileDownloader_Tests_h */
