//
//  CTFileDownloader.swift
//  CleverTapSDK
//
//  Swift replacement for CTFileDownloader.h/.m. Owns the per-URL expiry bookkeeping on top of
//  CTFileDownloadManager (which does the actual disk download/delete): it downloads a set of file
//  URLs, stamps/refreshes each URL's expiry, persists the expiry dictionary, and periodically sweeps
//  inactive-expired files. Consumed across the SDK's own ObjC (CleverTap, ProductExperiences, InApps).
//
//  Access control / @objc surface:
//  - `@objc public class`: CTFileDownloader is instantiated and called by the SDK's own ObjC
//    (CleverTap.m `initWithConfig:`, CTVarCache / CTInAppDisplayManager / CTTemplateContext /
//    CleverTap+InAppsResponseHandler), and the CocoaPods build surfaces only *public* @objc Swift to
//    the framework's own ObjC — so the class + its 6 public methods + `initWithConfig:` stay public.
//    Its public API exposes only Foundation / CleverTapInstanceConfig types, so nothing private leaks
//    into the distributed .swiftinterface. See [[swift-objc-visibility-pods-vs-xcframework]]. The test
//    double CTFileDownloaderMock subclasses it from the test target via `@testable import`, which relaxes
//    the non-open subclassing/overriding restriction — so `public` (not `open`) is enough and the class
//    is not needlessly left open to SDK consumers. (An ObjC subclass is impossible either way: Swift
//    stamps `objc_subclassing_restricted` on every class in a non-resilient framework module, public or
//    open alike — which is why the Mock had to move from ObjC to Swift.)
//  - Test-support surface, after the Phase-3 cleanup (ObjC `CTFileDownloaderTests.m` retired). The Swift
//    suites reach every internal via `@testable import`, so most internals are now plain `internal` (no
//    `@objc`). What remains ObjC-visible, and why:
//      • `storageKeyWithSuffix:` — `@objc` because `CTFileDownloadTestHelper.m` (ObjC) still calls it (via
//        the trimmed `CTFileDownloader+Tests.h` category). `removeAllAssetsWithCompletion:` likewise (also
//        a mock override, below).
//      • `currentTimeInterval` / `removeInactiveExpiredAssets:` / `deleteFiles:withCompletionBlock:` /
//        `removeAllAssetsWithCompletion:` / `downloadFiles:withCompletionBlock:` stay `@objc dynamic` —
//        the (permanent) Swift test mocks override them. `dynamic`: CTFileDownloader calls four of them on
//        `self` internally; a non-dynamic method is vtable-dispatched there, which can bypass a subclass
//        override — `dynamic` forces objc_msgSend so the mock interception always fires. (This matched the
//        original all-ObjC dispatch; kept robust regardless of mock language.)
//    See [[matchers-objc-pin-cleanup]], [[migration-phase-cadence]], [[objc-mock-subclass-must-go-swift]].
//
//  Migration notes:
//  - ObjC `@synchronized(self)` → `synchronized(self)` (objc_sync_enter/exit on the same object), so the
//    exact mutual exclusion is preserved — including the original's asymmetry (urlsExpiry is read
//    unsynchronized in removeInactiveExpiredAssets, exactly as before).
//  - `urlsExpiry` stays an `NSMutableDictionary` (not a Swift Dictionary): it is reference-shared with
//    the ObjC/Swift tests and persisted/compared as an NSDictionary, and nothing depends on a Swift
//    value copy. Values are NSNumbers wrapping the ObjC `@(long + NSTimeInterval)` doubles, unchanged.
//  - CLTAP_* macros (#defines, Swift-invisible) live in CTConstants.swift (the File Assets / In-App
//    Notifications sections) — referenced as CTConstants.*, not inlined.
//  - `CleverTapLogInternal(level, ...)` is a macro → `logInternal(...)`, mirroring it (format only when
//    the config log level is >= 1; logs at CTLogger debug), same as CTFileDownloadManager.swift.
//  - Malformed URL strings: `URL(string:)` returning nil is skipped / returns nil gracefully, matching
//    CTFileDownloadManager.swift's own nil-URL handling. (The ObjC original fed a nil NSURL straight
//    into the now-Swift manager, which traps on a nil non-optional URL — i.e. it would crash. Valid
//    URLs — every real caller and every test — flow through identically.)
//  - The SDWebImage legacy-asset cleanup stays behind `#if !CLEVERTAP_NO_INAPP_SUPPORT`, which is a
//    Swift active compilation condition in the no-in-app build configs (matching the ObjC `#if`).

import Foundation
import UIKit
import ObjectiveC

#if !CLEVERTAP_NO_INAPP_SUPPORT
import SDWebImage
#endif

@discardableResult
private func synchronized<T>(_ lock: Any, _ body: () -> T) -> T {
    objc_sync_enter(lock)
    defer { objc_sync_exit(lock) }
    return body()
}

@objc public class CTFileDownloader: NSObject {

    private let config: CleverTapInstanceConfig
    var fileDownloadManager: CTFileDownloadManager!
    var urlsExpiry: NSMutableDictionary = NSMutableDictionary()
    var fileExpiryTime: TimeInterval = 0

    @available(*, unavailable)
    public override init() {
        fatalError("init() is unavailable; use initWithConfig:")
    }

    @objc public init(config: CleverTapInstanceConfig) {
        self.config = config
        super.init()
        setup()
    }

    // MARK: - Public

    @objc(downloadFiles:withCompletionBlock:)
    public dynamic func downloadFiles(_ fileURLs: [String],
                                      withCompletionBlock completion: (([String: NSNumber]) -> Void)?) {
        if fileURLs.isEmpty {
            completion?([:])
            return
        }

        let urls = self.fileURLs(fileURLs)
        fileDownloadManager.downloadFiles(urls) { [self] status in
            updateFilesExpiry(status)
            updateFilesExpiryInPreference()

            let lastDeletedTime = lastDeletedTimestamp()
            removeInactiveExpiredAssets(lastDeletedTime)

            completion?(status)
        }
    }

    @objc(isFileAlreadyPresent:andUpdateExpiryTime:)
    public func isFileAlreadyPresent(_ url: String, andUpdateExpiryTime updateExpiryTime: Bool) -> Bool {
        guard let fileUrl = URL(string: url) else { return false }
        let fileExists = fileDownloadManager.isFileAlreadyPresent(fileUrl)

        // For PE File vars when fileExists returns true, we are not calling downloadFiles for existing
        // files so we need to update file expiry time for those existing files.
        if fileExists && updateExpiryTime {
            updateFilesExpiry([url: NSNumber(value: 1)])
            updateFilesExpiryInPreference()
        }
        return fileExists
    }

    @objc(clearFileAssets:)
    public func clearFileAssets(_ expiredOnly: Bool) {
        if expiredOnly {
            // Disregard the last deleted timestamp to force delete the expired files
            // currentTime - lastDeletedTime > self.fileExpiryTime
            let forceLastDeleted = Int((Double(currentTimeInterval()) - fileExpiryTime) - 1)
            removeInactiveExpiredAssets(forceLastDeleted)
        } else {
            removeAllAssets(withCompletion: nil)
        }
    }

    @objc(fileDownloadPath:)
    public func fileDownloadPath(_ url: String) -> String? {
        if isFileAlreadyPresent(url, andUpdateExpiryTime: false) {
            guard let fileURL = URL(string: url) else { return nil }
            return fileDownloadManager.filePath(fileURL)
        } else {
            logInternal("\(self) File \(url) is not present.")
        }
        return nil
    }

    @objc(loadImageFromDisk:)
    public func loadImage(fromDisk imageURL: String) -> UIImage? {
        guard let url = URL(string: imageURL) else { return nil }
        let imagePath = fileDownloadManager.filePath(url)
        if let data = try? Data(contentsOf: URL(fileURLWithPath: imagePath)),
           let image = UIImage(data: data) {
            return image
        }

        logInternal("\(self) Failed to load image from path \(imagePath)")
        return nil
    }

    // MARK: - Private

    private func setup() {
        fileDownloadManager = CTFileDownloadManager.sharedInstance(config: config)
        fileExpiryTime = TimeInterval(CTConstants.fileExpiryOffset)

        #if !CLEVERTAP_NO_INAPP_SUPPORT
        removeLegacyAssets(nil)
        #endif

        synchronized(self) {
            if let cachedUrlsExpiry = CTPreferences.getObjectForKey(storageKey(withSuffix: CTConstants.fileUrlsExpiryDict)) as? NSDictionary {
                urlsExpiry = cachedUrlsExpiry.mutableCopy() as! NSMutableDictionary
            } else {
                urlsExpiry = NSMutableDictionary()
            }
        }

        // Check for expired files and delete them at every start of session.
        let lastDeletedTime = lastDeletedTimestamp()
        removeInactiveExpiredAssets(lastDeletedTime)
    }

    @objc(removeInactiveExpiredAssets:)
    dynamic func removeInactiveExpiredAssets(_ lastDeletedTime: Int) {
        if lastDeletedTime > 0 {
            let currentTime = currentTimeInterval()
            if Double(currentTime - lastDeletedTime) > fileExpiryTime {
                var inactiveUrls: [String] = []
                for case let key as String in urlsExpiry.allKeys {
                    let expiry = Int((urlsExpiry[key] as? NSNumber)?.int64Value ?? 0)
                    if currentTime > expiry {
                        inactiveUrls.append(key)
                    }
                }

                deleteFiles(inactiveUrls, withCompletionBlock: nil)
            }
        }
    }

    @objc(deleteFiles:withCompletionBlock:)
    dynamic func deleteFiles(_ urls: [String], withCompletionBlock completion: (([String: NSNumber]) -> Void)?) {
        fileDownloadManager.deleteFiles(urls) { [self] status in
            removeDeletedFilesFromExpiry(status)
            updateFilesExpiryInPreference()
            updateLastDeletedTimestamp()
            completion?(status)
        }
    }

    @objc(removeAllAssetsWithCompletion:)
    dynamic func removeAllAssets(withCompletion completion: (([String: NSNumber]) -> Void)?) {
        fileDownloadManager.removeAllFiles { [self] status in
            urlsExpiry.removeAllObjects()
            updateFilesExpiryInPreference()
            updateLastDeletedTimestamp()
            completion?(status)
            logInternal("\(self) Remove all files completed with status: \(status)")
        }
    }

    func removeDeletedFilesFromExpiry(_ status: [String: NSNumber]) {
        synchronized(self) {
            for (key, value) in status {
                if value.boolValue {
                    urlsExpiry.removeObject(forKey: key)
                }
            }
        }
    }

    private func fileURLs(_ fileURLs: [String]) -> [URL] {
        var urls = Set<URL>()
        for urlString in fileURLs {
            if let url = URL(string: urlString) {
                urls.insert(url)
            }
        }
        return Array(urls)
    }

    func updateFilesExpiry(_ status: [String: NSNumber]) {
        synchronized(self) {
            let expiry = NSNumber(value: Double(currentTimeInterval()) + fileExpiryTime)
            for (key, value) in status {
                // Update the expiry for urls with success status
                if value.boolValue {
                    urlsExpiry[key] = expiry
                }
            }
        }
    }

    func updateFilesExpiryInPreference() {
        synchronized(self) {
            CTPreferences.put(urlsExpiry, forKey: storageKey(withSuffix: CTConstants.fileUrlsExpiryDict))
        }
    }

    func lastDeletedTimestamp() -> Int {
        return CTPreferences.getIntForKey(storageKey(withSuffix: CTConstants.fileAssetsLastDeletedTs),
                                          withResetValue: currentTimeInterval())
    }

    func updateLastDeletedTimestamp() {
        CTPreferences.put(currentTimeInterval(), forKey: storageKey(withSuffix: CTConstants.fileAssetsLastDeletedTs))
    }

    @objc(storageKeyWithSuffix:)
    func storageKey(withSuffix suffix: String) -> String {
        return "\(config.accountId):\(suffix)"
    }

    @objc dynamic func currentTimeInterval() -> Int {
        return Int(Date().timeIntervalSince1970)
    }

    #if !CLEVERTAP_NO_INAPP_SUPPORT
    func removeLegacyAssets(_ completion: (() -> Void)?) {
        let activeAssetsArray = CTPreferences.getObjectForKey(storageKey(withSuffix: CTConstants.csInAppActiveAssets)) as? [String]
        let inactiveAssetsArray = CTPreferences.getObjectForKey(storageKey(withSuffix: CTConstants.csInAppInactiveAssets)) as? [String]
        var urls = Set<String>()
        if let activeAssetsArray, activeAssetsArray.count > 0 {
            urls.formUnion(activeAssetsArray)
        }
        if let inactiveAssetsArray, inactiveAssetsArray.count > 0 {
            urls.formUnion(inactiveAssetsArray)
        }

        if inactiveAssetsArray == nil && activeAssetsArray == nil {
            return
        }

        let deleteGroup = DispatchGroup()
        let deleteConcurrentQueue = DispatchQueue.global(qos: .default)
        let sdImageCache = SDImageCache.shared
        for url in urls {
            deleteGroup.enter()
            deleteConcurrentQueue.async {
                if sdImageCache.diskImageDataExists(withKey: url) {
                    sdImageCache.removeImage(forKey: url, fromDisk: true) {
                        deleteGroup.leave()
                    }
                } else {
                    deleteGroup.leave()
                }
            }
        }

        deleteGroup.notify(queue: deleteConcurrentQueue) { [self] in
            CTPreferences.removeObject(forKey: storageKey(withSuffix: CTConstants.csInAppActiveAssets))
            CTPreferences.removeObject(forKey: storageKey(withSuffix: CTConstants.csInAppInactiveAssets))
            CTPreferences.removeObject(forKey: storageKey(withSuffix: CTConstants.csInAppAssetsLastDeletedTs))
            completion?()
        }
    }
    #endif

    private func logInternal(_ message: @autoclosure () -> String) {
        let level = Int32(config.logLevel.rawValue)
        if level >= 1 {
            CTLogger.logWithLevel(level, type: CTLogType.debug.rawValue, message: message())
        }
    }
}
