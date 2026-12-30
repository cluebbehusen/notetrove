import CoreGraphics
import Foundation
import NotebookFormat
import NotebookRender
import Testing

@InkRendering @Suite struct PenSampleTests {
    private func sample(_ ink: Ink, width: Double = 6, isDark: Bool = false) throws -> Data {
        let image = try #require(
            PenSample.image(
                ink: ink,
                color: PageColor(rgba: 0x1C22_30FF),
                width: width,
                size: CGSize(width: 60, height: 30),
                scale: 2,
                isDark: isDark
            )
        )
        #expect(image.width == 120)
        #expect(image.height == 60)
        return try #require(image.dataProvider?.data as Data?)
    }

    @Test func everyInkLooksDifferent() throws {
        let samples = try [Ink.pen, .fountain, .pencil, .marker].map { try sample($0) }
        #expect(Set(samples).count == samples.count)
    }

    @Test func widthAndAppearanceShow() throws {
        let samples = try [sample(.pen), sample(.pen, width: 2), sample(.pen, isDark: true)]
        #expect(Set(samples).count == samples.count)
    }
}
