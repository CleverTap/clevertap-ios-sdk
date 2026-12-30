//
//  CTFileDownloaderMock.swift
//  CleverTapSDKTests
//
//  Swift replacement for CTFileDownloaderMock.h/.m. A test double over the (now Swift) CTFileDownloader
//  that fakes "current time" and exposes hooks to observe/append to the internal download / delete /
//  remove-all / expiry-sweep callbacks.
//
//  Why Swift (it used to be ObjC): once CTFileDownloader became a Swift class, ObjC can no longer
//  subclass it — Swift stamps `objc_subclassing_restricted` on the generated header for every class in a
//  non-resilient framework module, regardless of open/public (verified: an ObjC subclass of either fails
//  to compile). A Swift subclass in the test target sidesteps this via `@testable import`, which also
//  grants access to CTFileDownloader's `internal` members and lets us override its non-open methods.
//  The overridden methods are `dynamic` on CTFileDownloader, so interception fires even for the calls
//  CTFileDownloader makes on `self` internally. The class stays `@objc` so the ObjC suite
//  (CTFileDownloaderTests.m) can still drive it via the test target's generated CleverTapSDKTests-Swift.h.

import Foundation
@testable import CleverTapSDK

@objc(CTFileDownloaderMock)
class CTFileDownloaderMock: CTFileDownloader {

    @objc var mockCurrentTimeInterval: Int = 0
    @objc var removeInactiveExpiredAssetsBlock: ((Int) -> Void)?
    @objc var deleteCompletion: (([String: NSNumber]) -> Void)?
    @objc var deleteFilesInvokedBlock: (([String]) -> Void)?
    @objc var removeAllAssetsCompletion: (([String: NSNumber]) -> Void)?
    @objc var downloadCompletion: (([String: NSNumber]) -> Void)?

    override func currentTimeInterval() -> Int {
        if mockCurrentTimeInterval != 0 {
            return mockCurrentTimeInterval
        }
        return super.currentTimeInterval()
    }

    override func removeInactiveExpiredAssets(_ lastDeletedTime: Int) {
        removeInactiveExpiredAssetsBlock?(lastDeletedTime)
        super.removeInactiveExpiredAssets(lastDeletedTime)
    }

    override func deleteFiles(_ urls: [String], withCompletionBlock completion: (([String: NSNumber]) -> Void)?) {
        deleteFilesInvokedBlock?(urls)
        super.deleteFiles(urls) { status in
            completion?(status)
            self.deleteCompletion?(status)
        }
    }

    override func removeAllAssets(withCompletion completion: (([String: NSNumber]) -> Void)?) {
        super.removeAllAssets(withCompletion: { status in
            completion?(status)
            self.removeAllAssetsCompletion?(status)
        })
    }

    override func downloadFiles(_ fileURLs: [String], withCompletionBlock completion: (([String: NSNumber]) -> Void)?) {
        super.downloadFiles(fileURLs) { status in
            completion?(status)
            self.downloadCompletion?(status)
        }
    }
}
