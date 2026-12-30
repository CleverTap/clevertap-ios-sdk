//
//  CTFileDownloaderTests.swift
//  CleverTapSDKTests
//
//  Swift Testing suite for CTFileDownloader (Swift), reached via `@testable import`.
//
//  Drives CTFileDownloader through the CTFileDownloaderMock subclass (which intercepts the internal
//  expiry/delete calls with blocks), plus CTPreferences and SDWebImage (legacy-asset cleanup). Callback
//  APIs are bridged to async/await with `withCheckedContinuation` and the shared `ResultBox` (defined in
//  CTFileDownloadManagerTests.swift). Nested under the `.serialized` FileDownloadSuites parent because the
//  file-download suites share the on-disk CleverTap_Files directory, the HTTP stub, and per-account
//  CTPreferences keys; init()/deinit clear that state so no async tearDown is needed.

import Testing
import Foundation
import UIKit
@testable import CleverTapSDK

extension FileDownloadSuites {

    @Suite(.serialized)
    final class CTFileDownloaderTests {

        private let config: CleverTapInstanceConfig
        private var fileDownloader: CTFileDownloaderMock
        private let helper: CTFileDownloadTestHelper

        // CLTAP_* (#defines in CTConstants.h)
        private static let filesDirectoryName = "CleverTap_Files"                               // CLTAP_FILES_DIRECTORY_NAME
        private static let fileExpiryOffset = 60 * 60 * 24 * 7 * 2                               // CLTAP_FILE_EXPIRY_OFFSET (2 weeks)
        private static let urlsExpiryDict = "file_urls_expiry_dict"                              // CLTAP_FILE_URLS_EXPIRY_DICT
        private static let lastDeletedTsKey = "cs_file_assets_last_deleted_timestamp"            // CLTAP_FILE_ASSETS_LAST_DELETED_TS
        private static let csActiveAssets = "cs_inapp_active_assets"                             // CLTAP_PREFS_CS_INAPP_ACTIVE_ASSETS
        private static let csInactiveAssets = "cs_inapp_inactive_assets"                         // CLTAP_PREFS_CS_INAPP_INACTIVE_ASSETS
        private static let csAssetsLastDeletedTs = "cs_inapp_assets_last_deleted_timestamp"      // CLTAP_PREFS_CS_INAPP_ASSETS_LAST_DELETED_TS

        init() {
            helper = CTFileDownloadTestHelper()
            helper.addHTTPStub()
            config = CleverTapInstanceConfig(accountId: "testAccountId", accountToken: "testAccountToken")
            fileDownloader = CTFileDownloaderMock(config: config)
            clearState()
        }

        deinit {
            helper.removeStub()
            clearState()
        }

        // MARK: - Helpers

        private static var filesDirectoryPath: String {
            let docs = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first ?? ""
            return (docs as NSString).appendingPathComponent(filesDirectoryName)
        }

        private func clearState() {
            for suffix in [Self.urlsExpiryDict, Self.lastDeletedTsKey, Self.csActiveAssets, Self.csInactiveAssets, Self.csAssetsLastDeletedTs] {
                CTPreferences.removeObject(forKey: fileDownloader.storageKey(withSuffix: suffix))
            }
            try? FileManager.default.removeItem(atPath: Self.filesDirectoryPath)
        }

        @discardableResult
        private func download(_ urls: [String]) async -> [String: NSNumber] {
            await withCheckedContinuation { cont in
                fileDownloader.downloadFiles(urls) { status in cont.resume(returning: status) }
            }
        }

        /// `urlsExpiry` compared against the persisted preference copy. (`getObjectForKey:` imports as the
        /// single-argument `getObjectForKey(_:)` — `ForKey` stays in the base name, unlike `removeObjectForKey:`.)
        private func urlsExpiryMatchesPersistedPreference() -> Bool {
            let persisted = CTPreferences.getObjectForKey(fileDownloader.storageKey(withSuffix: Self.urlsExpiryDict))
            return fileDownloader.urlsExpiry.isEqual(persisted)
        }

        /// Whether the preference at `suffix` is absent.
        private func preferenceIsNil(_ suffix: String) -> Bool {
            return CTPreferences.getObjectForKey(fileDownloader.storageKey(withSuffix: suffix)) == nil
        }

        // MARK: - Setup / basics

        @Test("setup loads urlsExpiry from cache, else an empty mutable dictionary")
        func setup() {
            let cached: [String: NSNumber] = ["url0": 1, "url1": 1]
            CTPreferences.put(cached, forKey: fileDownloader.storageKey(withSuffix: Self.urlsExpiryDict))

            fileDownloader = CTFileDownloaderMock(config: config)
            #expect(fileDownloader.urlsExpiry.isEqual(to: cached))
            #expect(fileDownloader.urlsExpiry is NSMutableDictionary)

            CTPreferences.removeObject(forKey: fileDownloader.storageKey(withSuffix: Self.urlsExpiryDict))
            fileDownloader = CTFileDownloaderMock(config: config)
            #expect(fileDownloader.urlsExpiry.count == 0)
            #expect(fileDownloader.urlsExpiry is NSMutableDictionary)
        }

        @Test("default file expiry time is the 2-week offset")
        func defaultExpiryTime() {
            #expect(fileDownloader.fileExpiryTime == Double(Self.fileExpiryOffset))
        }

        @Test("isFileAlreadyPresent reflects download state")
        func fileAlreadyPresent() async {
            let urls = helper.generateFileURLStrings(2)
            #expect(!fileDownloader.isFileAlreadyPresent(urls[0], andUpdateExpiryTime: false))
            #expect(!fileDownloader.isFileAlreadyPresent(urls[1], andUpdateExpiryTime: false))

            await download([urls[0]])

            #expect(fileDownloader.isFileAlreadyPresent(urls[0], andUpdateExpiryTime: false))
            #expect(!fileDownloader.isFileAlreadyPresent(urls[1], andUpdateExpiryTime: false))
        }

        @Test("downloadFiles reports an unparseable URL as failed instead of silently dropping it")
        func unparseableURLReportedAsFailed() async {
            let valid = helper.generateFileURLStrings(1)[0]
            let bad = "ht tp://x"               // space in the scheme -> URL(string:) returns nil
            #expect(URL(string: bad) == nil)    // guard: the input really is unparseable

            let status = await download([valid, bad])

            // The unparseable URL must appear in the status as failed (otherwise a caller keyed on the
            // status, e.g. CTVarCache.fileVarsInDownload, would leave its file var stuck).
            #expect(status[bad]?.boolValue == false)
            #expect(status.count == 2)
        }

        @Test("loadImageFromDisk returns an image for an image file")
        func imageLoadedFromDisk() async {
            let urls = helper.generateFileURLStrings(3) // index 2 -> .png
            await download([urls[2]])
            #expect(fileDownloader.loadImage(fromDisk: urls[2]) != nil)
        }

        @Test("loadImageFromDisk returns nil for a non-image file")
        func imageNotLoadedFromDisk() async {
            let urls = helper.generateFileURLStrings(3) // index 0 -> .txt
            await download([urls[0]])
            #expect(fileDownloader.loadImage(fromDisk: urls[0]) == nil)
        }

        @Test("fileDownloadPath returns the CleverTap_Files path once downloaded")
        func fileDownloadPath() async {
            let urls = helper.generateFileURLStrings(1)
            await download(urls)
            let filePath = fileDownloader.fileDownloadPath(urls[0])

            let url = URL(string: urls[0])!
            let documents = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first ?? ""
            let hash = UInt(bitPattern: (urls[0] as NSString).hash)
            let fileName = "\(Self.filesDirectoryName)/\(hash)_\(url.lastPathComponent)"
            let expected = (documents as NSString).appendingPathComponent(fileName)
            #expect(filePath != nil)
            #expect(filePath == expected)
        }

        @Test("fileDownloadPath returns nil when the file is not present")
        func fileDownloadPathNotFound() {
            let urls = helper.generateFileURLStrings(1)
            #expect(fileDownloader.fileDownloadPath(urls[0]) == nil)
        }

        @Test("downloading an empty list completes with an empty status")
        func downloadEmptyUrls() async {
            let status = await download([])
            #expect(status.count == 0)
        }

        // MARK: - Expiry

        @Test("download sets/updates the per-URL expiry timestamp")
        func downloadUpdatesFileExpiryTs() async {
            let ts = Int(Date().timeIntervalSince1970)
            fileDownloader.mockCurrentTimeInterval = ts

            let url = helper.generateFileURLStrings(1)[0]
            #expect(fileDownloader.urlsExpiry[url] == nil)

            await download([url])
            let expiry = ts + Int(fileDownloader.fileExpiryTime)
            #expect((fileDownloader.urlsExpiry[url] as? NSNumber) == NSNumber(value: expiry))

            fileDownloader.mockCurrentTimeInterval = ts + 100
            await download([url])
            #expect((fileDownloader.urlsExpiry[url] as? NSNumber) == NSNumber(value: expiry + 100))
        }

        @Test("download persists the expiry dictionary to preferences")
        func downloadUpdatesFileExpiryCache() async {
            let urls = helper.generateFileURLStrings(2)
            #expect(fileDownloader.urlsExpiry.count == 0)

            let ts = Int(Date().timeIntervalSince1970)
            fileDownloader.mockCurrentTimeInterval = ts
            await download(urls)
            let snapshot = NSDictionary(dictionary: fileDownloader.urlsExpiry)
            #expect(fileDownloader.urlsExpiry.count == 2)
            #expect(urlsExpiryMatchesPersistedPreference())

            fileDownloader.mockCurrentTimeInterval = ts + 100
            await download(urls)
            #expect(!snapshot.isEqual(fileDownloader.urlsExpiry))
            #expect(urlsExpiryMatchesPersistedPreference())
        }

        @Test("download triggers removeInactiveExpiredAssets with the last-deleted timestamp")
        func downloadTriggersRemoveExpired() async {
            let urls = helper.generateFileURLStrings(2)
            let lastDeletedTs = fileDownloader.lastDeletedTimestamp()
            let box = ResultBox<Int>()
            fileDownloader.removeInactiveExpiredAssetsBlock = { box.fulfill($0) }
            await download(urls)
            #expect(await box.wait() == lastDeletedTs)
        }

        @Test("removeInactiveExpiredAssets does nothing when within the expiry window")
        func removeExpiredAssetsNoDeletedFiles() {
            fileDownloader.deleteFilesInvokedBlock = { _ in
                Issue.record("deleteFiles should not be invoked within the expiry window")
            }
            let ts = Int(Date().timeIntervalSince1970)
            let lastDeleted = ts - 1
            fileDownloader.mockCurrentTimeInterval = ts
            fileDownloader.urlsExpiry = NSMutableDictionary(dictionary: ["url0": NSNumber(value: 4)])
            fileDownloader.removeInactiveExpiredAssets(lastDeleted)
            fileDownloader.deleteFilesInvokedBlock = nil
        }

        @Test("removeInactiveExpiredAssets deletes only the expired URLs and prunes their expiry")
        func removeExpiredAssets() async {
            let ts = Int(Date().timeIntervalSince1970)
            fileDownloader.mockCurrentTimeInterval = ts

            let expiredUrl1 = "url0-expired"
            let expiredUrl2 = "url2-expired"

            fileDownloader.deleteFilesInvokedBlock = { urls in
                #expect(Set(urls) == Set([expiredUrl1, expiredUrl2]))
            }
            fileDownloader.urlsExpiry = NSMutableDictionary(dictionary: [
                expiredUrl1: NSNumber(value: ts - 1),
                "url1": NSNumber(value: ts),
                expiredUrl2: NSNumber(value: ts - 60),
                "url3": NSNumber(value: ts + 1),
            ])

            let lastDeleted = ts - Int(fileDownloader.fileExpiryTime) - 1
            await withCheckedContinuation { cont in
                fileDownloader.deleteCompletion = { status in
                    #expect(status[expiredUrl1] != nil)
                    #expect(status[expiredUrl2] != nil)
                    #expect(self.fileDownloader.urlsExpiry.isEqual(to: ["url1": NSNumber(value: ts), "url3": NSNumber(value: ts + 1)]))
                    cont.resume()
                }
                fileDownloader.removeInactiveExpiredAssets(lastDeleted)
            }
            // Clear BOTH hooks: deleteCompletion captures `self`, and the mock (owned by self) retains it —
            // leaving it set is a retain cycle that stops deinit from cleaning the stub/state for later tests.
            fileDownloader.deleteFilesInvokedBlock = nil
            fileDownloader.deleteCompletion = nil
        }

        @Test("updateFilesExpiry refreshes successful URLs and adds new ones, leaving others")
        func updateFilesExpiry() {
            let ts = Int(Date().timeIntervalSince1970)
            fileDownloader.mockCurrentTimeInterval = ts
            let expiry = ts + Int(fileDownloader.fileExpiryTime)
            let previousExpiry = (ts - 100) + Int(fileDownloader.fileExpiryTime)

            let status: [String: NSNumber] = ["url0": 1, "url1": 0, "url2": 0, "url3": 1]
            fileDownloader.urlsExpiry = NSMutableDictionary(dictionary: [
                "url0": NSNumber(value: previousExpiry),
                "url2": NSNumber(value: previousExpiry),
                "url4": NSNumber(value: previousExpiry),
            ])

            fileDownloader.updateFilesExpiry(status)

            let expected: [String: NSNumber] = [
                "url0": NSNumber(value: expiry),
                "url2": NSNumber(value: previousExpiry),
                "url3": NSNumber(value: expiry),
                "url4": NSNumber(value: previousExpiry),
            ]
            #expect(fileDownloader.urlsExpiry.isEqual(to: expected))
        }

        // MARK: - Delete / clear

        @Test("deleteFiles removes the files, prunes expiry, persists it, and bumps last-deleted")
        func deleteFiles() async {
            let ts = Int(Date().timeIntervalSince1970)
            fileDownloader.mockCurrentTimeInterval = ts

            let urls = helper.generateFileURLStrings(3)
            for url in urls { fileDownloader.urlsExpiry[url] = NSNumber(value: ts) }

            #expect(fileDownloader.lastDeletedTimestamp() == ts)
            fileDownloader.mockCurrentTimeInterval = ts + 100

            await withCheckedContinuation { cont in
                fileDownloader.deleteFiles([urls[0], urls[1]]) { status in
                    #expect(status[urls[0]] == 1)
                    #expect(status[urls[1]] == 1)
                    #expect(self.fileDownloader.urlsExpiry.isEqual(to: [urls[2]: NSNumber(value: ts)]))
                    #expect(self.urlsExpiryMatchesPersistedPreference())
                    #expect(self.fileDownloader.lastDeletedTimestamp() == ts + 100)
                    cont.resume()
                }
            }
        }

        @Test("clearFileAssets(expiredOnly) force-removes expired files only")
        func clearExpiredFiles() async {
            let ts = Int(Date().timeIntervalSince1970)
            fileDownloader.mockCurrentTimeInterval = ts
            let urls = helper.generateFileURLStrings(3)
            for i in 1..<urls.count { fileDownloader.urlsExpiry[urls[i]] = NSNumber(value: ts - 1) } // expired
            fileDownloader.urlsExpiry[urls[0]] = NSNumber(value: ts) // not expired

            let removeBox = ResultBox<Int>()
            let deleteBox = ResultBox<[String]>()
            let completionBox = ResultBox<[String: NSNumber]>()
            fileDownloader.removeInactiveExpiredAssetsBlock = { removeBox.fulfill($0) }
            fileDownloader.deleteFilesInvokedBlock = { deleteBox.fulfill($0) }
            fileDownloader.deleteCompletion = { completionBox.fulfill($0) }

            fileDownloader.clearFileAssets(true)

            let expectedForceLastDeleted = (ts - Int(fileDownloader.fileExpiryTime)) - 1
            #expect(await removeBox.wait() == expectedForceLastDeleted)
            #expect(Set(await deleteBox.wait()) == Set([urls[1], urls[2]]))
            // deleteFilesInvokedBlock fires at INVOCATION; also wait for the actual async deletion to
            // COMPLETE (and persist) so a late callback can't race teardown / the next test's state.
            _ = await completionBox.wait()
            fileDownloader.removeInactiveExpiredAssetsBlock = nil
            fileDownloader.deleteFilesInvokedBlock = nil
            fileDownloader.deleteCompletion = nil
        }

        @Test("download then clearFileAssets(false) removes all files and clears expiry")
        func downloadAndClearAllFileAssets() async {
            let ts = Int(Date().timeIntervalSince1970)
            fileDownloader.mockCurrentTimeInterval = ts

            let urls = helper.generateFileURLStrings(3)
            await download(urls)
            #expect(fileDownloader.urlsExpiry.count == 3)

            var paths: [String] = []
            for url in urls {
                #expect(fileDownloader.isFileAlreadyPresent(url, andUpdateExpiryTime: false))
                if let p = fileDownloader.fileDownloadPath(url) { paths.append(p) }
            }

            let lastDeleted = fileDownloader.lastDeletedTimestamp()
            fileDownloader.mockCurrentTimeInterval = lastDeleted + 100

            await withCheckedContinuation { cont in
                fileDownloader.removeAllAssetsCompletion = { status in
                    for path in paths { #expect(status[path] != nil) }
                    for url in urls { #expect(!self.fileDownloader.isFileAlreadyPresent(url, andUpdateExpiryTime: false)) }
                    #expect(self.fileDownloader.urlsExpiry.count == 0)
                    #expect(self.fileDownloader.lastDeletedTimestamp() == lastDeleted + 100)
                    cont.resume()
                }
                fileDownloader.clearFileAssets(false)
            }
            fileDownloader.removeAllAssetsCompletion = nil
        }

        // MARK: - Concurrency / expiry refresh

        @Test("a second download of an in-flight URL still gets its callback; no double download")
        func fileDownloadCallbacksWhenFileIsAlreadyDownloading() async {
            let urls = helper.generateFileURLStrings(3)
            async let first: [String: NSNumber] = download([urls[0], urls[1], urls[2]])
            async let second: [String: NSNumber] = download([urls[0], urls[1]])
            _ = await (first, second)
            #expect(fileDownloader.isFileAlreadyPresent(urls[0], andUpdateExpiryTime: false))
            #expect(fileDownloader.isFileAlreadyPresent(urls[1], andUpdateExpiryTime: false))
            #expect(fileDownloader.isFileAlreadyPresent(urls[2], andUpdateExpiryTime: false))
        }

        @Test("isFileAlreadyPresent(andUpdateExpiryTime: true) refreshes the expiry")
        func fileAlreadyPresentUpdatesFileExpiryTime() async {
            let ts = Int(Date().timeIntervalSince1970)
            fileDownloader.mockCurrentTimeInterval = ts

            let url = helper.generateFileURLStrings(1)[0]
            await download([url])
            let expiry = ts + Int(fileDownloader.fileExpiryTime)
            #expect((fileDownloader.urlsExpiry[url] as? NSNumber) == NSNumber(value: expiry))

            fileDownloader.mockCurrentTimeInterval = ts + 100
            _ = fileDownloader.isFileAlreadyPresent(url, andUpdateExpiryTime: true)
            #expect((fileDownloader.urlsExpiry[url] as? NSNumber) == NSNumber(value: expiry + 100))
        }

        @Test("isFileAlreadyPresent(andUpdateExpiryTime: false) does not refresh the expiry")
        func fileAlreadyPresentDoesNotUpdateFileExpiryTime() async {
            let ts = Int(Date().timeIntervalSince1970)
            fileDownloader.mockCurrentTimeInterval = ts

            let url = helper.generateFileURLStrings(1)[0]
            await download([url])
            let expiry = ts + Int(fileDownloader.fileExpiryTime)
            #expect((fileDownloader.urlsExpiry[url] as? NSNumber) == NSNumber(value: expiry))

            fileDownloader.mockCurrentTimeInterval = ts + 100
            _ = fileDownloader.isFileAlreadyPresent(url, andUpdateExpiryTime: false)
            #expect((fileDownloader.urlsExpiry[url] as? NSNumber) == NSNumber(value: expiry))
        }

        // MARK: - Legacy SDWebImage assets

        @Test("removeLegacyAssets deletes the legacy SDWebImage cache and clears its preferences")
        func removeLegacyAssets() async {
            let urls = [
                "https://clevertap.com/\(helper.fileURL())_0.png",
                "https://clevertap.com/\(helper.fileURL())_1.jpg",
                "https://clevertap.com/\(helper.fileURL())_2.jpeg",
                "https://clevertap.com/\(helper.fileURL())_3.png",
            ]
            CTPreferences.put([urls[0], urls[1]], forKey: fileDownloader.storageKey(withSuffix: Self.csActiveAssets))
            CTPreferences.put([urls[2], urls[3]], forKey: fileDownloader.storageKey(withSuffix: Self.csInactiveAssets))

            let ts = Int(Date().timeIntervalSince1970)
            fileDownloader.mockCurrentTimeInterval = ts
            CTPreferences.put(ts, forKey: fileDownloader.storageKey(withSuffix: Self.csAssetsLastDeletedTs))

            // Seed the legacy SDWebImage disk cache.
            let manager = SDWebImageManager.shared
            await withTaskGroup(of: Void.self) { group in
                for url in urls {
                    group.addTask {
                        await withCheckedContinuation { c in
                            manager.loadImage(with: URL(string: url),
                                              options: .retryFailed,
                                              context: [.storeCacheType: NSNumber(value: SDImageCacheType.disk.rawValue)],
                                              progress: nil) { _, _, _, _, _, _ in c.resume() }
                        }
                    }
                }
            }
            let cache = SDImageCache.shared
            for url in urls { #expect(cache.imageFromDiskCache(forKey: url) != nil) }

            await withCheckedContinuation { cont in
                fileDownloader.removeLegacyAssets {
                    #expect(self.preferenceIsNil(Self.csActiveAssets))
                    #expect(self.preferenceIsNil(Self.csInactiveAssets))
                    #expect(self.preferenceIsNil(Self.csAssetsLastDeletedTs))
                    for url in urls { #expect(cache.imageFromDiskCache(forKey: url) == nil) }
                    cont.resume()
                }
            }
        }
    }
}
