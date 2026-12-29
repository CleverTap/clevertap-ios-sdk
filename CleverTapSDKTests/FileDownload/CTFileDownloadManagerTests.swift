//
//  CTFileDownloadManagerTests.swift
//  CleverTapSDKTests
//
//  Swift Testing suite for CTFileDownloadManager (Swift), reached via `@testable import`.
//
//  The manager's callback APIs are bridged to async/await via `withCheckedContinuation`; the two tests
//  that assert the manager does not block (downloadsPending / oneUrlTimeOut) use a small lock-based
//  `ResultBox` so the call is made synchronously and its completion is awaited later. OHHTTPStubs comes in
//  through the test bridging header; the NSFileManager/NSURLSession mocks are Swift (same test module).
//
//  - Nested under the `.serialized` FileDownloadSuites parent: every test shares the on-disk
//    CleverTap_Files directory and the HTTP stub, so they must not interleave. init()/deinit clear the
//    directory and (re)install the shared stub per test — teardown stays synchronous (no async tearDown).
//  - Completion-ordering assertions are a timing property, not a behavioural invariant; this suite asserts
//    the deterministic invariants instead (per-file download counts, final statuses, presence).

import Testing
import Foundation
@testable import CleverTapSDK

extension FileDownloadSuites {

    @Suite(.serialized)
    final class CTFileDownloadManagerTests {

        private let config: CleverTapInstanceConfig
        private let fileDownloadManager: CTFileDownloadManager
        private let helper: CTFileDownloadTestHelper

        private static let filesDirectoryName = "CleverTap_Files" // CLTAP_FILES_DIRECTORY_NAME

        init() {
            helper = CTFileDownloadTestHelper()
            helper.addHTTPStub()
            config = CleverTapInstanceConfig(accountId: "testAccountId", accountToken: "testAccountToken")
            fileDownloadManager = CTFileDownloadManager(config: config)
            Self.clearFilesDirectory()
        }

        deinit {
            helper.removeStub()
            Self.clearFilesDirectory()
        }

        // MARK: - Helpers

        private static var filesDirectoryPath: String {
            let docs = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first ?? ""
            return (docs as NSString).appendingPathComponent(filesDirectoryName)
        }

        private static func clearFilesDirectory() {
            try? FileManager.default.removeItem(atPath: filesDirectoryPath)
        }

        @discardableResult
        private func download(_ urls: [URL]) async -> [String: NSNumber] {
            await withCheckedContinuation { cont in
                fileDownloadManager.downloadFiles(urls) { status in cont.resume(returning: status) }
            }
        }

        @discardableResult
        private func downloadSingle(_ url: URL) async -> Bool {
            await withCheckedContinuation { cont in
                fileDownloadManager.downloadSingleFile(url) { success in cont.resume(returning: success) }
            }
        }

        @discardableResult
        private func deleteFiles(_ urls: [String]) async -> [String: NSNumber] {
            await withCheckedContinuation { cont in
                fileDownloadManager.deleteFiles(urls) { status in cont.resume(returning: status) }
            }
        }

        private func deleteSingle(_ url: URL?) async -> Bool {
            await withCheckedContinuation { cont in
                fileDownloadManager.deleteSingleFile(url) { success in cont.resume(returning: success) }
            }
        }

        @discardableResult
        private func removeAll() async -> [String: NSNumber] {
            await withCheckedContinuation { cont in
                fileDownloadManager.removeAllFiles { status in cont.resume(returning: status) }
            }
        }

        /// Starts an ObjC download synchronously (so it is in flight immediately, as in the ObjC test) and
        /// returns a handle to await its completion later.
        private func startDownload(_ urls: [URL]) -> ResultBox<[String: NSNumber]> {
            let box = ResultBox<[String: NSNumber]>()
            fileDownloadManager.downloadFiles(urls) { status in box.fulfill(status) }
            return box
        }

        // MARK: - Download / presence / filePath

        @Test("downloaded files exist on disk")
        func filesExist() async {
            let urls = helper.generateFileURLs(3)
            await download(urls)
            for url in urls {
                let fileName = "\(UInt(bitPattern: (url.absoluteString as NSString).hash))_\(url.lastPathComponent)"
                let path = (Self.filesDirectoryPath as NSString).appendingPathComponent(fileName)
                #expect(FileManager.default.fileExists(atPath: path))
            }
        }

        @Test("filePath builds the CleverTap_Files path from the URL hash")
        func filePath() {
            let url = URL(string: "https://clevertap.com/ct_test_url_0.png")!
            let fileName = "\(UInt(bitPattern: (url.absoluteString as NSString).hash))_\(url.lastPathComponent)"
            let expected = (Self.filesDirectoryPath as NSString).appendingPathComponent(fileName)
            #expect(fileDownloadManager.filePath(url) == expected)
        }

        @Test("filePath formats the URL hash unsigned, matching the ObjC %lu names for high-bit hashes")
        func filePathUnsignedHash() {
            // ~half of real URLs have an absoluteString whose NSString hash has the high bit set (negative as
            // a Swift Int). The ObjC original formatted it with %lu (unsigned); interpolating the signed Int
            // would emit a leading '-' and change the on-disk filename, re-downloading every such asset after
            // an SDK update. The ct_test_url_* fixtures are all positive-hash, so pin a high-bit URL here.
            // (hashedFileName uses UInt(bitPattern:) for exactly this reason.)
            let url = URL(string: "https://clevertap.com/assets/logo.png")!
            let expectedHash = UInt(bitPattern: (url.absoluteString as NSString).hash)
            let fileName = (fileDownloadManager.filePath(url) as NSString).lastPathComponent
            #expect(fileName == "\(expectedHash)_logo.png")
            #expect(!fileName.hasPrefix("-"))
        }

        @Test("filePath uses NSURL lastPathComponent so a %2F-encoded slash stays one file name")
        func filePathEncodedSlash() {
            // ObjC -[NSURL lastPathComponent] decodes "%2F" and returns "b.png"; Swift's URL.lastPathComponent
            // returns "a/b.png", whose '/' would make filePath point at a non-existent nested dir — the
            // download always fails (and it orphans files the ObjC original wrote as "<hash>_b.png").
            let url = URL(string: "https://clevertap.com/a%2Fb.png")!
            let expectedHash = UInt(bitPattern: (url.absoluteString as NSString).hash)
            let fullPath = fileDownloadManager.filePath(url)
            #expect((fullPath as NSString).lastPathComponent == "\(expectedHash)_b.png")
            #expect(!fullPath.contains("_a/"))
        }

        @Test("isFileAlreadyPresent is true after download")
        func isFileAlreadyPresent() async {
            let urls = helper.generateFileURLs(3)
            await download(urls)
            for url in urls {
                #expect(fileDownloadManager.isFileAlreadyPresent(url))
            }
        }

        // MARK: - Delete

        @Test("deleteFiles removes only the requested files")
        func deleteFilesRemovesRequested() async {
            let urls = helper.generateFileURLs(3)
            await download(urls)

            let toDelete = helper.generateFileURLs(2).map { $0.absoluteString }
            await deleteFiles(toDelete)

            #expect(!fileDownloadManager.isFileAlreadyPresent(urls[0]))
            #expect(!fileDownloadManager.isFileAlreadyPresent(urls[1]))
            #expect(fileDownloadManager.isFileAlreadyPresent(urls[2]))
        }

        @Test("deleteFiles reports success and removes each file")
        func deleteFilesStatus() async {
            let urls = helper.generateFileURLs(3)
            await download(urls)

            var deleteURLs: [String] = []
            for url in urls {
                #expect(fileDownloadManager.isFileAlreadyPresent(url))
                deleteURLs.append(url.absoluteString)
            }
            let status = await deleteFiles(deleteURLs)
            for url in deleteURLs {
                #expect(status[url]?.boolValue == true)
            }
            for url in urls {
                #expect(!fileDownloadManager.isFileAlreadyPresent(url))
            }
        }

        @Test("deleting not-present files still reports success")
        func notExistDeleteFiles() async {
            let urls = helper.generateFileURLStrings(2)
            let status = await deleteFiles(urls)
            for url in urls {
                #expect(status[url]?.boolValue == true)
            }
        }

        @Test("deleteSingleFile removes the file")
        func deleteSingleFile() async {
            let urls = helper.generateFileURLs(1)
            await download(urls)
            #expect(fileDownloadManager.isFileAlreadyPresent(urls[0]))

            let success = await deleteSingle(urls[0])
            #expect(success)
            #expect(!fileDownloadManager.isFileAlreadyPresent(urls[0]))
        }

        @Test("deleteSingleFile fails for nil / empty / last-component-less URLs")
        func deleteSingleFileIncorrectURL() async {
            #expect(await deleteSingle(nil) == false)
            #expect(await deleteSingle(URL(string: "")) == false)
            #expect(await deleteSingle(URL(string: "https://no-url-component.png")) == false)
        }

        // MARK: - downloadFiles callbacks

        @Test("all files report success in the completion status")
        func allFilesDownloadedCallback() async {
            let urls = helper.generateFileURLs(2)
            let status = await download(urls)
            var expected: [String: NSNumber] = [:]
            expected[urls[0].absoluteString] = 1
            expected[urls[1].absoluteString] = 1
            #expect(status == expected)
        }

        @Test("already-downloaded files are not re-downloaded")
        func fileAlreadyDownloaded() async {
            let urls = helper.generateFileURLs(5)
            let subset = [urls[0], urls[1]]

            await download(urls)
            #expect(fileDownloadManager.isFileAlreadyPresent(subset[0]))
            #expect(fileDownloadManager.isFileAlreadyPresent(subset[1]))

            // Request the first two again; they are present, so no new network hit.
            await download(subset)

            #expect(helper.filesDownloaded.count == 5)
            #expect(helper.fileDownloadedCount(subset[0]) == 1)
            #expect(helper.fileDownloadedCount(subset[1]) == 1)
        }

        @Test("downloadFiles does not block and files are absent until it completes")
        func downloadsPending() async {
            let urls = helper.generateFileURLs(5)
            let subset = [urls[0], urls[1]]

            // Kick off the 5-file download synchronously; it runs on the manager's background queue.
            let all = startDownload(urls)
            // Not present yet — the download is in flight.
            #expect(!fileDownloadManager.isFileAlreadyPresent(subset[0]))
            #expect(!fileDownloadManager.isFileAlreadyPresent(subset[1]))

            await download(subset)
            _ = await all.wait()

            // Each unique file is requested exactly once across both calls.
            #expect(helper.filesDownloaded.count == 5)
            #expect(helper.fileDownloadedCount(subset[0]) == 1)
            #expect(helper.fileDownloadedCount(subset[1]) == 1)
        }

        @Test("a 404 among the batch yields failure for that file, success for the rest")
        func requestFailure() async {
            let stub = HTTPStubs.stubRequests(passingTest: { request in
                request.url?.absoluteString.contains("non-existent") ?? false
            }, withStubResponse: { _ in
                HTTPStubsResponse(data: Data(), statusCode: 404, headers: ["Content-Type": "text/plain"])
            })
            defer { HTTPStubs.removeStub(stub) }

            let good = helper.generateFileURLs(2)
            let nonexistentString = "https://non-existent.com/non-existent.png"
            let nonexistent = URL(string: nonexistentString)!
            let urls = [nonexistent] + good

            let status = await download(urls)
            #expect(status[nonexistentString] == 0)
            #expect(status[good[0].absoluteString] == 1)
            #expect(status[good[1].absoluteString] == 1)

            #expect(!fileDownloadManager.isFileAlreadyPresent(nonexistent))
            #expect(fileDownloadManager.isFileAlreadyPresent(good[0]))
            #expect(fileDownloadManager.isFileAlreadyPresent(good[1]))
        }

        @Test("a timing-out URL fails without blocking a concurrent successful batch")
        func downloadFilesOneUrlTimeOut() async {
            let stub = HTTPStubs.stubRequests(passingTest: { request in
                request.url?.absoluteString.contains("timeout") ?? false
            }, withStubResponse: { _ in
                HTTPStubsResponse(error: NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut, userInfo: nil))
                    .responseTime(0.1)
            })
            defer { HTTPStubs.removeStub(stub) }

            let good = helper.generateFileURLs(2)
            let withTimeout = [URL(string: "https://timeout.com/timeout.png")!] + good

            async let timedOutStatus: [String: NSNumber] = download(withTimeout)
            async let goodStatus: [String: NSNumber] = download(good)
            let (s1, s2) = await (timedOutStatus, goodStatus)

            #expect(s1[withTimeout[0].absoluteString] == 0)
            #expect(s1[withTimeout[1].absoluteString] == 1)
            #expect(s1[withTimeout[2].absoluteString] == 1)
            #expect(s2[good[0].absoluteString] == 1)
            #expect(s2[good[1].absoluteString] == 1)
        }

        @Test("downloads exceeding the semaphore timeout all fail")
        func semaphoreTimeout() async {
            let urls = helper.generateFileURLs(15)

            let mockSession = NSURLSessionMock()
            mockSession.delayInterval = 0.3 // longer than the semaphore timeout
            fileDownloadManager.semaphoreTimeout = 0.1
            fileDownloadManager.session = mockSession

            let status = await download(urls)
            for url in urls {
                let value = status[url.absoluteString]
                #expect(value != nil)
                #expect(value?.intValue == 0)
            }
        }

        // MARK: - downloadSingleFile

        @Test("downloadSingleFile re-requests on each call")
        func downloadSingle() async {
            let urls = helper.generateFileURLs(1)
            async let first = downloadSingle(urls[0])
            async let second = downloadSingle(urls[0])
            let (r1, r2) = await (first, second)
            #expect(r1)
            #expect(r2)
            #expect(helper.fileDownloadedCount(urls[0]) == 2)
        }

        @Test("same path component on different hosts downloads two distinct files")
        func downloadSingleSameURLComponentDifferentHost() async {
            let url1 = URL(string: "https://clevertap.com/\(helper.fileURL()).png")!
            let url2 = URL(string: "https://clevertap-1.com/\(helper.fileURL()).png")!

            async let r1 = downloadSingle(url1)
            async let r2 = downloadSingle(url2)
            #expect(await r1)
            #expect(await r2)
            #expect(fileDownloadManager.isFileAlreadyPresent(url1))
            #expect(fileDownloadManager.isFileAlreadyPresent(url2))
            #expect(helper.filesDownloaded.count == 2)
            #expect(fileDownloadManager.filePath(url1) != fileDownloadManager.filePath(url2))
        }

        @Test("downloadSingleFile overwrites an existing file")
        func downloadSingleOverwriteFile() async {
            let url = helper.generateFileURL()

            #expect(await downloadSingle(url))
            #expect(fileDownloadManager.isFileAlreadyPresent(url))
            let firstDate = try? FileManager.default.attributesOfItem(atPath: fileDownloadManager.filePath(url))[.creationDate] as? Date

            #expect(await downloadSingle(url))
            #expect(fileDownloadManager.isFileAlreadyPresent(url))
            let secondDate = try? FileManager.default.attributesOfItem(atPath: fileDownloadManager.filePath(url))[.creationDate] as? Date

            #expect(firstDate != secondDate)
        }

        @Test("downloadSingleFile fails when the directory cannot be created")
        func downloadSingleFileWithCreateDirectoryError() async {
            let original = fileDownloadManager.fileManager
            let mock = NSFileManagerMock()
            fileDownloadManager.fileManager = mock
            defer { fileDownloadManager.fileManager = original }

            mock.createDirectoryError = NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteNoPermission.rawValue, userInfo: nil)
            #expect(await downloadSingle(helper.generateFileURL()) == false)
        }

        @Test("downloadSingleFile fails when an existing file cannot be removed")
        func downloadSingleFileWithFileRemoveError() async {
            let original = fileDownloadManager.fileManager
            let mock = NSFileManagerMock()
            fileDownloadManager.fileManager = mock
            defer { fileDownloadManager.fileManager = original }

            mock.fileExists = true
            mock.removeItemError = NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteNoPermission.rawValue, userInfo: nil)
            #expect(await downloadSingle(helper.generateFileURL()) == false)
        }

        @Test("downloadSingleFile fails when the downloaded file cannot be moved")
        func downloadSingleFileWithFileMoveError() async {
            let original = fileDownloadManager.fileManager
            let mock = NSFileManagerMock()
            fileDownloadManager.fileManager = mock
            defer { fileDownloadManager.fileManager = original }

            mock.moveItemError = NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteNoPermission.rawValue, userInfo: nil)
            #expect(await downloadSingle(helper.generateFileURL()) == false)
        }

        @Test("session timeout configuration matches the SDK constants")
        func timeoutConfiguration() {
            let configuration = fileDownloadManager.session.configuration
            #expect(configuration.timeoutIntervalForRequest == 10)  // CLTAP_REQUEST_TIME_OUT_INTERVAL
            #expect(configuration.timeoutIntervalForResource == 25) // CLTAP_FILE_RESOURCE_TIME_OUT_INTERVAL
        }

        @Test("downloadSingleFile fails and writes nothing on a 404")
        func downloadSingle404() async {
            let stub = HTTPStubs.stubRequests(passingTest: { request in
                request.url?.absoluteString.contains(self.helper.fileURL()) ?? false
            }, withStubResponse: { _ in
                HTTPStubsResponse(data: Data(), statusCode: 404, headers: ["Content-Type": "text/plain"])
            })
            defer { HTTPStubs.removeStub(stub) }

            let url = helper.generateFileURL()
            #expect(await downloadSingle(url) == false)
            #expect(!fileDownloadManager.isFileAlreadyPresent(url))
        }

        @Test("downloadSingleFile fails and writes nothing when the host cannot be found")
        func downloadSingleHostNotFound() async {
            let stub = HTTPStubs.stubRequests(passingTest: { request in
                request.url?.absoluteString.contains(self.helper.fileURL()) ?? false
            }, withStubResponse: { _ in
                HTTPStubsResponse(error: NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotFindHost, userInfo: nil))
            })
            defer { HTTPStubs.removeStub(stub) }

            let url = helper.generateFileURL()
            #expect(await downloadSingle(url) == false)
            #expect(!fileDownloadManager.isFileAlreadyPresent(url))
        }

        // MARK: - removeAllFiles

        @Test("removeAllFiles deletes every downloaded file")
        func removeAllFiles() async {
            let urls = helper.generateFileURLs(3)
            await download(urls)
            var paths: [String] = []
            for url in urls {
                #expect(fileDownloadManager.isFileAlreadyPresent(url))
                paths.append(fileDownloadManager.filePath(url))
            }
            let status = await removeAll()
            for (i, url) in urls.enumerated() {
                #expect(status[paths[i]]?.boolValue == true)
                #expect(!fileDownloadManager.isFileAlreadyPresent(url))
            }
        }

        @Test("removeAllFiles reports empty status when the directory cannot be listed")
        func removeAllFilesContentsOfDirectoryError() async {
            let original = fileDownloadManager.fileManager
            let mock = NSFileManagerMock()
            fileDownloadManager.fileManager = mock
            defer { fileDownloadManager.fileManager = original }

            mock.contentsOfDirectoryError = NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteNoPermission.rawValue, userInfo: nil)
            let status = await removeAll()
            #expect(status.count == 0)
        }

        @Test("removeAllFiles reports failure and keeps files when a file cannot be removed")
        func removeAllFilesRemoveFileError() async {
            let urls = helper.generateFileURLs(3)
            await download(urls)
            var paths: [String] = []
            for url in urls {
                #expect(fileDownloadManager.isFileAlreadyPresent(url))
                paths.append(fileDownloadManager.filePath(url))
            }

            let original = fileDownloadManager.fileManager
            let mock = NSFileManagerMock()
            fileDownloadManager.fileManager = mock
            mock.removeItemError = NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteNoPermission.rawValue, userInfo: nil)

            let status = await removeAll()
            fileDownloadManager.fileManager = original
            for (i, url) in urls.enumerated() {
                #expect(status[paths[i]] == 0)
                #expect(fileDownloadManager.isFileAlreadyPresent(url))
            }
        }
    }
}


/// A one-shot, thread-safe box: `fulfill` may be called from any thread (e.g. an ObjC completion on a
/// background queue); `wait()` suspends until the value arrives (or returns it immediately if already
/// set). Lets a test start an ObjC callback API synchronously and await its result later.
final class ResultBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T?
    private var continuation: CheckedContinuation<T, Never>?

    func fulfill(_ newValue: T) {
        lock.lock()
        if let continuation {
            self.continuation = nil
            lock.unlock()
            continuation.resume(returning: newValue)
        } else {
            value = newValue
            lock.unlock()
        }
    }

    func wait() async -> T {
        await withCheckedContinuation { cont in
            lock.lock()
            if let value {
                lock.unlock()
                cont.resume(returning: value)
            } else {
                continuation = cont
                lock.unlock()
            }
        }
    }
}
