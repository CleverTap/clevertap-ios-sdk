//
//  CTFileDownloaderCustomTemplatesMock.swift
//  CleverTapSDKTests
//
//  Swift replacement for CTFileDownloaderCustomTemplatesMock.h/.m. A lightweight stub of the (now Swift)
//  CTFileDownloader used by the Custom Templates tests: it short-circuits the public entry points so no
//  real network/disk work happens.
//
//  Swift (it used to be ObjC) for the same reason as CTFileDownloaderMock: ObjC can no longer subclass
//  the Swift CTFileDownloader (objc_subclassing_restricted on every class in a non-resilient framework
//  module). A Swift subclass subclasses it via `@testable import`. Kept `@objc` so the ObjC CustomTemplates
//  suites (CTCustomTemplatesManagerTest.m / CTTemplateContextTest.m) can instantiate it through the test
//  target's generated CleverTapSDKTests-Swift.h.

import Foundation
import UIKit
@testable import CleverTapSDK

@objc(CTFileDownloaderCustomTemplatesMock)
class CTFileDownloaderCustomTemplatesMock: CTFileDownloader {

    override func downloadFiles(_ fileURLs: [String], withCompletionBlock completion: (([String: NSNumber]) -> Void)?) {
        completion?([:])
    }

    @objc(isFileAlreadyPresent:)
    func isFileAlreadyPresent(_ url: String) -> Bool {
        return false
    }

    override func clearFileAssets(_ expiredOnly: Bool) {
    }

    override func fileDownloadPath(_ url: String) -> String? {
        return url
    }

    override func loadImage(fromDisk imageURL: String) -> UIImage? {
        return nil
    }
}
