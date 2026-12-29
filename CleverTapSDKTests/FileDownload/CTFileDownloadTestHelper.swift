//
//  CTFileDownloadTestHelper.swift
//  CleverTapSDKTests
//
//  Swift replacement for CTFileDownloadTestHelper.h/.m — shared helper for the FileDownload tests:
//  OHHTTPStubs setup that serves bundled stub files (and counts hits per URL), deterministic asset-URL
//  generation, and a CTFileDownloader cleanup. Kept `@objc` so the ObjC suites (CTVarTest /
//  CTVarCacheTest / CTVariablesTest) can still drive it via the test target's generated
//  CleverTapSDKTests-Swift.h; the Swift suites use it directly (same module).
//
//  It reaches CTFileDownloader's internal `storageKey(withSuffix:)` / `removeAllAssets(withCompletion:)`
//  (and CTConstants / CTPreferences) through `@testable import` — so CTFileDownloader+Tests.h is no
//  longer needed and was removed.
//

import Foundation
import XCTest
@testable import CleverTapSDK

@objc(CTFileDownloadTestHelper)
class CTFileDownloadTestHelper: NSObject {

    @objc var filesDownloaded: NSMutableDictionary = NSMutableDictionary()

    private var httpStub: HTTPStubsDescriptor?
    private let fileURLTypes = ["txt", "pdf", "png"]

    @objc func fileURL() -> String { "ct_test_url" }

    @objc func fileDownloadedCount(_ url: URL) -> Int32 {
        let key = url.absoluteString
        if let count = filesDownloaded[key] as? NSNumber {
            return count.int32Value
        }
        return -1
    }

    @objc func addHTTPStub() {
        httpStub = HTTPStubs.stubRequests(passingTest: { request in
            request.url?.absoluteString.contains(self.fileURL()) ?? false
        }, withStubResponse: { request in
            let fileString = request.url?.absoluteString ?? ""
            let fileType = (fileString as NSString).pathExtension
            let bundle = Bundle(for: CTFileDownloadTestHelper.self)

            if let count = self.filesDownloaded[fileString] as? NSNumber {
                self.filesDownloaded[fileString] = NSNumber(value: count.intValue + 1)
            } else {
                self.filesDownloaded[fileString] = NSNumber(value: 1)
            }

            if fileType == "txt" {
                return HTTPStubsResponse(fileAtPath: bundle.path(forResource: "sampleTXTStub", ofType: "txt")!,
                                         statusCode: 200, headers: nil)
            } else if fileType == "pdf" {
                return HTTPStubsResponse(fileAtPath: bundle.path(forResource: "samplePDFStub", ofType: "pdf")!,
                                         statusCode: 200, headers: nil)
            } else {
                return HTTPStubsResponse(fileAtPath: bundle.path(forResource: "clevertap-logo", ofType: "png")!,
                                         statusCode: 200, headers: nil)
            }
        })
    }

    @objc func removeStub() {
        if let httpStub {
            HTTPStubs.removeStub(httpStub)
        }
    }

    @objc func generateFileURL() -> URL {
        URL(string: generateFileURLString(at: 0))!
    }

    @objc func generateFileURLs(_ count: Int32) -> [URL] {
        (0..<Int(count)).map { URL(string: generateFileURLString(at: $0))! }
    }

    @objc func generateFileURLString() -> String {
        generateFileURLStrings(1)[0]
    }

    @objc func generateFileURLStrings(_ count: Int32) -> [String] {
        (0..<Int(count)).map { generateFileURLString(at: $0) }
    }

    private func generateFileURLString(at index: Int) -> String {
        let type = index >= 3 ? index % 3 : index
        return "https://clevertap.com/\(fileURL())_\(index).\(fileURLTypes[type])"
    }

    @objc(cleanUpFiles:forTest:)
    func cleanUpFiles(_ fileDownloader: CTFileDownloader, forTest testCase: XCTestCase) {
        CTPreferences.removeObject(forKey: fileDownloader.storageKey(withSuffix: CTConstants.fileUrlsExpiryDict))
        CTPreferences.removeObject(forKey: fileDownloader.storageKey(withSuffix: CTConstants.fileAssetsLastDeletedTs))

        let expectation = testCase.expectation(description: "Wait for remove all assets")
        // Clear all files
        fileDownloader.removeAllAssets(withCompletion: { _ in
            expectation.fulfill()
        })
        testCase.wait(for: [expectation], timeout: 2.0)
    }
}
