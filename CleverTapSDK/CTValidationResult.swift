//
//  CTValidationResult.swift
//  CleverTapSDK
//
//  Swift replacement for CTValidationResult.h/.m. A validation result value type consumed widely by
//  the SDK's own ObjC (event/profile builders, the validators, CTValidationResultStack, CleverTap,
//  ...), so it stays `@objc public` and every factory/method pins its original ObjC selector.
//
//  Migration notes:
//  - CTValidationOutcome / CTDropReason move to `@objc enum`s; they generate the same NS_ENUM symbols
//    (CTValidationOutcomeDrop, CTDropReasonEmptyKey, ...) into the generated header, and the handful of
//    ObjC .m files that reference them reach it via CTConstants.h (which imports CleverTapSDK-Swift.h).
//  - The ObjC factory class methods become static funcs with @objc(<selector>) pins so existing ObjC
//    callers are unchanged. The class is consumed by the SDK's own ObjC, so it stays `public` and DOES
//    appear in the distributed .swiftinterface; its API only names Foundation + CTValidationErrorCode (the
//    latter already module-visible via CTValidationConfig.h), so no private/internal type leaks into it.
//  - +success was implemented in the .m but only declared in the (Tests) category; it has no non-test
//    SDK caller, so it stays internal here (the Swift test reaches it via @testable) and +Tests is retired.

import Foundation

@objc public enum CTValidationOutcome: Int {
    case success = 0
    case warning = 1
    case drop = 2
}

@objc public enum CTDropReason: Int {
    case nullEventName = 0
    case restrictedEventName = 1
    case discardedEventName = 2
    case emptyKey = 3
    case restrictedMultiValueKey = 4
}

@objc(CTValidationResult)
public final class CTValidationResult: NSObject {

    @objc public var errorCode: Int32 = 0
    @objc public var errorDesc: String?
    @objc public var object: NSObject?

    @objc public var outcome: CTValidationOutcome = .success
    @objc public var dropReason: CTDropReason = .nullEventName
    @objc public var cleanedData: Any?
    @objc public var subResults: [CTValidationResult]?

    // MARK: - Legacy compatibility

    @objc(resultWithErrorCode:andMessage:)
    public static func resultWithErrorCode(_ code: Int32, andMessage message: String) -> CTValidationResult {
        let vr = CTValidationResult()
        vr.errorCode = code
        vr.errorDesc = message
        vr.outcome = (code >= 513 && code <= 514) ? .drop : .warning
        return vr
    }

    // MARK: - Basic creation methods

    // Internal: never part of the public ObjC API (it lived only in the test-only (Tests) category).
    // successWithData(_:) calls it; the Swift test reaches it via @testable import.
    static func success() -> CTValidationResult {
        let result = CTValidationResult()
        result.outcome = .success
        result.errorCode = 0
        return result
    }

    @objc(successWithData:)
    public static func success(withData data: Any?) -> CTValidationResult {
        let result = success()
        result.cleanedData = data
        result.object = data as? NSObject
        return result
    }

    // `code` is `Int32` rather than CTValidationErrorCode: that ObjC enum lives in a Private header the
    // generated CleverTapSDK-Swift.h can't forward-declare, and errorCode is stored as `int` regardless.
    // ObjC callers still pass CTValidationErrorCode values (they convert implicitly).
    @objc(warningWithCode:message:data:)
    public static func warning(withCode code: Int32, message: String?, data: Any?) -> CTValidationResult {
        let result = CTValidationResult()
        result.outcome = .warning
        result.errorCode = code
        result.errorDesc = message
        result.cleanedData = data
        result.object = data as? NSObject
        return result
    }

    @objc(dropWithCode:message:reason:)
    public static func drop(withCode code: Int32, message: String?, reason: CTDropReason) -> CTValidationResult {
        let result = CTValidationResult()
        result.outcome = .drop
        result.errorCode = code
        result.errorDesc = message
        result.dropReason = reason
        result.cleanedData = nil
        return result
    }

    // MARK: - Sub-results methods for nested validation

    @objc(warningWithSubResults:data:)
    public static func warning(withSubResults subResults: [CTValidationResult]?, data: Any?) -> CTValidationResult {
        let result = CTValidationResult()
        result.outcome = .warning
        result.subResults = subResults
        result.cleanedData = data
        result.object = data as? NSObject // For backward compatibility
        if let subResults = subResults, !subResults.isEmpty {
            result.errorCode = subResults[0].errorCode
            result.errorDesc = "\(subResults.count) validation warnings"
        }
        return result
    }

    @objc(dropWithSubResults:reason:)
    public static func drop(withSubResults subResults: [CTValidationResult]?, reason: CTDropReason) -> CTValidationResult {
        let result = CTValidationResult()
        result.outcome = .drop
        result.subResults = subResults
        result.dropReason = reason
        if let subResults = subResults, !subResults.isEmpty {
            result.errorCode = subResults[0].errorCode
            result.errorDesc = "\(subResults.count) validation errors"
        }
        return result
    }

    // MARK: - Helper methods

    @objc public func shouldDrop() -> Bool {
        return outcome == .drop
    }
}
