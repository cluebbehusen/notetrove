import NotebookFormat
import NotebookGeometry
import NotebookRender
import SwiftUI
import UIKit

/// The line around a selection, and the places at which a shape can be made larger or smaller.
final class SelectionFrame {
    /// In points of the screen.
    private static let handleRadius: CGFloat = 5.5
    /// Handles in the middle of a shorter side would touch the ones in the corners.
    private static let shortestSide: CGFloat = 64
    /// Between a shape and its frame. The color of its line couldn't be seen otherwise.
    private static let distance: CGFloat = 6

    private let line = CAShapeLayer()
    private let handles = CAShapeLayer()
    /// The ones of a lasso.
    private var dashes: [NSNumber]?
    private var color: UIColor?

    init(in layer: CALayer) {
        for shape in [line, handles] {
            shape.actions = ["path": NSNull(), "position": NSNull(), "lineWidth": NSNull(), "strokeColor": NSNull()]
            shape.zPosition = 10
            layer.addSublayer(shape)
        }
        handles.fillColor = UIColor.white.cgColor
    }

    /// Lines keep their width on the screen, whatever the zoom.
    func update(zoom: CGFloat, traits: UITraitCollection) {
        let color = UIColor(Theme.accent).resolvedColor(with: traits)
        self.color = color
        line.style(as: color, zoom: zoom)
        dashes = line.lineDashPattern
        handles.strokeColor = color.cgColor
        handles.lineWidth = 1.5 / zoom
    }

    private func showColor() {
        line.strokeColor = color?.cgColor
        line.fillColor = color?.withAlphaComponent(0.07).cgColor
    }

    func hide() {
        line.path = nil
        handles.path = nil
    }

    /// Everything is `distance` away from its place while it is moved.
    func show(around bounds: CGRect, on page: PageView, movedBy distance: CGPoint) {
        let frame = bounds.insetBy(dx: -6, dy: -6).applying(page.placeInContent)
        line.path = CGPath(roundedRect: frame, cornerWidth: 6, cornerHeight: 6, transform: nil)
        line.lineDashPattern = dashes
        showColor()
        line.position = distance
        handles.path = nil
    }

    func show(_ shape: PageShape, on page: PageView, zoom: CGFloat, movedBy distance: CGPoint) {
        let (place, scale) = (page.placeInContent, zoom * page.placeScale)
        let shape = Self.outer(shape, scale: scale)
        let frame = CGMutablePath()
        frame.addLines(between: shape.corners.map { CGPoint($0) }, transform: place)
        frame.closeSubpath()
        line.path = frame
        line.lineDashPattern = nil
        showColor()
        line.position = distance
        let centers = Self.handles(of: shape, scale: scale).map { CGPoint(shape.place(of: $0)).applying(place) }
        showHandles(at: centers, zoom: zoom, movedBy: distance)
    }

    /// Only the ends of a connector can be held, and its line is marked.
    func show(_ connector: PageConnector, on page: PageView, zoom: CGFloat, movedBy distance: CGPoint) {
        var place = page.placeInContent
        let width = connector.stroke.width + 8 / (zoom * page.placeScale)
        let band = CGPath.make(connector.path)
            .copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)
        line.path = band.copy(using: &place)
        line.strokeColor = nil
        line.fillColor = color?.withAlphaComponent(0.2).cgColor
        line.position = distance
        showHandles(at: connector.ends.map { CGPoint($0).applying(place) }, zoom: zoom, movedBy: distance)
    }

    /// Whether a point is near the start of a connector (`true`) or near its end (`false`).
    static func isStart(of connector: PageConnector, at point: PagePoint, reach: CGFloat, scale: CGFloat) -> Bool? {
        let distances = connector.ends.map { $0.distance(to: point) }
        // The middle of a short line has to stay free, but not what can be seen of the handles.
        let length = connector.ends[0].distance(to: connector.ends[1])
        let reach = max(min(reach / scale, length / 3), handleRadius / scale)
        guard min(distances[0], distances[1]) <= reach else { return nil }
        return distances[0] < distances[1]
    }

    private func showHandles(at centers: [CGPoint], zoom: CGFloat, movedBy distance: CGPoint) {
        let dots = CGMutablePath()
        let radius = Self.handleRadius / zoom
        for center in centers {
            dots.addEllipse(in: CGRect(origin: center, size: .zero).insetBy(dx: -radius, dy: -radius))
        }
        handles.path = dots
        handles.position = distance
    }

    /// The handle that is within reach of a point of the page.
    static func handle(of shape: PageShape, at point: PagePoint, reach: CGFloat, scale: CGFloat) -> ResizeHandle? {
        // The middle of a small shape stays free, or it couldn't be moved any more.
        let most = ItemTrace(shape).contains(point) ? min(shape.frame.width, shape.frame.height) / 4 : .infinity
        let reach = min(reach / scale, most)
        let outer = outer(shape, scale: scale)
        let near = handles(of: outer, scale: scale).map { ($0, outer.place(of: $0).distance(to: point)) }
        return near.filter { $0.1 <= reach }.min { $0.1 < $1.1 }?.0
    }

    /// A shape as large as the frame around this one.
    private static func outer(_ shape: PageShape, scale: CGFloat) -> PageShape {
        let margin = (shape.stroke?.width ?? 0) / 2 + distance / scale
        let frame = shape.frame
        return shape.resized(
            to: PageRect(
                x: frame.x - margin,
                y: frame.y - margin,
                width: frame.width + 2 * margin,
                height: frame.height + 2 * margin
            )
        )
    }

    private static func handles(of shape: PageShape, scale: CGFloat) -> [ResizeHandle] {
        ResizeHandle.all.filter { handle in
            handle.isCorner
                || (handle.position.x == 0.5 ? shape.frame.width : shape.frame.height) * scale >= shortestSide
        }
    }
}

extension CAShapeLayer {
    /// A dashed line of the same width at every zoom, with a hint of color inside.
    func style(as color: UIColor, zoom: CGFloat) {
        fillColor = color.withAlphaComponent(0.07).cgColor
        strokeColor = color.cgColor
        lineWidth = 1.5 / zoom
        lineDashPattern = [6 / zoom, 4 / zoom].map { $0 as NSNumber }
    }
}

extension PageConnector {
    /// Where the line begins and where it ends.
    var ends: [PagePoint] {
        let points = path.points
        return [points[0], points[points.count - 1]]
    }
}
