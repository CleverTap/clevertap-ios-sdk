//
//  CTDataFlattener.swift
//  CleverTapSDK
//
//  Swift replacement for CTDataFlattener.h/.m. Flattens a nested dictionary into a single level
//  keyed by dot notation ("user.name"), skipping NSNull and routing string/array leaves through
//  CTProfileOperationUtils.processDatePrefixes (so "$D_1000" becomes 1000). Consumed by the SDK's
//  own ObjC (CleverTap.m calls `[CTDataFlattener flatten:]`), so it stays `@objc public` and keeps
//  the `flatten:` selector; its API only names Foundation types, so no private/internal type leaks
//  into the distributed .swiftinterface.
//
//  CTProfileOperationUtils is reached via its own leaf header CTProfileOperationUtils.h (module map's
//  `Private` submodule + podspec public headers), so the Swift side can call +processDatePrefixes:
//  without exposing the whole CTProfileChangeTracker header graph.

import Foundation

@objc(CTDataFlattener)
public final class CTDataFlattener: NSObject {

    /// Flattens a nested dictionary into a single-level dictionary with dot-notation keys.
    /// - Parameter json: the dictionary to flatten.
    /// - Returns: a flattened dictionary with dot-notation keys.
    @objc(flatten:)
    public static func flatten(_ json: [AnyHashable: Any]) -> [String: Any] {
        return flattenInternal(json, prefix: "")
    }

    private static func flattenInternal(_ json: [AnyHashable: Any], prefix: String) -> [String: Any] {
        var result: [String: Any] = [:]

        for (key, value) in json {
            let keyStr = key as? String ?? "\(key)"
            let newKey = prefix.isEmpty ? keyStr : "\(prefix).\(keyStr)"

            if let nested = value as? [AnyHashable: Any] {
                // Recursively flatten nested objects.
                let flattened = flattenInternal(nested, prefix: newKey)
                result.merge(flattened) { _, new in new }

            } else if value is NSArray {
                // Keep arrays as-is (after processing date prefixes).
                result[newKey] = CTProfileOperationUtils.processDatePrefixes(value)

            } else if value is NSNull {
                // no-op - skip NSNull values

            } else if value is NSString {
                // Process string values.
                result[newKey] = CTProfileOperationUtils.processDatePrefixes(value)

            } else {
                // Primitive values (NSNumber, etc.).
                result[newKey] = value
            }
        }

        return result
    }
}
