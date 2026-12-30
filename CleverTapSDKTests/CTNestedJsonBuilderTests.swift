//
//  CTNestedJsonBuilderTests.swift
//  CleverTapSDKTests
//
//  Swift Testing port of CTNestedJsonBuilderTest.m. Phase 1 of the CTNestedJsonBuilder migration: this
//  suite runs ALONGSIDE the ObjC suite against the still-ObjC CTNestedJsonBuilder source (dual-verify).
//  CTNestedJsonBuilder is stateless (buildFromPath is a pure function), so a plain struct suite (new
//  instance per test, parallel-safe) is enough — no `.serialized`. CTNestedJsonBuilder is reached as an
//  ObjC class through the test bridging header (no `import` needed).
//
//  Type checks use `(x as? Concrete) != nil` / `as? Concrete == …` rather than `is` / `Any?` operands,
//  which the `#expect` macro cannot always decompose.
//

import Testing
import Foundation
@testable import CleverTapSDK

struct CTNestedJsonBuilderTests {

    let builder = CTNestedJsonBuilder()

    // MARK: - Simple paths

    @Test("simple path sets the value")
    func simplePath() {
        let result = builder.build(fromPath:"key", value: "hello")
        #expect(result?["key"] as? String == "hello")
    }

    @Test("nested path builds nested dictionaries")
    func nestedPath() {
        let result = builder.build(fromPath:"a.b.c", value: 42)
        let b = (result?["a"] as? NSDictionary)?["b"] as? NSDictionary
        #expect(b?["c"] as? Int == 42)
    }

    // MARK: - Nil value

    @Test("nil value sets NSNull")
    func nilValue() {
        let result = builder.build(fromPath:"key", value: nil)
        #expect((result?["key"] as? NSNull) != nil)
    }

    // MARK: - Array paths

    @Test("array index builds an array")
    func arrayIndex() {
        let result = builder.build(fromPath:"items[0]", value: "first")
        let items = result?["items"] as? NSArray
        #expect(items != nil)
        #expect(items?.count == 1)
        #expect(items?[0] as? String == "first")
    }

    @Test("array then key builds a nested structure")
    func arrayThenKey() {
        let result = builder.build(fromPath:"items[0].name", value: "Alice")
        let items = result?["items"] as? NSArray
        #expect(items != nil)
        let first = items?[0] as? NSDictionary
        #expect(first?["name"] as? String == "Alice")
    }

    @Test("array index pads lower slots with NSNull")
    func arrayIndexPadsWithNSNull() {
        let result = builder.build(fromPath:"arr[2]", value: "v")
        let arr = result?["arr"] as? NSArray
        #expect(arr?.count == 3)
        #expect((arr?[0] as? NSNull) != nil)
        #expect((arr?[1] as? NSNull) != nil)
        #expect(arr?[2] as? String == "v")
    }

    @Test("array with a nested key builds the array→dict structure")
    func arrayWithNestedKey() {
        let result = builder.build(fromPath:"data[0].value", value: 100)
        let data = result?["data"] as? NSArray
        #expect(data != nil)
        #expect(data?.count == 1)
        let item = data?[0] as? NSDictionary
        #expect(item?["value"] as? Int == 100)
    }

    // MARK: - Consecutive array indices (matrix)

    @Test("consecutive array indices build a matrix")
    func consecutiveArrayIndices() {
        let result = builder.build(fromPath:"matrix[0][1]", value: 99)
        let matrix = result?["matrix"] as? NSArray
        #expect(matrix != nil)
        let row = matrix?[0] as? NSArray
        #expect(row != nil)
        #expect(row?[1] as? Int == 99)
    }

    @Test("three-level consecutive array indices build a cube")
    func threeLevelArrayIndices() {
        // Exercises the array-as-current recursion (an intermediate array element
        // that is itself navigated by a further index), per the doc example
        // "cube[1][2][3]" -> {"cube": [null, [null, null, [null, null, null, value]]]}.
        let result = builder.build(fromPath: "cube[1][2][3]", value: 7)
        let cube = result?["cube"] as? NSArray
        #expect(cube != nil)
        #expect(cube?.count == 2)
        #expect((cube?[0] as? NSNull) != nil)
        let plane = cube?[1] as? NSArray
        #expect(plane != nil)
        #expect(plane?.count == 3)
        let row = plane?[2] as? NSArray
        #expect(row != nil)
        #expect(row?.count == 4)
        #expect(row?[3] as? Int == 7)
    }

    // MARK: - Empty path (edge case)

    @Test("empty path sets the empty-string key")
    func emptyStringPath() {
        let result = builder.build(fromPath:"", value: 1)
        #expect(result != nil)
        #expect(result?[""] as? Int == 1)
    }

    // MARK: - Collection values (recursive conversion)

    @Test("dictionary value is converted recursively into mutable containers")
    func dictionaryValueConverted() {
        let nested: [String: Any] = ["inner": [1, 2], "name": "x"]
        let result = builder.build(fromPath:"outer", value: nested)

        let outer = result?["outer"]
        #expect((outer as? NSMutableDictionary) != nil)
        let outerDict = outer as? NSDictionary
        #expect(outerDict?["name"] as? String == "x")
        #expect(outerDict?["inner"] as? [Int] == [1, 2])
        #expect((outerDict?["inner"] as? NSMutableArray) != nil)
    }

    @Test("array value is converted recursively into mutable containers")
    func arrayValueConverted() {
        let value: [Any] = [["k": "v"], 5]
        let result = builder.build(fromPath:"list", value: value)

        let list = result?["list"] as? NSArray
        #expect(list?.count == 2)
        #expect((result?["list"] as? NSMutableArray) != nil)
        let first = list?[0] as? NSDictionary
        #expect(first?["k"] as? String == "v")
        #expect((list?[0] as? NSMutableDictionary) != nil)
    }

    @Test("NSNull inside a collection value is preserved")
    func collectionWithNSNull() {
        let value: [Any] = [NSNull(), 1]
        let result = builder.build(fromPath:"list", value: value)

        let list = result?["list"] as? NSArray
        #expect((list?[0] as? NSNull) != nil)
        #expect(list?[1] as? Int == 1)
    }
}
