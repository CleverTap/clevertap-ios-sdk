//
//  CTDataFlattener.swift
//  CleverTapSDK
//
//  Swift replacement for CTDataFlattener.h/.m. Flattens a nested dictionary into a single level
//  keyed by dot notation ("user.name"), skipping NSNull and routing string/array leaves through
//  CTProfileOperationUtils.processDatePrefixes (so "$D_1000" becomes 1000). Consumed by the SDK's
//  own ObjC (CleverTap.m calls `[CTDataFlattener flatten:]`), so it stays `@objc public` and keeps
//  the `flatten:` selector; its public API is Foundation-only, so nothing leaks into the
//  distributed .swiftinterface.
//
//  Migration notes:
//  - `flatten:` is a class method -> a `static func`; `flattenInternal:prefix:` stays private.
//  - Param is untyped `[AnyHashable: Any]` and the result `[String: Any]`, mirroring the original
//    `+ (NSDictionary<NSString*,id>*)flatten:(NSDictionary*)` and bridging back to an immutable
//    NSDictionary (the ObjC returned `[result copy]`, which callers never mutate).
//  - The `isKindOfClass:` ladder becomes `as?`/`is` checks in the same dictionary -> array -> NSNull
//    -> string -> primitive order.
//  - CTProfileOperationUtils was extracted into its own leaf header CTProfileOperationUtils.h, which
//    is in the module map's `Private` submodule (and podspec public headers) so the Swift side of the
//    framework can reach it without exposing the whole CTProfileChangeTracker header graph.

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
