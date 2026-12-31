import CoreGraphics
import Foundation
import NotebookFormat
import PencilKit
import Testing

@testable import NotebookRender

/// A stroke as PencilKit would record it, with pressure, tilt, and a turning pen.
private func drawn(_ type: PKInk.InkType, y: Double = 60, seed: UInt32 = 7) -> PKStroke {
    let points = (0..<40).map { index in
        let position = Double(index) / 39
        let size = 6 + 3 * sin(position * 9)
        return PKStrokePoint(
            location: CGPoint(x: 20 + 200 * position, y: y + 25 * sin(position * 7)),
            timeOffset: position,
            size: CGSize(width: size, height: size),
            opacity: 1,
            force: 1 + 0.5 * sin(position * 5),
            azimuth: 2.5 + position * 2,
            altitude: 1 + 0.2 * position,
            secondaryScale: 1,
            threshold: 0,
            lateralJitter: 0
        )
    }
    return PKStroke(
        ink: PKInk(type, color: PlatformColor(red: 0.1, green: 0.2, blue: 0.6, alpha: 1)),
        path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_790_000_000.4)),
        randomSeed: seed
    )
}

/// Through the text of a file and back.
private func stored(_ stroke: PKStroke) throws -> Stroke {
    let converted = try #require(Stroke(stroke))
    let layer = JSONValue.object([
        "type": .string("ink"), "id": .string(UUID().uuidString.lowercased()),
        "strokes": JSONValue([.object(converted.fields)]),
    ])
    let page = try DocumentFile.readPage(
        DocumentFile.write(Page(id: PageID(), width: 240, height: 120, items: [layer]))
    )
    guard case .ink(let layer)? = page.contents.items.first else { throw CocoaError(.coderReadCorrupt) }
    return try #require(layer.strokes.first)
}

extension PKStroke {
    func withNewID() -> PKStroke {
        var copy = PKStroke(ink: ink, path: path, transform: transform, mask: mask, randomSeed: randomSeed, id: UUID())
        copy.renderGroupID = renderGroupID
        copy.renderState = renderState
        return copy
    }
}

/// The share of inked pixels that differ visibly.
@InkRendering private func difference(_ one: [PKStroke], _ two: [PKStroke]) throws -> Double {
    // PencilKit can reuse what it has drawn for a stroke with the same id.
    let drawings = [one, two].map { PKDrawing(strokes: $0.map { $0.withNewID() }) }
    let images = try drawings.map { try Bitmap($0, size: CGSize(width: 240, height: 120)) }
    var (inked, changed) = (0, 0)
    for (first, second) in zip(images[0].pixels, images[1].pixels) {
        if first != images[0].pixels[0] || second != images[1].pixels[0] { inked += 1 }
        if abs(Int(first) - Int(second)) > 8 { changed += 1 }
    }
    try #require(inked > 500)
    return Double(changed) / Double(inked)
}

@InkRendering @Suite struct InkConversionTests {
    @Test(arguments: Ink.allCases)
    func everyInkLooksTheSameAfterSaving(ink: Ink) throws {
        let original = drawn(ink.pencilKitType)
        let copy = PKStroke(try stored(original))
        // Positions are stored in hundredths of a point. The grain of these inks reacts to less.
        let limit =
            switch ink {
            case .crayon: 0.025
            case .reed: 0.012
            default: 0.001
            }
        #expect(try difference([original], [copy]) < limit)
    }

    @Test func theComparisonNoticesAShift() throws {
        #expect(try difference([drawn(.pen)], [drawn(.pen, y: 61)]) > 0.1)
        #expect(try difference([drawn(.pencil)], [drawn(.pencil, seed: 8)]) > 0.02)
    }

    /// Numbers may be rounded differently the second time, by a hundredth of a point at most.
    @Test(arguments: Ink.allCases)
    func savingAgainLooksTheSame(ink: Ink) throws {
        let once = try stored(drawn(ink.pencilKitType))
        let twice = try stored(PKStroke(once))
        #expect(try difference([PKStroke(once)], [PKStroke(twice)]) < 0.012)
        #expect(once.fields.keys == twice.fields.keys)
        for (one, two) in zip(once.points, twice.points) {
            #expect(one.x == two.x && one.y == two.y)
            #expect(abs(one.width - two.width) < 0.011 && abs(one.height - two.height) < 0.011)
        }
    }

    @Test func leavesOutWhatDoesNotShow() throws {
        let stroke = try stored(drawn(.pen))
        #expect(stroke.fields["t"] == nil)
        #expect(stroke.fields["h"] == nil)
        #expect(try #require(stroke.fields["angle"]?.integer).magnitude < 3142)
        #expect(stroke.fields["altitude"]?.integer != nil)
        #expect(stroke.fields["seed"] == nil)
        #expect(stroke.fields["ext"] == nil)
        #expect(stroke.start == 1_790_000_000_000)
        #expect(stroke.duration == 1000)
    }

    /// Other software can write a pen with a flat nib.
    @Test func keepsANibThatIsFlatterThanUsual() throws {
        let points = [0, 1].map { StrokePoint(x: $0 * 50, y: 0, width: 10, height: 2) }
        let flat = try #require(Stroke(id: StrokeID(value: 1), ink: .pen, color: .black, points: points))
        let size = try #require(PKStroke(flat).path.first?.size)
        #expect(size.width == 7)
        // PencilKit stores the ratio of both in thousandths.
        #expect(abs(size.height - 3) < 0.01)

        let usual = points.map { StrokePoint(x: $0.x, y: 0, width: 10, height: 2.5) }
        let fountain = try #require(Stroke(id: StrokeID(value: 1), ink: .fountain, color: .black, points: usual))
        #expect(PKStroke(fountain).path.first?.size == CGSize(width: 7, height: 7))
    }

    @Test func aCutStrokeKeepsItsMask() throws {
        let eraser = PKStrokePath(
            controlPoints: [
                PKStrokePoint(
                    location: CGPoint(x: 120, y: 60),
                    timeOffset: 0,
                    size: CGSize(width: 30, height: 30),
                    opacity: 1,
                    force: 1,
                    azimuth: 0,
                    altitude: 1
                )
            ],
            creationDate: .now
        )
        let cut = PKDrawing(strokes: [drawn(.pen)]).erasingPath(eraser).strokes
        #expect(cut.contains { $0.mask != nil })
        let copies = try cut.map { PKStroke(try stored($0)) }
        #expect(try difference(cut, copies) < 0.001)
    }

    @Test func keepsTransformAndGroup() throws {
        var original = drawn(.marker)
        original.transform = CGAffineTransform(a: 0.8, b: 0.1, c: -0.1, d: 0.8, tx: 12, ty: 5)
        original.renderGroupID = UUID()
        let copy = PKStroke(try stored(original))
        #expect(copy.renderGroupID == original.renderGroupID)
        #expect(try difference([original], [copy]) < 0.001)
    }

    @Test func strokesCanBeMovedToAnotherPage() throws {
        let original = drawn(.pencil)
        let moved = try #require(Stroke(original, offset: CGPoint(x: 5, y: -10)))
        let points = zip(moved.points, try #require(Stroke(original)).points)
        #expect(points.allSatisfy { abs($0.x - $1.x - 5) < 0.02 && abs($0.y - $1.y + 10) < 0.02 })
    }

    @Test func idsSurvive() throws {
        let id = StrokeID(value: 0x309D_6B79)
        #expect(id.uuid.uuidString == "309D6B79-0000-4000-8000-000000000000")
        #expect(StrokeID(id.uuid) == id)
        #expect(try stored(PKStroke(try #require(Stroke(drawn(.pen), id: id)))).id == id)
    }

    @Test func anglesDoNotJump() {
        let angles = StrokeReduction.continuous([3, 3.1, -3.1, -3, 3.1, 0])
        for (one, two) in zip(angles, angles.dropFirst().dropLast()) {
            #expect(abs(one - two) < 0.3)
        }
        #expect(StrokeReduction.continuous([]).isEmpty)
    }

    @Test func colorsSurvive() {
        let color = PageColor(rgba: 0x1C22_3080)
        #expect(PageColor(color.platformColor) == color)
        #expect(
            PageColor(CGColor(gray: 0.5, alpha: 1)).rgba >> 24 == PageColor(CGColor(gray: 0.5, alpha: 1)).rgba >> 16
                & 0xFF
        )
    }
}

@Suite struct PlainStrokeTests {
    @Test(arguments: [Ink.pen, .monoline, .pencil, .fountain]) func hasOneWidth(ink: Ink) throws {
        let points = (0..<30).map { PagePoint(x: Double($0) * 5, y: 40) }
        let id = StrokeID(value: 5)
        let stroke = try #require(Stroke(along: points, ink: ink, color: .black, width: 3, id: id))
        #expect(stroke.id == id && stroke.ink == ink)
        #expect(Set(stroke.points.map(\.width)) == [3])
        #expect(PKDrawing(strokes: [PKStroke(stroke)]).bounds.width > 140)
    }

    @Test func needsPoints() {
        #expect(Stroke(along: [], ink: .pen, color: .black, width: 3, id: StrokeID(value: 5)) == nil)
    }
}
