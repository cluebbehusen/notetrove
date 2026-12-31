import NotebookFormat
import TestSupport
import Testing

/// Changing the text of shapes and connectors.
@Suite struct LabelTests {
    private func shape(_ text: JSONValue) throws -> PageShape {
        let item = PageItem([
            "type": "shape", "id": "eeeeeeee-0000-4000-8000-000000000001", "kind": "ellipse", "frame": [0, 0, 90, 90],
            "text": text,
        ])
        return try #require(item?.shape)
    }

    /// A list of three points as other software writes it.
    private var list: ItemText {
        get throws {
            let texts = ["One", "Two", "Three"]
            let text: JSONValue = [
                "size": 12, "font": "serif", "future": 1,
                "paragraphs": JSONValue(
                    texts.map { text -> JSONValue in
                        [
                            "list": "bullet", "indent": 1, "align": "end", "future": 2,
                            "runs": [["text": .string(text), "bold": true, "future": 3], ["text": "!"]],
                        ]
                    }
                ),
                "lines": JSONValue(
                    texts.enumerated().map { index, text -> JSONValue in
                        [
                            "p": .number(Double(index)), "from": 0, "to": .number(Double(text.count + 1)), "x": 40,
                            "baseline": .number(Double(20 * index)), "width": 30, "marker": "•",
                        ]
                    }
                ),
            ]
            return try #require(try shape(text).label)
        }
    }

    private func looks(_ text: ItemText) -> [String] {
        text.paragraphs.map { paragraph in
            let fields = text.fields["paragraphs"]?.elements ?? []
            let index = text.paragraphs.firstIndex(of: paragraph) ?? 0
            return "\(paragraph.text) \(fields[index].object?["list"] == nil ? "-" : "•") \(paragraph.runs.count)"
        }
    }

    @Test func aNewTextIsInTheMiddle() throws {
        let text = ItemText("Web\nclient", size: 14, color: .black)
        #expect(text.plainText == "Web\nclient" && text.size == 14 && text.lines.isEmpty && !text.isBlank)
        #expect(text.paragraphs.map(\.alignment) == [.center, .center] && text.paragraphs.map(\.indent) == [0, 0])
        #expect(ItemText(" \n\u{2028} ", color: .black).isBlank)
        let lines = [
            ItemText.Line(paragraph: 0, range: 0..<3, x: 20, baseline: 40, width: 30),
            ItemText.Line(paragraph: 1, range: 0..<6, x: 15, baseline: 60, width: 40, size: 12, marker: "•"),
        ]
        var shape = try shape(["paragraphs": [], "lines": []])
        shape.label = text.withLines(lines)
        let read = try #require(PageItem(.object(shape.fields))?.shape)
        #expect(read == shape && read.label?.lines == lines)
        shape.label = nil
        #expect(shape.fields["text"] == nil)
    }

    @Test func paragraphsKnowWhereTheyAre() throws {
        let text = try list
        #expect(text.paragraphs.allSatisfy { $0.alignment == .end && $0.indent == 2 && $0.style == .body })
        #expect(text.plainText == "One!\nTwo!\nThree!")
    }

    @Test(arguments: [
        ("One!\nTwo\nThree!", ["One! • 2", "Two • 1", "Three! • 2"]),
        ("One!\nTwo!\nNew\nThree!", ["One! • 2", "Two! • 2", "New - 1", "Three! • 2"]),
        ("Three!", ["Three! • 2"]), ("New\nOne!\nTwo!\nThree!", ["New - 1", "One! • 2", "Two! • 2", "Three! • 2"]),
        ("One!\nTwo!\nThree!", ["One! • 2", "Two! • 2", "Three! • 2"]), ("", [" • 0"]),
        ("One!\n\nThree!", ["One! • 2", " • 0", "Three! • 2"]),
        ("First\nTwo!\nLast", ["First • 1", "Two! • 2", "Last • 1"]), ("Two!\nNew", ["Two! • 2", "New • 1"]),
    ])
    func onlyWhatHasChangedLosesItsLook(new: String, looks expected: [String]) throws {
        let text = try list.changed(to: new)
        #expect(looks(text) == expected && text.plainText == new)
        #expect(text.lines.isEmpty && text.fields["future"] == 1 && text.font == .serif && text.size == 12)
        for paragraph in text.fields["paragraphs"]?.elements ?? [] where !new.hasPrefix("New") {
            #expect(paragraph.object?["future"] == 2)
        }
    }

    @Test func aChangedParagraphLooksAsItBegan() throws {
        let text = try list.changed(to: "One!\nSecond\nThree!")
        let runs = text.fields["paragraphs"]?.elements?[1].object?["runs"]?.elements
        #expect(runs == [["text": "Second", "bold": true, "future": 3]])
        #expect(text.paragraphs[1].runs.map(\.isBold) == [true])
        #expect(text.paragraphs.map(\.marker) == ["•", "•", "•"])
        #expect(try list.changed(to: "One!\nNew\nTwo!\nThree!").paragraphs.map(\.marker) == ["•", nil, "•", "•"])
    }
}
