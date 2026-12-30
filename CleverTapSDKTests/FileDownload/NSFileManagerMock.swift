//
//  NSFileManagerMock.swift
//  CleverTapSDKTests
//
//  Swift replacement for NSFileManagerMock.h/.m — a FileManager subclass that injects errors into the
//  file operations CTFileDownloadManager performs, to drive its download error-path tests. Used only by
//  CTFileDownloadManagerTests.swift (same test module), so it is plain `internal` (no @objc).
//

import Foundation

class NSFileManagerMock: FileManager {

    var createDirectoryError: Error?
    var removeItemError: Error?
    var moveItemError: Error?
    var fileExists: Bool = false
    var contentsOfDirectoryError: Error?

    override func fileExists(atPath path: String) -> Bool {
        return fileExists
    }

    override func createDirectory(at url: URL,
                                  withIntermediateDirectories createIntermediates: Bool,
                                  attributes: [FileAttributeKey: Any]?) throws {
        if let createDirectoryError {
            throw createDirectoryError
        }
    }

    override func removeItem(at URL: URL) throws {
        if let removeItemError {
            throw removeItemError
        }
    }

    override func moveItem(at srcURL: URL, to dstURL: URL) throws {
        if let moveItemError {
            throw moveItemError
        }
    }

    override func contentsOfDirectory(at url: URL,
                                      includingPropertiesForKeys keys: [URLResourceKey]?,
                                      options mask: FileManager.DirectoryEnumerationOptions) throws -> [URL] {
        if let contentsOfDirectoryError {
            throw contentsOfDirectoryError
        }
        return try super.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: mask)
    }
}
