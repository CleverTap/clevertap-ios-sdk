//
//  CTDataFlattenerTests.swift
//  CleverTapSDKTests
//
//  Swift port of CTDataFlattenerTest.m. During the Phase-1 migration both suites run against the
//  still-ObjC CTDataFlattener (reached via the test bridging header); Phase 2 points them at the
//  Swift source. CTDataFlattener.flatten(_:) is a class method that collapses a nested dictionary
//  into dot-notation keys and routes string/array values through CTProfileOperationUtils
//  .processDatePrefixes (so "$D_1000" becomes 1000).
//

import Testing
import Foundation
@testable import CleverTapSDK

struct CTDataFlattenerTests {

    @Test("empty dictionary returns empty")
    func emptyDictReturnsEmpty() {
        let result = CTDataFlattener.flatten([:])
        #expect(result.count == 0)
    }

    @Test("flat dictionary with a number stays flat")
    func flatDictWithNumber() {
        let result = CTDataFlattener.flatten(["age": 30])
        #expect(result["age"] as? Int == 30)
        #expect(result.count == 1)
    }

    @Test("nested dictionary uses dot notation")
    func nestedDictUsesDotNotation() {
        let result = CTDataFlattener.flatten(["user": ["name": "Alice"]])
        #expect(result["user.name"] as? String == "Alice")
        #expect(!result.keys.contains("user"))
    }

    @Test("deeply nested dictionary uses dot notation")
    func deeplyNestedUsesDotNotation() {
        let result = CTDataFlattener.flatten(["a": ["b": ["c": 1]]])
        #expect(result["a.b.c"] as? Int == 1)
        #expect(result.count == 1)
    }

    @Test("NSNull value is skipped")
    func nsNullValueIsSkipped() {
        let result = CTDataFlattener.flatten(["k": NSNull()])
        #expect(result.count == 0)
    }

    @Test("mixed types exercise each branch")
    func mixedTypesHandlesEachBranch() {
        let result = CTDataFlattener.flatten([
            "num": 42,
            "nullVal": NSNull(),
            "nested": ["x": 99]
        ])
        #expect(result["num"] as? Int == 42)
        #expect(!result.keys.contains("nullVal"))
        #expect(result["nested.x"] as? Int == 99)
        #expect(!result.keys.contains("nested"))
    }

    @Test("string value is included in result")
    func stringValueIncludesInResult() {
        let result = CTDataFlattener.flatten(["name": "Alice"])
        #expect(result["name"] as? String == "Alice")
    }

    @Test("array value is included in result")
    func arrayValueIncludesInResult() {
        let result = CTDataFlattener.flatten(["tags": ["a", "b"]])
        #expect(result["tags"] as? [String] == ["a", "b"])
    }

    @Test("date-prefixed string value is processed")
    func dateStringValueProcessesDatePrefix() {
        // "$D_" strings are converted by CTProfileOperationUtils.processDatePrefixes.
        let result = CTDataFlattener.flatten(["dob": "$D_1000"])
        #expect(result["dob"] as? Int == 1000)
    }

    @Test("array with a date-prefixed string is processed element-wise")
    func arrayWithDateStringProcessesDatePrefixes() {
        let result = CTDataFlattener.flatten(["dates": ["$D_2000", "plain"]])
        let dates = result["dates"] as? [Any]
        #expect(dates?.count == 2)
        #expect(dates?[0] as? Int == 2000)
        #expect(dates?[1] as? String == "plain")
    }

    @Test("multiple flat keys are all returned")
    func multipleFlatKeysReturnsAll() {
        let result = CTDataFlattener.flatten(["a": 1, "b": "two", "c": 3.0])
        #expect(result.count == 3)
        #expect(result["a"] as? Int == 1)
        #expect(result["b"] as? String == "two")
    }
}
