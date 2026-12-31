import CoreGraphics
import Foundation
import NotebookFormat
import NotebookGeometry
import TestSupport
import Testing

@testable import NotebookRender

@Suite struct TextLayoutTests {
    private let box = PageShape(
        kind: .rectangle(radius: 0),
        frame: PageRect(x: 100, y: 200, width: 120, height: 60),
        stroke: LineStyle(color: .black, width: 2)
    )

    private func text(_ text: String) -> ItemText {
        ItemText(text, color: .black)
    }

    private func words(_ label: ItemText?) -> [String] {
        (label?.lines ?? []).map { line in
            String(String.UnicodeScalarView(label?.paragraphs[line.paragraph].characters[line.range] ?? []))
        }
    }

    @Test func aShortTextIsInTheMiddle() throws {
        let shape = box.labeled(text("Web"))
        let place = try #require(shape.label?.textBox)
        #expect(shape.frame == box.frame && words(shape.label) == ["Web"])
        #expect(place.center.distance(to: PagePoint(x: 160, y: 230)) < 0.001 && place.width > 20)
        // What is written can be read again, with all of its characters.
        #expect(PageItem(.object(shape.fields))?.shape?.label?.plainText == "Web")
    }

    @Test func aLongTextIsWrapped() throws {
        let shape = box.labeled(text("The order service talks to the store  \n\nAgain 👩🏽‍💻é"))
        let label = try #require(shape.label)
        #expect(words(label).joined(separator: " ") == "The order service talks to the store Again 👩🏽‍💻é")
        #expect(label.lines.count > 3 && label.lines.allSatisfy { $0.width <= box.textArea.width })
        // The shape gets taller, and its upper side stays.
        #expect(shape.frame.height > 60 && shape.frame.y == 200 && shape.frame.width == 120)
        let place = try #require(label.textBox)
        #expect(place.y >= shape.textArea.y - 0.01 && place.y + place.height <= shape.frame.y + shape.frame.height)
        #expect(PageItem(.object(shape.fields)) != nil)
        let up = box.labeled(label, moving: .top)
        #expect(up.frame.y + up.frame.height == 260 && up.frame.height == shape.frame.height)
    }

    /// A word that is too long for a line, and a shape that is hardly there.
    @Test(arguments: [4.0, 30, 300]) func everyCharacterIsInALine(width: Double) throws {
        let narrow = box.resized(to: PageRect(x: 0, y: 0, width: width, height: 20))
        let shape = narrow.labeled(text("Donaudampfschifffahrt goes"))
        #expect(words(shape.label).joined().filter { $0 != " " } == "Donaudampfschifffahrtgoes")
        #expect(PageItem(.object(shape.fields))?.shape?.label != nil)
        #expect(shape.canHold(shape.label) && shape.frame.width >= width)
    }

    /// Only the box of a list can be there, to be checked later.
    @Test func anEmptyEntryKeepsItsMarker() throws {
        let label: JSONValue = [
            "size": 9000,
            "paragraphs": [
                ["style": "heading", "runs": [["text": "A"]]], ["list": "check", "runs": []],
            ],
            "lines": [
                ["p": 0, "from": 0, "to": 1, "x": 0, "baseline": 10, "width": 30, "size": 9000],
                ["p": 1, "from": 0, "to": 0, "x": 20, "baseline": 30, "width": 0, "marker": "☐"],
            ],
        ]
        var fields = box.fields
        fields["text"] = label
        let old = try #require(PageItem(.object(fields))?.shape)
        let new = old.labeled(old.label)
        #expect(new.label?.lines.map(\.marker) == [nil, "☐"])
        // Headings are larger, but not larger than the format allows.
        #expect(PageItem(.object(new.fields))?.shape?.label?.lines.first?.size == 10_000)
        // Also if there is nothing else.
        let only = old.labeled(
            old.label?.changed(to: "").withLines([
                .init(paragraph: 0, range: 0..<0, x: 0, baseline: 9, width: 0, marker: "☐")
            ])
        )
        #expect(only.label?.isBlank == false && only.labeled(only.label).label?.lines.map(\.marker) == ["☐"])
    }

    /// Something that was pasted can have characters without any width.
    @Test(arguments: [
        "A\n\u{200B}\nB", "\u{200B}", "\u{0301}", "a\u{2029}b\u{85}c", "שלום world", "\t", "A \u{00A0} B",
    ])
    func strangeCharactersCanBeReadAgain(words: String) {
        let shape = box.labeled(text(words))
        let read = PageItem(.object(shape.fields))?.shape
        #expect(read != nil && read?.label?.plainText == shape.label?.plainText)
    }

    /// Pictures of labels are shown while something moves.
    @Test func aLabelHasAPicture() throws {
        var shape = box.labeled(text("😀"))
        let picture = try #require(PageItem.shape(shape).labelPicture(scale: 2, isDark: false))
        #expect(picture.place.contains(CGPoint(x: 160, y: 230)) && picture.image.width == Int(picture.place.width * 2))
        #expect(PageItem.shape(box).labelPicture(scale: 2, isDark: false) == nil)
        shape.rotation = 90
        let turned = try #require(PageItem.shape(shape).labelPicture(scale: 2, isDark: true))
        #expect(abs(turned.place.width - picture.place.height) < 0.001)
        let huge = try #require(PageItem.shape(shape).labelPicture(scale: 1000, isDark: false)).image
        #expect(huge.width * huge.height < 4_100_000)
    }

    @Test func noTextIsNoLabel() {
        let shape = box.labeled(text("Web"))
        #expect(shape.labeled(nil).label == nil && shape.labeled(text(" \n ")).fields["text"] == nil)
        let line = PageConnector(
            from: PagePoint(x: 0, y: 0),
            to: PagePoint(x: 100, y: 0),
            stroke: LineStyle(color: .black, width: 2)
        )
        #expect(line.labeled(text("yes")).label != nil && line.labeled(text("")).label == nil)
        #expect(line.labeled(text("yes")).label?.textBox.map { $0.y + $0.height < 0 } == true)
    }

    /// Everything that other software can have written: styles, alignments, levels, and lists.
    @Test func formattingStays() throws {
        let paragraphs: [JSONValue] = [
            ["style": "heading", "runs": [["text": "Title"]]],
            ["list": "number", "runs": [["text": "First point of the list"]]],
            ["align": "end", "style": "caption", "runs": [["text": "end"]]],
        ]
        let json: JSONValue = [
            "type": "shape", "id": "eeeeeeee-0000-4000-8000-000000000001", "kind": "rectangle",
            "frame": [0, 0, 120, 200],
            "text": [
                "size": 10, "paragraphs": JSONValue(paragraphs),
                "lines": [
                    ["p": 0, "from": 0, "to": 5, "x": 0, "baseline": 10, "width": 30, "size": 13.5],
                    ["p": 1, "from": 0, "to": 23, "x": 20, "baseline": 30, "width": 90, "marker": "1."],
                    ["p": 2, "from": 0, "to": 3, "x": 0, "baseline": 50, "width": 30],
                ],
            ],
        ]
        let old = try #require(PageItem(json)?.shape)
        let new = old.labeled(old.label)
        let lines = try #require(new.label?.lines)
        #expect(lines.map(\.size) == [13.5, nil, nil, 8] && lines.map(\.marker) == [nil, "1.", nil, nil])
        #expect(lines[0].x == new.textArea.x && lines[1].x == new.textArea.x + 20)
        #expect(abs(lines[3].x + lines[3].width - new.textArea.x - new.textArea.width) < 0.001)
        #expect(new.label?.paragraphs == old.label?.paragraphs)
        // Once more, after the list has got a second line.
        #expect(new.labeled(new.label).label?.lines.map(\.marker) == [nil, "1.", nil, nil])
    }
}
