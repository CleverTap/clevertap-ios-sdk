//
//  CTDeviceSignals.swift
//  CleverTapSDK
//
//  Copyright © 2026 CleverTap. All rights reserved.
//

import Foundation
#if os(iOS)
import Network

/// Tracks whether the network is expensive (cellular or hotspot) or in Low Data Mode. Shared by all instances.
/// Internal to the SDK. It is public only because the Objective-C side of the framework can't see it otherwise.
@objc(CTNetworkCostMonitor)
public final class CTNetworkCostMonitor: NSObject {

    @objc public static let shared = CTNetworkCostMonitor()

    // Written on the monitor's queue, read from the SDK queues.
    private let lock = NSLock()
    private var currentMetered: NSNumber?
    private var currentLowData: NSNumber?
    private var monitor: NWPathMonitor?
    // Instances with network info reporting on. The monitor runs while this is above zero.
    private var users = 0

    /// One call per instance that turns network info reporting on. Balanced by stop().
    @objc public func start() {
        lock.lock()
        defer { lock.unlock() }
        users += 1
        guard monitor == nil else { return }
        let pathMonitor = NWPathMonitor()
        pathMonitor.pathUpdateHandler = { [weak self, weak pathMonitor] path in
            self?.update(with: path, from: pathMonitor)
        }
        pathMonitor.start(queue: DispatchQueue(label: "com.clevertap.networkCostMonitor"))
        monitor = pathMonitor
    }

    /// One call per instance that turns network info reporting off. The monitor stops with the last one.
    @objc public func stop() {
        lock.lock()
        defer { lock.unlock() }
        guard users > 0 else { return }
        users -= 1
        guard users == 0 else { return }
        monitor?.cancel()
        monitor = nil
        currentMetered = nil
        currentLowData = nil
    }

    /// True on cellular or hotspot, nil while offline, unknown or stopped.
    @objc public var metered: NSNumber? {
        lock.lock()
        defer { lock.unlock() }
        return currentMetered
    }

    /// True in Low Data Mode, nil while offline, unknown or stopped.
    @objc public var lowData: NSNumber? {
        lock.lock()
        defer { lock.unlock() }
        return currentLowData
    }

    // For tests, read through key-value coding.
    @objc var userCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return users
    }

    @objc var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return monitor != nil
    }

    private func update(with path: NWPath, from pathMonitor: NWPathMonitor?) {
        let usable = path.status == .satisfied
        lock.lock()
        defer { lock.unlock() }
        // An update from a monitor that was stopped in the meantime is dropped.
        guard let pathMonitor = pathMonitor, pathMonitor === monitor else { return }
        currentMetered = usable ? NSNumber(value: path.isExpensive) : nil
        currentLowData = usable ? NSNumber(value: path.isConstrained) : nil
    }
}
#endif
