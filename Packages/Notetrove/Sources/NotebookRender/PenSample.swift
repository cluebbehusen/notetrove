public import CoreGraphics
import Foundation
public import NotebookFormat
import PencilKit

/// A short stroke that shows what a pen looks like.
public enum PenSample {
    private static let pointCount = 32

    /// `width` is that of the mark at average pressure. The thickness on a page also depends on how hard someone presses.
    @InkRendering public static func image(
        ink: Ink,
        color: PageColor,
        width: Double,
        size: CGSize,
        scale: CGFloat,
        isDark: Bool
    ) -> CGImage? {
        // While someone moves a slider, most samples are out of date before it is their turn.
        guard !Task.isCancelled else { return nil }
        let area = CGRect(origin: .zero, size: size)
        let stroke = PKStroke(
            ink: PKInk(ink.pencilKitType, color: color.platformColor),
            path: PKStrokePath(controlPoints: points(ink, width: width, in: area), creationDate: .distantPast),
            randomSeed: 1
        )
        return PKDrawing(strokes: [stroke]).cgImage(from: area, scale: scale, isDark: isDark)
    }

    /// A wave, pressed harder in the middle. A highlighter draws a straight line, as over a word.
    private static func points(_ ink: Ink, width: Double, in area: CGRect) -> [PKStrokePoint] {
        let nib = Nib(ink)
        let line = area.insetBy(dx: width / 2 + 1, dy: 0)
        let height = ink == .marker ? 0 : max(area.height - 1.4 * width, 0) * 0.36
        return (0..<pointCount).map { index in
            let progress = Double(index) / Double(pointCount - 1)
            let pressure = ink == .marker ? 1 : 0.7 + 0.5 * sin(progress * .pi)
            let point = nib.size(for: width * pressure)
            return PKStrokePoint(
                location: CGPoint(
                    x: line.minX + line.width * progress,
                    y: line.midY - height * sin(progress * 2 * .pi)
                ),
                timeOffset: progress,
                size: CGSize(width: point, height: point),
                opacity: 1,
                force: 1,
                azimuth: ink == .marker ? .pi / 2 : .pi / 4,
                altitude: .pi / 3
            )
        }
    }
}
