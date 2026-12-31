import NotebookEditing
import NotebookFormat
import NotebookGeometry
import NotebookRender
import UIKit

/// A picture of strokes and items above the pages while they are moved.
final class FloatingPicture {
    /// A large selection at a high zoom would need hundreds of megabytes otherwise.
    private static let mostPixels: CGFloat = 16_000_000

    private let layer = CALayer()
    private var request: UUID?
    private var origin = CGPoint.zero
    private var distance = CGPoint.zero

    init(in parent: CALayer) {
        layer.actions = ["position": NSNull(), "contents": NSNull(), "bounds": NSNull(), "hidden": NSNull()]
        layer.isHidden = true
        layer.zPosition = 9
        parent.addSublayer(layer)
    }

    var isShown: Bool { !layer.isHidden }

    /// `then` is called in the same frame in which the picture can be seen.
    func show(
        _ selection: PageSelection,
        of loaded: LoadedPage,
        on page: PageView,
        scale: CGFloat,
        then: @escaping () -> Void
    ) {
        // The last selection could still be here.
        hide()
        guard let box = loaded.bounds(of: selection) else { return }
        // Lines at the edge would be cut off otherwise.
        let bounds = CGRect(box).insetBy(dx: -4, dy: -4)
        let scale = min(scale, (Self.mostPixels / (bounds.width * bounds.height)).squareRoot())
        let id = UUID()
        request = id
        distance = .zero
        Task {
            let picture = PagePicture(loaded.contents.keeping(selection))
            let image = await picture.objectsImage(of: bounds, scale: scale, isDark: page.isDark)
            guard let image, request == id else { return }
            layer.contents = image
            layer.frame = bounds.applying(page.placeInContent)
            origin = layer.position
            move(by: distance)
            layer.isHidden = false
            then()
        }
    }

    func move(by distance: CGPoint) {
        self.distance = distance
        layer.position = CGPoint(x: origin.x + distance.x, y: origin.y + distance.y)
    }

    /// A picture that isn't ready yet won't be shown anymore.
    func stop() {
        request = nil
    }

    func hide() {
        request = nil
        layer.isHidden = true
        layer.contents = nil
    }
}
