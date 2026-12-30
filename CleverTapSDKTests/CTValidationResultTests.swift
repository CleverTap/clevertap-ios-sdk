//
//  CTValidationResultTests.swift
//  CleverTapSDKTests
//
//  Swift port of CTValidationResultTest.m. Phase 2 runs both suites against the Swift source: this
//  suite reaches it via @testable import (factory methods are non-optional static funcs now), and the
//  kept ObjC suite reaches it via the generated header, exercising the same pinned ObjC selectors.
//

import Testing
import Foundation
@testable import CleverTapSDK

struct CTValidationResultTests {

    // MARK: - resultWithErrorCode:andMessage:  (513...514 -> drop, else warning)

    @Test("error code in warning range yields a warning")
    func resultWithErrorCodeWarningRange() {
        let result = CTValidationResult.resultWithErrorCode(512, andMessage: "warning message")
        #expect(result.outcome == .warning)
        #expect(result.errorCode == 512)
        #expect(result.errorDesc == "warning message")
    }

    @Test("error code 513 yields a drop")
    func resultWithErrorCodeDrop513() {
        let result = CTValidationResult.resultWithErrorCode(513, andMessage: "drop message")
        #expect(result.outcome == .drop)
        #expect(result.errorCode == 513)
    }

    @Test("error code 514 yields a drop")
    func resultWithErrorCodeDrop514() {
        let result = CTValidationResult.resultWithErrorCode(514, andMessage: "drop message 514")
        #expect(result.outcome == .drop)
        #expect(result.errorCode == 514)
    }

    // MARK: - dropWithSubResults:reason:

    @Test("drop with sub-results sets outcome, reason, and aggregates first error code")
    func dropWithSubResultsSetsOutcomeAndReason() {
        let sub1 = CTValidationResult.resultWithErrorCode(513, andMessage: "sub error 1")
        let sub2 = CTValidationResult.resultWithErrorCode(514, andMessage: "sub error 2")
        let result = CTValidationResult.drop(withSubResults: [sub1, sub2], reason: .emptyKey)
        #expect(result.outcome == .drop)
        #expect(result.subResults?.count == 2)
        #expect(result.dropReason == .emptyKey)
        #expect(result.errorCode == 513) // aggregated from first sub-result
    }

    @Test("drop with empty sub-results array")
    func dropWithSubResultsEmptyArray() {
        let result = CTValidationResult.drop(withSubResults: [], reason: .nullEventName)
        #expect(result.outcome == .drop)
        #expect(result.subResults?.count == 0)
    }

    // MARK: - success

    @Test("success outcome is success")
    func successOutcomeIsSuccess() {
        let result = CTValidationResult.success()
        #expect(result.outcome == .success)
    }

    @Test("success error code is zero")
    func successErrorCodeIsZero() {
        let result = CTValidationResult.success()
        #expect(result.errorCode == 0)
    }

    // MARK: - successWithData:

    @Test("success with data sets cleaned data")
    func successWithDataSetsCleanedData() {
        let result = CTValidationResult.success(withData: "cleanValue")
        #expect(result.outcome == .success)
        #expect(result.cleanedData as? String == "cleanValue")
    }

    @Test("success with nil data has success outcome and nil cleaned data")
    func successWithNilData() {
        let result = CTValidationResult.success(withData: nil)
        #expect(result.outcome == .success)
        #expect(isNil(result.cleanedData))
    }

    // MARK: - warningWithCode:message:data:

    @Test("warning with code sets outcome, code, message, and data")
    func warningWithCodeSetsOutcomeAndCode() {
        let result = CTValidationResult.warning(withCode: 520, message: "msg", data: "val")
        #expect(result.outcome == .warning)
        #expect(result.errorCode == 520)
        #expect(result.errorDesc == "msg")
        #expect(result.cleanedData as? String == "val")
    }

    // MARK: - dropWithCode:message:reason:

    @Test("drop with code sets outcome, code, message, reason, and nil data")
    func dropWithCodeSetsOutcomeAndReason() {
        let result = CTValidationResult.drop(withCode: 513, message: "drop", reason: .emptyKey)
        #expect(result.outcome == .drop)
        #expect(result.errorCode == 513)
        #expect(result.errorDesc == "drop")
        #expect(result.dropReason == .emptyKey)
        #expect(isNil(result.cleanedData))
    }

    // MARK: - warningWithSubResults:data:

    @Test("warning with sub-results sets outcome, sub-results, and aggregates first error code")
    func warningWithSubResultsSetsOutcomeAndSubResults() {
        let sub = CTValidationResult.resultWithErrorCode(520, andMessage: "sub warning")
        let result = CTValidationResult.warning(withSubResults: [sub], data: "data")
        #expect(result.outcome == .warning)
        #expect(result.subResults?.count == 1)
        #expect(result.cleanedData as? String == "data")
        #expect(result.errorCode == 520) // aggregated from first sub-result
    }

    // MARK: - shouldDrop

    @Test("shouldDrop is true for a drop outcome")
    func shouldDropDropOutcome() {
        let result = CTValidationResult.drop(withCode: 513, message: "drop", reason: .emptyKey)
        #expect(result.shouldDrop())
    }

    @Test("shouldDrop is false for a warning outcome")
    func shouldDropWarningOutcome() {
        let result = CTValidationResult.resultWithErrorCode(512, andMessage: "warn")
        #expect(!result.shouldDrop())
    }

    @Test("shouldDrop is false for a success outcome")
    func shouldDropSuccessOutcome() {
        let result = CTValidationResult.success()
        #expect(!result.shouldDrop())
    }

    private func isNil(_ value: Any?) -> Bool { value == nil }
}
