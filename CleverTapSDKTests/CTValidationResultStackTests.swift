//
//  CTValidationResultStackTests.swift
//  CleverTapSDKTests
//
//  Swift port of CTValidationResultStackTest.m. During Phase 1 both suites run against the still-ObjC
//  CTValidationResultStack: the class + the (Tests) category (private pendingValidationResults/config)
//  come via the test bridging header, while CTValidationResult is already Swift (via @testable import).
//  The stack is capped at 50 with FIFO eviction.
//

import Testing
import Foundation
@testable import CleverTapSDK

struct CTValidationResultStackTests {

    let config: CleverTapInstanceConfig
    let stack: CTValidationResultStack

    init() {
        config = CleverTapInstanceConfig(accountId: "testAccount", accountToken: "testToken")
        stack = CTValidationResultStack(config: config)
    }

    /// Snapshot of the private pending stack as a Swift array.
    private func pending() -> [CTValidationResult] {
        (stack.pendingValidationResults as? [CTValidationResult]) ?? []
    }

    private func makeResult(_ object: String) -> CTValidationResult {
        let r = CTValidationResult()
        r.object = object as NSString
        return r
    }

    @Test("init stores the config and starts empty")
    func initWithConfig() {
        #expect(stack.config === config)
        #expect(stack.pendingValidationResults != nil)
        #expect(pending().isEmpty)
    }

    @Test("push a single-element array")
    func pushResultsSingle() {
        let result = makeResult("testObject")
        stack.push([result])
        #expect(pending().count == 1)
        #expect(pending().contains { $0 === result })
    }

    @Test("push a multi-element array")
    func pushResultsMultiple() {
        let r1 = makeResult("testObject1")
        let r2 = makeResult("testObject2")
        stack.push([r1, r2])
        #expect(pending().count == 2)
        #expect(pending().contains { $0 === r1 })
        #expect(pending().contains { $0 === r2 })
    }

    @Test("pushing beyond the cap evicts the oldest")
    func pushResultsMaxInputs() {
        var results: [CTValidationResult] = []
        for _ in 0..<51 {
            results.append(makeResult("testObject"))
        }
        stack.push(results)
        #expect(!pending().contains { $0 === results[0] })
    }

    @Test("push a nil array is a no-op")
    func pushResultsNil() {
        stack.push(nil as [CTValidationResult]?)
        #expect(pending().isEmpty)
    }

    @Test("push an empty array is a no-op")
    func pushResultsEmpty() {
        stack.push([] as [CTValidationResult])
        #expect(pending().isEmpty)
    }

    @Test("push a single result")
    func pushResult() {
        let result = makeResult("testObject")
        stack.push(result)
        #expect(pending().contains { $0 === result })
    }

    @Test("pop removes the result")
    func popResult() {
        let result = makeResult("testObject")
        stack.push(result)
        let popped = stack.popValidationResult()
        #expect(popped === result)
        #expect(!pending().contains { $0 === result })
    }

    @Test("push a nil result is a no-op")
    func pushResultNil() {
        stack.push(nil as CTValidationResult?)
        #expect(pending().isEmpty)
    }

    @Test("pushing beyond the cap keeps 50 and drops the first")
    func pushResultMaxCapacity() {
        let first = makeResult("firstObject")
        stack.push(first)
        for i in 0..<50 {
            stack.push(makeResult("object\(i)"))
        }
        #expect(pending().count == 50)
        #expect(!pending().contains { $0 === first })
    }

    @Test("pop on an empty stack returns nil")
    func popResultWhenEmpty() {
        let result = stack.popValidationResult()
        #expect(result == nil)
    }
}
