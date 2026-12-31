import NotebookFormat
import NotebookRender
import SwiftUI
import UIKit

/// The dots behind a canvas. They keep their size on the screen and their place on the canvas.
///
/// They are placed anew in every frame. When they get too dense, every second one fades out.
final class DotGrid {
    /// Between two dots, in points of the canvas at full size.
    private static let spacing: CGFloat = 18
    /// The smallest distance on the screen. At this one, every second dot can't be seen anymore.
    private static let closest: CGFloat = 16
    private static let radius: CGFloat = 0.9

    let layer = CALayer()
    /// Every second dot in both directions, and all of them.
    private let coarse = DotRows()
    private let fine = DotRows()

    init() {
        layer.masksToBounds = true
        for rows in [fine, coarse] { layer.addSublayer(rows.layer) }
    }

    func use(isDark: Bool) {
        let color = UIColor(white: isDark ? 0.36 : 0.76, alpha: 1).cgColor
        for rows in [fine, coarse] { rows.color = color }
    }

    /// `origin` is where the canvas begins on the screen.
    func place(origin: CGPoint, zoom: CGFloat, in bounds: CGRect, displayScale: CGFloat) {
        layer.frame = bounds
        let distance = Self.spacing * zoom
        let step = distance * pow(2, (log2(Self.closest / distance)).rounded(.up))
        let presence = min(max((step - Self.closest) / (Self.closest / 2), 0), 1)
        coarse.place(step: step * 2, origin: origin, size: bounds.size, radius: Self.radius, displayScale)
        fine.place(step: step, origin: origin, size: bounds.size, radius: Self.radius, displayScale)
        fine.layer.opacity = Float(presence)
    }
}

/// Rows of dots: one row as a picture, repeated downward.
private final class DotRows {
    let layer = CAReplicatorLayer()
    var color = UIColor.lightGray.cgColor { didSet { shown = nil } }
    private let row = CALayer()
    private var shown: (step: CGFloat, width: CGFloat)?

    init() {
        layer.actions = ["opacity": NSNull(), "instanceCount": NSNull(), "instanceTransform": NSNull()]
        row.actions = ["contents": NSNull(), "position": NSNull(), "bounds": NSNull()]
        layer.addSublayer(row)
    }

    func place(step: CGFloat, origin: CGPoint, size: CGSize, radius: CGFloat, _ displayScale: CGFloat) {
        let width = size.width + step
        if shown?.step != step || shown?.width != width {
            row.contents = image(step: step, width: width, radius: radius, displayScale)
            row.contentsScale = displayScale
            shown = (step, width)
        }
        layer.instanceCount = Int((size.height / step).rounded(.up)) + 1
        layer.instanceTransform = CATransform3DMakeTranslation(0, step, 0)
        // The first dot that can be seen, or the one before it.
        let x = origin.x - (origin.x / step).rounded(.up) * step
        let y = origin.y - (origin.y / step).rounded(.up) * step
        row.frame = CGRect(x: x - radius - 1, y: y - radius - 1, width: width, height: 2 * radius + 2)
    }

    private func image(step: CGFloat, width: CGFloat, radius: CGFloat, _ displayScale: CGFloat) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = displayScale
        let size = CGSize(width: width, height: 2 * radius + 2)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.setFillColor(color)
            for x in stride(from: 1, to: width, by: step) {
                context.cgContext.fillEllipse(in: CGRect(x: x, y: 1, width: 2 * radius, height: 2 * radius))
            }
        }
        .cgImage
    }
}
