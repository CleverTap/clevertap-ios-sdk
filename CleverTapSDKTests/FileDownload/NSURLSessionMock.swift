//
//  NSURLSessionMock.swift
//  CleverTapSDKTests
//
//  Swift replacement for NSURLSessionMock.h/.m — a URLSession whose download task never succeeds in time
//  (it fires a timeout error after `delayInterval`), used to exercise CTFileDownloadManager's
//  concurrency-semaphore timeout path. Used only by CTFileDownloadManagerTests.swift (same test module),
//  so plain `internal` (no @objc).
//
//  `@unchecked Sendable` is restated because URLSession / URLSessionDownloadTask declare it and Swift
//  requires subclasses to restate it. The `super.init()` in the task mock hits a deprecation warning:
//  URLSessionDownloadTask has no non-deprecated designated initializer — constructing one directly is
//  exactly what a mock must do (the deprecation steers *production* code to the factory methods), and the
//  ObjC original did the same `[super init]`. Left intentionally.
//

import Foundation

final class NSURLSessionMock: URLSession, @unchecked Sendable {

    var delayInterval: TimeInterval = 0

    override func downloadTask(with url: URL,
                               completionHandler: @escaping (URL?, URLResponse?, Error?) -> Void) -> URLSessionDownloadTask {
        return NSURLSessionDownloadTaskMock(completionHandler: completionHandler, delayInterval: delayInterval)
    }
}

final class NSURLSessionDownloadTaskMock: URLSessionDownloadTask, @unchecked Sendable {

    private let completionHandler: (URL?, URLResponse?, Error?) -> Void
    private let delayInterval: TimeInterval

    init(completionHandler: @escaping (URL?, URLResponse?, Error?) -> Void, delayInterval: TimeInterval) {
        self.completionHandler = completionHandler
        self.delayInterval = delayInterval
        super.init()
    }

    override func resume() {
        DispatchQueue.main.asyncAfter(deadline: .now() + delayInterval) { [completionHandler] in
            completionHandler(nil, nil, NSError(domain: "MockErrorDomain",
                                                code: -1001,
                                                userInfo: [NSLocalizedDescriptionKey: "Timeout"]))
        }
    }
}
