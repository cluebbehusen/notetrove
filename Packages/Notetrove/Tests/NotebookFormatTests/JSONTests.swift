import Foundation
import TestSupport
import Testing

@testable import NotebookFormat

@Suite struct JSONParserTests {
    private func parse(_ text: String) throws -> JSONValue {
        try JSONParser.parse([UInt8](text.utf8))
    }

    @Test(arguments: [
        ("null", JSONValue.null),
        (" true ", .bool(true)),
        ("false", .bool(false)),
        ("0", .number(0)),
        ("-0", .number(0)),
        ("-0.0", .number(0)),
        ("-12", .number(-12)),
        ("12.5", .number(12.5)),
        ("1e3", .number(1000)),
        ("25E-1", .number(2.5)),
        ("1.5e+2", .number(150)),
        ("12345678901234567890", .number(12_345_678_901_234_567_168)),
        ("[]", .mixedArray([])),
        ("[1,\t-2,\r\n3]", .integers([1, -2, 3])),
        ("[1, 2.5]", .mixedArray([.number(1), .number(2.5)])),
        ("[1, \"a\", 2]", .mixedArray([.number(1), .string("a"), .number(2)])),
        ("{}", .object([:])),
        ("{\"a\": [{\"b\": null}]}", .object(["a": .mixedArray([.object(["b": .null])])])),
    ])
    func parsesValues(text: String, expected: JSONValue) throws {
        #expect(try parse(text) == expected)
    }

    @Test func parsesEscapes() throws {
        let text = #""\" \\ \/ \b \f \n \r \t \u00e9 \uD83D\uDE00 é""#
        #expect(try parse(text) == .string("\" \\ / \u{8} \u{c} \n \r \t é 😀 é"))
        #expect(try parse(#""\u00AF\u00af""#) == .string("¯¯"))
    }

    /// `Double` has to return the nearest number, or two devices compute different hashes for the same page.
    @Test func parsesDecimalsExactly() throws {
        for text in ["0.1", "333333333.33333329", "0.30000000000000004", "1e-27", "123456.789012"] {
            #expect(try parse(text).number == Double(text))
        }
    }

    @Test(arguments: [
        ("", JSONError.Reason.unexpectedEnd, 0),
        ("[1", .unexpectedEnd, 2),
        ("{\"a\"", .unexpectedEnd, 4),
        ("\"a", .unexpectedEnd, 2),
        ("\"\\", .unexpectedEnd, 2),
        ("tru", .unexpectedEnd, 3),
        ("-", .unexpectedEnd, 1),
        ("1.", .unexpectedEnd, 2),
        ("1 2", .unexpectedCharacter, 2),
        ("NaN", .unexpectedCharacter, 0),
        ("nul1", .unexpectedCharacter, 3),
        ("[1,]", .unexpectedCharacter, 3),
        ("{a: 1}", .unexpectedCharacter, 1),
        ("{\"a\" 1}", .unexpectedCharacter, 5),
        ("[1 2]", .unexpectedCharacter, 3),
        ("{\"a\": 1 2}", .unexpectedCharacter, 8),
        ("\"\n\"", .unexpectedCharacter, 1),
        (#""\x""#, .unexpectedCharacter, 2),
        (#""\u12G4""#, .unexpectedCharacter, 5),
        ("01", .unexpectedCharacter, 1),
        ("1.x", .invalidNumber, 2),
        ("1e999", .invalidNumber, 0),
        (#""\uD800""#, .invalidText, 3),
        (#""\uD800\u0041""#, .invalidText, 3),
        (#""\uDC00""#, .invalidText, 3),
        ("{\"a\": 1, \"a\": 2}", .duplicateKey, 9),
    ])
    func rejectsInvalidText(text: String, reason: JSONError.Reason, offset: Int) {
        #expect(throws: JSONError(reason: reason, offset: offset)) { try parse(text) }
    }

    @Test func rejectsInvalidUTF8() {
        #expect(throws: JSONError(reason: .invalidText, offset: 1)) {
            try JSONParser.parse([UInt8(ascii: "\""), 0xC3, UInt8(ascii: "\"")])
        }
    }

    @Test func limitsNesting() throws {
        let deepest = JSONParser.deepestNesting
        let allowed = String(repeating: "[", count: deepest) + String(repeating: "]", count: deepest)
        #expect(throws: Never.self) { try parse(allowed) }
        #expect(throws: JSONError(reason: .nestedTooDeeply, offset: deepest)) { try parse("[" + allowed + "]") }
    }

    @Test func randomDamageNeverCrashes() throws {
        var generator = SeededGenerator(seed: 1)
        let original = try FormatFolder.bytes("examples/Distributed Systems.notetrove/notebook.json")
        for _ in 0..<2000 {
            var damaged = original
            for _ in 0..<Int.random(in: 1...4, using: &generator) {
                damaged[Int.random(in: damaged.indices, using: &generator)] = .random(in: 0...255, using: &generator)
            }
            _ = try? JSONParser.parse(damaged)
        }
    }
}

@Suite struct JSONTextTests {
    private func compactText(_ value: JSONValue) -> String {
        var text = ""
        value.appendCompactText(to: &text)
        return text
    }

    /// The numbers include the examples of RFC 8785.
    @Test(arguments: [
        (0, "0", "0"),
        (-0.0, "0", "0"),
        (1, "1", "1"),
        (-1.5, "-1.5", "-1.5"),
        (333_333_333.333_333_29, "333333333.3333333", "333333333.3333333"),
        (4.50, "4.5", "4.5"),
        (2e-3, "0.002", "0.002"),
        (0.000_001, "0.000001", "0.000001"),
        (1e-7, "1e-7", "0.0000001"),
        (-1.25e-7, "-1.25e-7", "-0.000000125"),
        (1e20, "100000000000000000000", "100000000000000000000"),
        (1e21, "1e+21", "1000000000000000000000"),
        (1.5e300, "1.5e+300", "15" + String(repeating: "0", count: 299)),
        (9_007_199_254_740_992, "9007199254740992", "9007199254740992"),
    ])
    func writesNumbers(number: Double, canonical: String, compact: String) throws {
        #expect(JSONValue.number(number).canonicalText == canonical)
        #expect(compactText(.number(number)) == compact)
        #expect(try JSONParser.parse([UInt8](compact.utf8)).number == number)
    }

    @Test func sortsKeysByUTF16InTheCanonicalForm() {
        let object: JSONObject = ["\u{20ac}": 1, "\r": 2, "\u{fb33}": 3, "1": 4, "😀": 5, "\u{80}": 6, "ö": 7]
        let expected = "{\"\\r\":2,\"1\":4,\"\u{80}\":6,\"ö\":7,\"\u{20ac}\":1,\"😀\":5,\"\u{fb33}\":3}"
        #expect(JSONValue.object(object).canonicalText == expected)
    }

    @Test func keepsTheOrderOfKeysInFiles() {
        let value = JSONValue.object(["b": [1, 2], "a": ["x", nil, true, false, 0.5]])
        #expect(compactText(value) == #"{"b":[1,2],"a":["x",null,true,false,0.5]}"#)
        #expect(value.canonicalText == #"{"a":["x",null,true,false,0.5],"b":[1,2]}"#)
    }

    @Test func escapesText() {
        #expect(
            JSONValue.string("\"\\/\u{8}\u{c}\n\r\t\u{1}\u{1f}é😀").canonicalText == #""\"\\/\b\f\n\r\t\u0001\u001fé😀""#
        )
    }

    @Test func randomNumbersSurviveWritingAndReading() throws {
        var generator = SeededGenerator(seed: 2)
        for _ in 0..<20_000 {
            let number = Double(bitPattern: .random(in: 0...UInt64.max, using: &generator))
            guard number.isFinite else { continue }
            for text in [JSONValue.number(number).canonicalText, compactText(.number(number))] {
                try #require(try JSONParser.parse([UInt8](text.utf8)).number == number)
            }
        }
    }
}

@Suite struct JSONValueTests {
    @Test func storesArraysOfIntegersCompactly() {
        #expect(JSONValue([1, 2]) == .integers([1, 2]))
        #expect(JSONValue([]) == .mixedArray([]))
        #expect(JSONValue([1, 1e300]) == .mixedArray([1, 1e300]))
        #expect(JSONValue([1, 0.5]) == .mixedArray([1, 0.5]))
    }

    @Test func returnsItsContents() {
        #expect(JSONValue.number(3).integer == 3)
        #expect(JSONValue.number(3.5).integer == nil)
        #expect(JSONValue.number(1e18).integer == nil)
        #expect(JSONValue.string("3").integer == nil)
        #expect(JSONValue.number(3.5).number == 3.5)
        #expect(JSONValue.null.number == nil)
        #expect(JSONValue.string("a").string == "a")
        #expect(JSONValue.null.string == nil)
        #expect(JSONValue.object(["a": 1]).object == ["a": 1])
        #expect(JSONValue.null.object == nil)
        #expect(JSONValue.integers([1]).elements == [1])
        #expect(JSONValue.mixedArray(["a"]).elements == ["a"])
        #expect(JSONValue.null.elements == nil)
    }

    @Test func objectsKeepTheOrderOfTheirKeys() {
        var object: JSONObject = ["b": 1, "a": 2, "c": 3]
        object["a"] = 4
        object["d"] = 5
        object["b"] = nil
        object["missing"] = nil
        #expect(object.keys == ["a", "c", "d"])
        #expect(object.removing(["c", "missing"]).keys == ["a", "d"])
    }

    @Test func differentCodePointsAreDifferentTexts() throws {
        let (one, two) = ("\u{e9}", "e\u{301}")
        #expect(one == two)
        #expect(JSONValue.string(one) != .string(two))
        #expect(Set([JSONValue.string(one), .string(two)]).count == 2)
        let object = try JSONParser.parse([UInt8]("{\"\(one)\":1,\"\(two)\":2}".utf8)).object
        #expect(object?[one] == 1)
        #expect(object?[two] == 2)
        #expect(object?.removing([one]).keys.count == 1)
    }

    @Test func comparesValues() {
        let values: [JSONValue] = [nil, true, false, 1, 2, "a", "b", [1], [2], ["a"], ["b"], ["a": 1], ["a": 2]]
        for (index, value) in values.enumerated() {
            #expect(values.firstIndex(of: value) == index)
        }
        #expect(JSONValue.string("b").isGreater(than: "a"))
        #expect(!JSONValue.string("a").isGreater(than: "a"))
    }

    @Test func theOrderOfKeysDoesNotAffectEquality() {
        let first: JSONObject = ["a": 1, "b": 2]
        let second: JSONObject = ["b": 2, "a": 1]
        #expect(first == second)
        #expect(Set([first, second]).count == 1)
        #expect(first != ["a": 1])
    }
}
