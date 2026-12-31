import NotebookEditing
import NotebookFormat
import NotebookRender
import SwiftUI
import UIKit

/// A canvas that is open. It is too large for a picture of everything, so it is drawn in tiles.
///
/// Its paper and the dots are behind it.
final class CanvasPageView: PageView {
    private let tiles = TileGrid()

    override init(_ page: PageID) {
        super.init(page)
        backgroundColor = .clear
        layer.addSublayer(tiles.layer)
        accessibilityIdentifier = "canvas"
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        tiles.layer.bounds = bounds
        tiles.layer.frame = bounds
    }

    func look(at visible: CGRect, scale: CGFloat) {
        tiles.look(at: visible, scale: scale)
    }

    override func draw(changed: PageSelection?, then: (() -> Void)?) {
        guard let loaded else {
            then?()
            return
        }
        let contents = loaded.contents.removing(shownElsewhere)
        let isDark = isDark
        enqueue { [tiles] view in
            let (picture, parts) = await Self.picture(of: contents, changed: changed, since: view.picture)
            let show = await tiles.redraw(parts, with: picture, isDark: isDark)
            view.picture = picture
            Self.withoutAnimation {
                show()
                then?()
            }
        }
    }

    /// Tiles are drawn when they are needed.
    override func showDetail(_ new: PageDrawing.Detail?) {}

    @InkRendering
    private static func picture(
        of contents: PageContents,
        changed: PageSelection?,
        since old: PagePicture?
    ) -> (PagePicture, parts: [CGRect]?) {
        let new = PagePicture(contents, reusing: old)
        guard let changed, let old else { return (new, nil) }
        // The edge of a line can reach a little into the next tile.
        let parts = [old.bounds(of: changed), new.bounds(of: changed)].compactMap { $0?.insetBy(dx: -2, dy: -2) }
        return (new, parts)
    }
}

/// A canvas between the pages of a notebook. A tap opens it.
final class CanvasPreviewView: PageView {
    private static let side: CGFloat = 34
    private let symbol = UIImageView(
        image: UIImage(systemName: "arrow.up.left.and.arrow.down.right")?
            .withConfiguration(UIImage.SymbolConfiguration(pointSize: 14, weight: .medium))
    )

    override init(_ page: PageID) {
        super.init(page)
        symbol.contentMode = .center
        symbol.tintColor = UIColor(Theme.accent)
        symbol.backgroundColor = UIColor(Theme.accent).withAlphaComponent(0.12)
        symbol.layer.cornerRadius = Self.side / 2
        symbol.bounds.size = CGSize(width: Self.side, height: Self.side)
        addSubview(symbol)
        accessibilityTraits = .button
    }

    /// The symbol has the same size whatever is on the canvas.
    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = 12 / placeScale
        symbol.transform = CGAffineTransform(scaleX: 1 / placeScale, y: 1 / placeScale)
        let distance = (Self.side / 2 + 10) / placeScale
        symbol.center = CGPoint(x: bounds.maxX - distance, y: bounds.minY + distance)
    }
}
