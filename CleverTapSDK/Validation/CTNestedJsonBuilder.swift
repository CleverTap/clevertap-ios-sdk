//
//  CTNestedJsonBuilder.swift
//  CleverTapSDK
//
//  Swift replacement for CTNestedJsonBuilder.h/.m. Builds a nested NSDictionary from a dot-/bracket-
//  notation path and a value, e.g. "user.name" -> {"user":{"name":v}}, "items[0]" -> {"items":[v]},
//  "matrix[0][1]" -> {"matrix":[[null, v]]}. Consumed by the SDK's own ObjC (CTLocalDataStore), so it
//  stays `@objc public` and keeps the `buildFromPath:value:` selector; it exposes only Foundation types,
//  so nothing leaks into the distributed .swiftinterface.
//
//  Migration notes:
//  - `+initialize`'s one-time regex becomes a `private static let` (Swift statics are lazily, atomically
//    initialized); `try!` is safe on the constant literal pattern.
//  - The intermediate containers stay NSMutableDictionary / NSMutableArray (reference semantics, built
//    in place and bridged back to ObjC unchanged). NSMutableArray has no settable Swift subscript, so
//    element writes use `replaceObject(at:with:)` / reads use `object(at:)`.
//  - The ObjC `CTPathSegment` helper class becomes a private struct of the same name.
//  - `CleverTapLogStaticInternal(...)` (the config-less static log macro) becomes `logStaticInternal(...)`:
//    reads CTLogger's global debug level and logs at CTLogger debug when it is >= 1.

import Foundation

@objc(CTNestedJsonBuilder)
public final class CTNestedJsonBuilder: NSObject {

    private struct CTPathSegment {
        let key: String
        let arrayIndex: Int?
    }

    private static let arrayIndexPattern = try! NSRegularExpression(pattern: "\\[(\\d+)\\]", options: [])

    /// Builds an `NSDictionary` from a dot-notation path and value.
    ///
    /// Examples:
    /// - `"name"` -> `{"name": value}`
    /// - `"user.age"` -> `{"user": {"age": value}}`
    /// - `"items[0]"` -> `{"items": [value]}`
    /// - `"users[0].name"` -> `{"users": [{"name": value}]}`
    /// - `"profile.scores[2]"` -> `{"profile": {"scores": [null, null, value]}}`
    /// - `"matrix[0][1]"` -> `{"matrix": [[null, value]]}`
    /// - `"cube[1][2][3]"` -> `{"cube": [null, [null, null, [null, null, null, value]]]}`
    ///
    /// - Parameters:
    ///   - path: dot-notation path (e.g. `"user.profile.age"` or `"items[0].name"` or `"matrix[0][1]"`).
    ///   - value: value to set at the path.
    /// - Returns: an `NSMutableDictionary` with the nested structure, or `nil` if an error occurs.
    @objc(buildFromPath:value:)
    public func build(fromPath path: String, value: Any?) -> NSMutableDictionary? {
        let result = NSMutableDictionary()
        let success = setValue(result, path: path, value: value)
        return success ? result : nil
    }

    private func setValue(_ root: NSMutableDictionary, path: String, value: Any?) -> Bool {
        let segments = parsePath(path)
        return setValueRecursive(root, segments: segments, index: 0, value: value)
    }

    private func parsePath(_ path: String) -> [CTPathSegment] {
        var segments: [CTPathSegment] = []
        let parts = path.components(separatedBy: ".")

        for part in parts {
            // Find all array indices in this part.
            var indices: [Int] = []
            let nsPart = part as NSString
            let matches = Self.arrayIndexPattern.matches(in: part, options: [], range: NSRange(location: 0, length: nsPart.length))
            for match in matches {
                let indexRange = match.range(at: 1)
                let indexStr = nsPart.substring(with: indexRange)
                indices.append((indexStr as NSString).integerValue)
            }

            if !indices.isEmpty {
                // Base key = part before the first '['.
                let firstBracketRange = nsPart.range(of: "[")
                let baseKey = nsPart.substring(to: firstBracketRange.location)
                segments.append(CTPathSegment(key: baseKey, arrayIndex: indices[0]))
                // Remaining indices become empty-key segments.
                for i in 1..<indices.count {
                    segments.append(CTPathSegment(key: "", arrayIndex: indices[i]))
                }
            } else {
                segments.append(CTPathSegment(key: part, arrayIndex: nil))
            }
        }

        return segments
    }

    private func setValueRecursive(_ current: Any, segments: [CTPathSegment], index: Int, value: Any?) -> Bool {
        if index >= segments.count {
            return true
        }

        let segment = segments[index]
        let isLastSegment = (index == segments.count - 1)

        if let dict = current as? NSMutableDictionary {
            if let arrayIndex = segment.arrayIndex {
                // This segment represents an array.
                let array: NSMutableArray
                if let existing = dict[segment.key] as? NSMutableArray {
                    array = existing
                } else {
                    array = NSMutableArray()
                    dict[segment.key] = array
                }
                ensureArraySize(array, size: arrayIndex + 1)

                if isLastSegment {
                    array.replaceObject(at: arrayIndex, with: convertValue(value))
                } else {
                    let nextSegment = segments[index + 1]
                    if nextSegment.arrayIndex != nil && nextSegment.key.isEmpty {
                        // Next is a consecutive array index (matrix case).
                        let nested: NSMutableArray
                        if let existing = array.object(at: arrayIndex) as? NSMutableArray {
                            nested = existing
                        } else {
                            nested = NSMutableArray()
                            array.replaceObject(at: arrayIndex, with: nested)
                        }
                        return setValueRecursive(nested, segments: segments, index: index + 1, value: value)
                    } else {
                        // Next is an object.
                        let nested: NSMutableDictionary
                        if let existing = array.object(at: arrayIndex) as? NSMutableDictionary {
                            nested = existing
                        } else {
                            nested = NSMutableDictionary()
                            array.replaceObject(at: arrayIndex, with: nested)
                        }
                        return setValueRecursive(nested, segments: segments, index: index + 1, value: value)
                    }
                }
            } else {
                // This segment represents an object key.
                if isLastSegment {
                    dict[segment.key] = convertValue(value)
                } else {
                    let nested: NSMutableDictionary
                    if let existing = dict[segment.key] as? NSMutableDictionary {
                        nested = existing
                    } else {
                        nested = NSMutableDictionary()
                        dict[segment.key] = nested
                    }
                    return setValueRecursive(nested, segments: segments, index: index + 1, value: value)
                }
            }
        } else if let array = current as? NSMutableArray {
            guard let arrayIndex = segment.arrayIndex else {
                logStaticInternal("CTNestedJsonBuilder: Array requires index notation, got key: \(segment.key)")
                return false
            }
            ensureArraySize(array, size: arrayIndex + 1)

            if isLastSegment {
                array.replaceObject(at: arrayIndex, with: convertValue(value))
            } else {
                let nextSegment = segments[index + 1]
                if nextSegment.arrayIndex != nil && nextSegment.key.isEmpty {
                    // Next is a consecutive array index.
                    let nested: NSMutableArray
                    if let existing = array.object(at: arrayIndex) as? NSMutableArray {
                        nested = existing
                    } else {
                        nested = NSMutableArray()
                        array.replaceObject(at: arrayIndex, with: nested)
                    }
                    return setValueRecursive(nested, segments: segments, index: index + 1, value: value)
                } else {
                    // Next is an object.
                    let nested: NSMutableDictionary
                    if let existing = array.object(at: arrayIndex) as? NSMutableDictionary {
                        nested = existing
                    } else {
                        nested = NSMutableDictionary()
                        array.replaceObject(at: arrayIndex, with: nested)
                    }
                    return setValueRecursive(nested, segments: segments, index: index + 1, value: value)
                }
            }
        }

        return true
    }

    private func ensureArraySize(_ array: NSMutableArray, size: Int) {
        while array.count < size {
            array.add(NSNull())
        }
    }

    private func convertValue(_ value: Any?) -> Any {
        guard let value = value else {
            return NSNull()
        }
        if let dict = value as? NSDictionary {
            let result = NSMutableDictionary()
            for key in dict.allKeys {
                result[key] = convertValue(dict[key])
            }
            return result
        }
        if let array = value as? NSArray {
            let result = NSMutableArray()
            for item in array {
                result.add(convertValue(item))
            }
            return result
        }
        return value
    }

    private func logStaticInternal(_ message: @autoclosure () -> String) {
        let level = CTLogger.getDebugLevel()
        if level >= 1 {
            CTLogger.logWithLevel(level, type: CTLogType.debug.rawValue, message: message())
        }
    }
}
