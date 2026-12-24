//
//  CTValidationResultStack.swift
//  CleverTapSDK
//
//  Swift replacement for CTValidationResultStack.h/.m. A FIFO stack of CTValidationResult capped at 50
//  (oldest evicted), consumed by the SDK's own ObjC (CTFlexibleIdentityRepo, CTIdentityRepoFactory,
//  CTEventBuilder, CleverTap), so it stays @objc public with every original selector pinned.
//
//  Migration notes:
//  - ObjC `@synchronized(self.pendingValidationResults)` -> synchronized(pendingValidationResults){...}.
//  - CleverTapLogInternal(config.logLevel, ...) -> logInternal(...): logs at CTLogger debug when the
//    instance log level is >= 1 (same helper shape as CTFileDownloader).
//  - pushValidationResults: and pushValidationResult: both map to an overloaded Swift push(_:)
//    (resolved by argument type); both ObjC selectors are pinned so consumers are unchanged.
//  - pendingValidationResults/config are `internal`: the Swift suite reaches them via @testable. (They
//    were briefly `@objc internal` in Phase 2 for the kept ObjC suite's +Tests category; with that suite
//    retired the @objc is dead and stripped.)

import Foundation

@discardableResult
private func synchronized<T>(_ lock: Any, _ body: () -> T) -> T {
    objc_sync_enter(lock)
    defer { objc_sync_exit(lock) }
    return body()
}

@objc(CTValidationResultStack)
public final class CTValidationResultStack: NSObject {

    internal let pendingValidationResults: NSMutableArray
    internal let config: CleverTapInstanceConfig

    @objc(initWithConfig:)
    public init(config: CleverTapInstanceConfig) {
        self.config = config
        self.pendingValidationResults = NSMutableArray()
        super.init()
    }

    // MARK: - Validation Error Handling

    @objc(pushValidationResults:)
    public func push(_ results: [CTValidationResult]?) {
        guard let results = results else {
            return
        }
        for vr in results {
            push(vr)
        }
    }

    @objc(pushValidationResult:)
    public func push(_ vr: CTValidationResult?) {
        guard let vr = vr else {
            logInternal("\(self): no object in the validation result")
            return
        }

        synchronized(pendingValidationResults) {
            pendingValidationResults.add(vr)
            if pendingValidationResults.count > 50 {
                pendingValidationResults.removeObject(at: 0)
            }
        }
    }

    @objc(popValidationResult)
    public func popValidationResult() -> CTValidationResult? {
        var vr: CTValidationResult?

        synchronized(pendingValidationResults) {
            if pendingValidationResults.count > 0 {
                vr = pendingValidationResults.object(at: 0) as? CTValidationResult
                pendingValidationResults.removeObject(at: 0)
            }
        }

        return vr
    }

    private func logInternal(_ message: @autoclosure () -> String) {
        let level = Int32(config.logLevel.rawValue)
        if level >= 1 {
            CTLogger.logWithLevel(level, type: CTLogType.debug.rawValue, message: message())
        }
    }
}
