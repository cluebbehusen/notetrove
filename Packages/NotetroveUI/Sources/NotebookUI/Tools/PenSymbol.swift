import NotebookFormat
import NotebookRender
import PencilKit
import SwiftUI

/// A short stroke of a pen, drawn with its ink.
struct PenSymbol: View {
    private struct Sample: Hashable {
        let ink: Ink
        let color: UInt32
        let width: Double
        let size: CGSize
        let scale: CGFloat
        let isDark: Bool
    }

    private static let buttonSize = CGSize(width: 32, height: 26)
    private static let mostKnown = 200
    /// The palette opens at once, so what it shows can't be drawn only then.
    private static var known: [Sample: CGImage] = [:]

    let preset: Preset
    let isDark: Bool
    /// Where the pen is set up, the stroke is larger and looks exactly as on a page.
    var previewSize: CGSize?
    @State private var image: CGImage?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ZStack {
            // The last image stays until the new one is there.
            if let image = Self.known[sample] ?? image {
                Image(decorative: image, scale: displayScale)
                    .resizable()
                    .opacity(opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .task(id: sample) { await draw(sample) }
    }

    private var size: CGSize { previewSize ?? Self.buttonSize }

    /// A button stays bright, so that the color can be recognized.
    private var opacity: Double {
        previewSize != nil && isDark && preset.isHighlighter ? PagePicture.darkHighlightOpacity : 1
    }

    private var sample: Sample {
        let width = preset.width * (previewSize == nil ? 1 : 2)
        return Sample(
            ink: preset.inkType,
            color: preset.color,
            // In steps that nobody can see, so that moving a slider doesn't fill the memory.
            width: min((width * 10).rounded() / 10, size.height * 0.8),
            size: size,
            scale: displayScale,
            isDark: isDark
        )
    }

    private func draw(_ sample: Sample) async {
        if let known = Self.known[sample] {
            image = known
            return
        }
        let new = await PenSample.image(
            ink: sample.ink,
            color: PageColor(rgba: sample.color),
            width: sample.width,
            size: sample.size,
            scale: sample.scale,
            isDark: sample.isDark
        )
        guard let new, !Task.isCancelled else { return }
        image = new
        guard previewSize == nil else { return }
        if Self.known.count >= Self.mostKnown { Self.known = [:] }
        Self.known[sample] = new
    }

    /// Dark paper changes dark ink to light, and a swatch has to look like the ink.
    static func color(_ rgba: UInt32, isDark: Bool) -> Color {
        let stored = PageColor(rgba: rgba).platformColor
        return Color(uiColor: isDark ? PKInkingTool.convertColor(stored, from: .light, to: .dark) : stored)
    }
}
