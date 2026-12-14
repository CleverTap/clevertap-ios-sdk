//
//  Use this file to import your target's public headers that you would like to expose to Swift.
//
// CleverTapInternal.h provides access to the sessionManager property and other
// internal CleverTap additions used by the test suite.
// Pattern B: Test targets (binary wrappers) are permitted to use bridging headers,
// unlike framework targets. Import private SDK headers directly here so Swift
// test files can access internal types without importing the private module.
#import "CleverTapInternal.h"
#import "CTConstants.h"
#import "CTValidationConfig.h"

// Native Display. CTNdFCManagerTests.swift drives the managers through NdHelper, and calls the
// evaluation manager's batch header method. That method takes a CTQueueType. CTQueueType.h comes in
// with CTAttachToBatchHeaderDelegate.h.
#import "CTImpressionManager.h"
#import "CTInAppTriggerManager.h"
#import "CTAttachToBatchHeaderDelegate.h"
#import "NdHelper.h"

// ObjC test helpers that CTLimitsMatcherTests.swift drives. CTLimitsMatcher / CTLimitAdapter are
// Swift and come in via @testable import.
#import "CTClockMock.h"
#import "InAppHelper.h"

// Types CTTriggersMatcherTests.swift builds its data store from. CTTriggersMatcher / CTEventAdapter
// are Swift and come in via @testable import.
#import "CTLocalDataStore.h"
#import "CTDeviceInfo.h"
#import "CTDispatchQueueManager.h"

// CTFileDownloadManagerTests.swift / CTFileDownloaderTests.swift drive CTFileDownloadManager /
// CTFileDownloader (Swift — via @testable import). The shared test helper and the NSFileManager /
// NSURLSession mocks are Swift now too (same test module — no import needed here). OHHTTPStubs (ObjC) is
// still used to stub the network, by both the Swift helper and the manager test, so its headers stay.
#import "CleverTapInstanceConfig.h"
#import <OHHTTPStubs/HTTPStubs.h>
#import <OHHTTPStubs/HTTPStubsResponse.h>

// CTFileDownloaderTests.swift drives CTFileDownloader (now Swift) via @testable import — it reaches the
// internal members directly, so CTFileDownloader+Tests.h is NOT imported here (doing so would re-declare
// those members through the category and make every use ambiguous for Swift). The ObjC suite still
// imports +Tests.h directly. The CTFileDownloaderMock Swift subclass needs no import (same test module).
// CTPreferences and SDWebImage are used for the legacy-asset cleanup assertions.
#import "CTPreferences.h"
#import <SDWebImage/SDImageCache.h>
#import <SDWebImage/SDWebImageManager.h>
