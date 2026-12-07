//
//  CTFileDownloadManager.swift
//  CleverTapSDK
//
//  Swift replacement for CTFileDownloadManager.h/.m. Downloads a set of file URLs into a
//  "CleverTap_Files" directory under Documents — de-duplicating in-flight downloads, bounding
//  concurrency with a semaphore, reporting per-URL success — plus presence / path / delete /
//  remove-all. Consumed by CTFileDownloader (still ObjC).
//
//  Access control:
//  - `@objc public final class`: CTFileDownloader (ObjC, same framework) builds it via
//    `sharedInstanceWithConfig:`, and the CocoaPods build surfaces only *public* @objc Swift to the
//    framework's own ObjC, so it must be public. Its public API exposes only Foundation /
//    CleverTapInstanceConfig types, so nothing private leaks into the distributed .swiftinterface.
//    See [[swift-objc-visibility-pods-vs-xcframework]].
//  - The test-only surface (session / fileManager / semaphoreTimeout / init(config:) /
//    downloadSingleFile / deleteSingleFile) is plain `internal`: the Swift tests reach it via
//    `@testable import`. It carried `@objc` pins for the ObjC test, which has since been retired
//    (Phase 3); with no ObjC consumer left, the pins were dropped. The internal callers are all
//    Swift-to-Swift.
//
//  Migration notes:
//  - ⚠️ Filenames use `-[NSString hash]` (NOT Swift's randomized `String.hashValue`) in its UNSIGNED
//    decimal form, to stay byte-identical to the ObjC `%lu` names. A different filename would make an
//    SDK update miss every already-downloaded file on disk. See hashedFileName(for:).
//  - ObjC `@synchronized(obj)` → `synchronized(obj)` (objc_sync_enter/exit on the same object), so the
//    exact mutual exclusion is preserved (on `self` for the in-progress maps; on each status dict).
//  - The in-progress maps are plain Swift collections (private, no ObjC consumer); the per-call status
//    dictionaries stay NSMutableDictionary (reference semantics across the concurrent queues) and are
//    bridged to `[String: NSNumber]` at the completion boundary.
//  - CLTAP_* macros (#defines, Swift-invisible) are inlined with their CTConstants.h values.
//  - `CleverTapLogInternal(level, ...)` is a macro → `logInternal(...)`, which mirrors it (format only
//    when the config log level is >= 1; logs at CTLogger debug).

import Foundation
import ObjectiveC

@discardableResult
private func synchronized<T>(_ lock: Any, _ body: () -> T) -> T {
    objc_sync_enter(lock)
    defer { objc_sync_exit(lock) }
    return body()
}

@objc public final class CTFileDownloadManager: NSObject {

    private let config: CleverTapInstanceConfig
    private let documentsDirectory: String
    private var downloadInProgressUrls: Set<URL> = []
    private var downloadInProgressHandlers: [URL: [(URL, Bool) -> Void]] = [:]

    var session: URLSession
    var fileManager: FileManager
    var semaphoreTimeout: TimeInterval

    // CLTAP_* (#defines in CTConstants.h)
    private static let filesDirectoryName = "CleverTap_Files"     // CLTAP_FILES_DIRECTORY_NAME
    private static let requestTimeout: TimeInterval = 10          // CLTAP_REQUEST_TIME_OUT_INTERVAL
    private static let resourceTimeout: TimeInterval = 25         // CLTAP_FILE_RESOURCE_TIME_OUT_INTERVAL
    private static let maxConcurrency = 10                        // CLTAP_FILE_MAX_CONCURRENCY_COUNT

    private static var shared: CTFileDownloadManager?
    private static let sharedLock = NSLock()

    @objc(sharedInstanceWithConfig:)
    public static func sharedInstance(config: CleverTapInstanceConfig) -> CTFileDownloadManager {
        sharedLock.lock()
        defer { sharedLock.unlock() }
        if let existing = shared { return existing }
        let instance = CTFileDownloadManager(config: config)
        shared = instance
        return instance
    }

    @available(*, unavailable)
    public override init() {
        fatalError("init() is unavailable; use sharedInstanceWithConfig: or initWithConfig:")
    }

    init(config: CleverTapInstanceConfig) {
        self.config = config
        let documents = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first ?? ""
        self.documentsDirectory = (documents as NSString).appendingPathComponent(Self.filesDirectoryName)

        let sc = URLSessionConfiguration.default
        sc.timeoutIntervalForRequest = Self.requestTimeout
        sc.timeoutIntervalForResource = Self.resourceTimeout
        // Timeout of (resource timeout + 5) seconds for acquiring the semaphore.
        self.semaphoreTimeout = Self.resourceTimeout + 5

        self.session = URLSession(configuration: sc)
        self.fileManager = FileManager.default
        super.init()
    }

    // MARK: - Public methods

    @objc(downloadFiles:withCompletionBlock:)
    public func downloadFiles(_ urls: [URL],
                              withCompletionBlock completion: @escaping ([String: NSNumber]) -> Void) {
        let group = DispatchGroup()
        let concurrentQueue = DispatchQueue.global(qos: .default)
        let semaphore = DispatchSemaphore(value: Self.maxConcurrency)
        let filesDownloadStatus = NSMutableDictionary()

        for url in urls {
            group.enter()

            if semaphore.wait(timeout: .now() + semaphoreTimeout) == .timedOut {
                synchronized(filesDownloadStatus) {
                    filesDownloadStatus[url.absoluteString] = NSNumber(value: 0)
                }
                group.leave()
                continue // Proceed to next URL
            }

            var isAlreadyDownloading = false
            synchronized(self) {
                isAlreadyDownloading = downloadInProgressUrls.contains(url)
                if isAlreadyDownloading {
                    // Already in progress: queue this completion to be called when the file is downloaded.
                    let handler: (URL, Bool) -> Void = { completedURL, success in
                        synchronized(filesDownloadStatus) {
                            filesDownloadStatus[completedURL.absoluteString] = NSNumber(value: success)
                        }
                        group.leave()
                        semaphore.signal() // Signal that a slot is free
                    }
                    downloadInProgressHandlers[url, default: []].append(handler)
                }
            }
            if isAlreadyDownloading { continue }

            // Download the file only when it is not already present.
            if !isFileAlreadyPresent(url) {
                synchronized(self) {
                    downloadInProgressUrls.insert(url)
                }
                concurrentQueue.async {
                    self.downloadSingleFile(url) { success in
                        synchronized(filesDownloadStatus) {
                            filesDownloadStatus[url.absoluteString] = NSNumber(value: success)
                        }
                        // Call the other queued completion handlers for this url, if any.
                        var handlers: [(URL, Bool) -> Void] = []
                        synchronized(self) {
                            handlers = self.downloadInProgressHandlers[url] ?? []
                            self.downloadInProgressHandlers.removeValue(forKey: url)
                            self.downloadInProgressUrls.remove(url)
                        }
                        for handler in handlers { handler(url, success) }

                        group.leave()
                        semaphore.signal() // Signal that a slot is free
                    }
                }
            } else {
                synchronized(filesDownloadStatus) {
                    // Already present → success.
                    filesDownloadStatus[url.absoluteString] = NSNumber(value: 1)
                }
                group.leave()
                semaphore.signal() // Signal that a slot is free
            }
        }

        group.notify(queue: concurrentQueue) {
            // Callback when all files are downloaded with their success status.
            completion((filesDownloadStatus as? [String: NSNumber]) ?? [:])
        }
    }

    @objc(isFileAlreadyPresent:)
    public func isFileAlreadyPresent(_ url: URL) -> Bool {
        fileManager.fileExists(atPath: filePath(url))
    }

    @objc(filePath:)
    public func filePath(_ url: URL) -> String {
        (documentsDirectory as NSString).appendingPathComponent(hashedFileName(for: url))
    }

    @objc(deleteFiles:withCompletionBlock:)
    public func deleteFiles(_ urls: [String],
                            withCompletionBlock completion: @escaping ([String: NSNumber]) -> Void) {
        let filesDeleteStatus = NSMutableDictionary()

        if urls.isEmpty {
            completion([:])
            return
        }

        let deleteGroup = DispatchGroup()
        let deleteQueue = DispatchQueue.global(qos: .default)
        for urlString in urls {
            guard let url = URL(string: urlString) else { continue }
            // Delete the file only when it is present.
            if isFileAlreadyPresent(url) {
                deleteGroup.enter()
                deleteQueue.async {
                    self.deleteSingleFile(url) { success in
                        synchronized(filesDeleteStatus) {
                            filesDeleteStatus[urlString] = NSNumber(value: success)
                        }
                        deleteGroup.leave()
                    }
                }
            } else {
                synchronized(filesDeleteStatus) {
                    // Already not present → success.
                    filesDeleteStatus[url.absoluteString] = NSNumber(value: 1)
                }
            }
        }
        deleteGroup.notify(queue: deleteQueue) {
            completion((filesDeleteStatus as? [String: NSNumber]) ?? [:])
        }
    }

    @objc(removeAllFilesWithCompletionBlock:)
    public func removeAllFiles(withCompletionBlock completion: @escaping ([String: NSNumber]) -> Void) {
        let deleteGroup = DispatchGroup()
        let deleteQueue = DispatchQueue.global(qos: .default)
        let filesDeleteStatus = NSMutableDictionary()
        let path = URL(fileURLWithPath: documentsDirectory)

        let files: [URL]
        do {
            files = try fileManager.contentsOfDirectory(at: path,
                                                        includingPropertiesForKeys: nil,
                                                        options: .skipsHiddenFiles)
        } catch {
            logInternal("\(self) Failed to get contents of directory \(path) - \(error)")
            completion([:])
            return
        }

        for file in files {
            deleteGroup.enter()
            deleteQueue.async {
                var success = true
                do {
                    try self.fileManager.removeItem(at: file)
                } catch {
                    success = false
                    self.logInternal("\(self) Failed to remove file \(file.absoluteString) - \(error)")
                }
                synchronized(filesDeleteStatus) {
                    filesDeleteStatus[file.path] = NSNumber(value: success)
                }
                deleteGroup.leave()
            }
        }
        deleteGroup.notify(queue: deleteQueue) {
            completion((filesDeleteStatus as? [String: NSNumber]) ?? [:])
        }
    }

    // MARK: - Private / test-only methods

    func downloadSingleFile(_ url: URL, completed completedBlock: @escaping (Bool) -> Void) {
        let downloadTask = session.downloadTask(with: url) { [self] location, response, error in
            if let error = error {
                logInternal("\(self) Error downloading file: \(url) - \(error)")
                completedBlock(false)
                return
            }

            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            if statusCode != 200 {
                logInternal("HTTP Error: \(statusCode) for file: \(url)")
                completedBlock(false)
                return
            }

            guard let location = location else {
                completedBlock(false)
                return
            }

            let fileManager = self.fileManager
            if !fileManager.fileExists(atPath: documentsDirectory) {
                do {
                    try fileManager.createDirectory(at: URL(fileURLWithPath: documentsDirectory),
                                                    withIntermediateDirectories: true,
                                                    attributes: nil)
                } catch {
                    logInternal("Error creating documents folder: \(error)")
                    completedBlock(false)
                    return
                }
            }

            let destinationURL = URL(fileURLWithPath: filePath(url))
            // Remove any existing file at the destination before moving.
            if fileManager.fileExists(atPath: destinationURL.path) {
                do {
                    try fileManager.removeItem(at: destinationURL)
                } catch {
                    logInternal("Error removing file at destination: \(error)")
                    completedBlock(false)
                    return
                }
            }
            // Move the downloaded file from its temporary location into the documents directory.
            do {
                try fileManager.moveItem(at: location, to: destinationURL)
            } catch {
                logInternal("File Error: \(error.localizedDescription) for file: \(url)")
                completedBlock(false)
                return
            }
            completedBlock(true)
        }
        downloadTask.resume()
    }

    func deleteSingleFile(_ url: URL?, completed completedBlock: @escaping (Bool) -> Void) {
        guard let url = url, !url.lastPathComponent.isEmpty else {
            completedBlock(false)
            return
        }

        let path = filePath(url)
        do {
            try fileManager.removeItem(atPath: path)
            completedBlock(true)
        } catch {
            logInternal("\(self) Failed to remove file \(url) - \(error)")
            completedBlock(false)
        }
    }

    private func hashedFileName(for url: URL) -> String {
        // `-[NSString hash]` (stable, process-independent) formatted as the ObjC `%lu` unsigned value —
        // must match the ObjC original so existing on-disk files keep resolving across the migration.
        let hashValue = UInt(bitPattern: (url.absoluteString as NSString).hash)
        return "\(hashValue)_\(url.lastPathComponent)"
    }

    private func logInternal(_ message: @autoclosure () -> String) {
        let level = Int32(config.logLevel.rawValue)
        if level >= 1 {
            CTLogger.logWithLevel(level, type: CTLogType.debug.rawValue, message: message())
        }
    }
}
