import PencilKit
import UIKit

/// The PencilKit canvas for the stroke that is being drawn.
///
/// There is only one, whatever the number of pages. It lies over everything that can be seen, and its coordinates are
/// those of one of the visible pages. Finished strokes leave it as soon as they are part of a page.
final class LiveCanvas: PKCanvasView {
    private let ownUndoManager = UndoManager()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isScrollEnabled = false
        contentInsetAdjustmentBehavior = .never
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        bouncesZoom = false
        // Undo belongs to the notebook. PencilKit would register steps for a canvas that is empty by then.
        ownUndoManager.disableUndoRegistration()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("not used")
    }

    override var undoManager: UndoManager? { ownUndoManager }

    /// Makes the coordinates of the drawing those of a page whose corner is at `origin` in this view.
    func align(to origin: CGPoint, zoom: CGFloat) {
        if zoomScale != zoom {
            minimumZoomScale = min(zoom, minimumZoomScale)
            maximumZoomScale = max(zoom, maximumZoomScale)
            zoomScale = zoom
            minimumZoomScale = zoom
            maximumZoomScale = zoom
        }
        let offset = CGPoint(x: -origin.x, y: -origin.y)
        // Strokes can only begin inside of the content.
        if contentSize.width < offset.x + bounds.width || contentSize.height < offset.y + bounds.height {
            contentSize = CGSize(width: offset.x + 2 * bounds.width, height: offset.y + 2 * bounds.height)
        }
        if contentOffset != offset {
            contentOffset = offset
        }
    }

    /// Removes strokes that are shown by a page now.
    func remove(_ strokes: Set<UUID>) {
        let rest = drawing.strokes.filter { !strokes.contains($0.id) }
        if rest.count != drawing.strokes.count {
            drawing = PKDrawing(strokes: rest)
        }
    }
}
