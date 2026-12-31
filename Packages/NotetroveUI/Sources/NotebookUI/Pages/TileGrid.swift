import NotebookRender
import UIKit

/// The contents of a canvas as square pictures. Only those near what can be seen exist.
///
/// Every level is about 1.4 times as sharp as the one before. While someone zooms, the pictures of the last level stay until
/// the new ones are there.
final class TileGrid {
    private struct Key: Hashable {
        let column: Int
        let row: Int
    }

    private final class Level {
        let layer = CALayer()
        /// In pixels for each point of the canvas.
        let scale: CGFloat
        /// `nil` for tiles that have to be drawn.
        var tiles: [Key: CALayer] = [:]

        init(scale: CGFloat) {
            self.scale = scale
        }

        private var side: CGFloat { TileGrid.pixels / scale }

        func rect(_ key: Key) -> CGRect {
            CGRect(x: CGFloat(key.column) * side, y: CGFloat(key.row) * side, width: side, height: side)
        }

        func keys(in rect: CGRect) -> [Key] {
            func range(_ start: CGFloat, _ end: CGFloat) -> ClosedRange<Int> {
                Int((start / side).rounded(.down))...Int((end / side).rounded(.down))
            }
            return range(rect.minY, rect.maxY).flatMap { row in
                range(rect.minX, rect.maxX).map { Key(column: $0, row: row) }
            }
        }

        func show(_ image: CGImage?, at key: Key) {
            let tile = tiles[key] ?? CALayer()
            tile.frame = rect(key)
            tile.contents = image
            if tile.superlayer == nil { layer.addSublayer(tile) }
            tiles[key] = tile
        }

        /// Removes tiles, given their key and place.
        func remove(where isUnwanted: (Key, CGRect) -> Bool) {
            for key in tiles.keys where isUnwanted(key, rect(key)) {
                tiles.removeValue(forKey: key)?.removeFromSuperlayer()
            }
        }
    }

    private static let pixels: CGFloat = 512
    /// So many are drawn before the first of them can be seen.
    private static let batch = 6

    let layer = CALayer()
    private var picture: PagePicture?
    private var isDark = false
    /// Different after every change, so that a tile that was begun before isn't shown.
    private var version = 0
    private var level = Level(scale: 1)
    private var last: Level?
    private var visible = CGRect.zero
    private var filling: Task<Void, Never>?

    init() {
        layer.addSublayer(level.layer)
    }

    /// To be called for every movement. `scale` is in pixels for each point of the canvas.
    func look(at visible: CGRect, scale: CGFloat) {
        guard scale > 0, !visible.isEmpty else { return }
        self.visible = visible
        let sharp = pow(2, (log2(scale) * 2).rounded(.up) / 2)
        if abs(sharp - level.scale) > 0.001 * sharp { use(Level(scale: sharp)) }
        // On a large iPad, a screen full of tiles takes about 25 MB.
        let near = visible.insetBy(dx: -visible.width / 2, dy: -visible.height / 2)
        level.remove { _, rect in !rect.intersects(near) }
        fill()
    }

    private func use(_ new: Level) {
        // A level that has nothing to show yet isn't worth keeping.
        if !level.tiles.isEmpty {
            last?.layer.removeFromSuperlayer()
            last = level
        } else {
            level.layer.removeFromSuperlayer()
        }
        level = new
        layer.addSublayer(new.layer)
    }

    /// Draws what has changed, or everything. The result shows all of it at once.
    func redraw(_ parts: [CGRect]?, with picture: PagePicture, isDark: Bool) async -> () -> Void {
        version += 1
        self.picture = picture
        self.isDark = isDark
        let level = level
        func hasChanged(_ rect: CGRect) -> Bool { parts?.contains { $0.intersects(rect) } ?? true }
        // A tile that wasn't there yet counts too, because a new stroke leaves the canvas of PencilKit after this.
        let seen = level.keys(in: visible).filter { hasChanged(level.rect($0)) }
        let images = await Self.draw(seen.map(level.rect), of: picture, scale: level.scale, isDark: isDark)
        return { [self] in
            for (key, image) in zip(seen, images) { level.show(image, at: key) }
            level.remove { key, rect in !seen.contains(key) && hasChanged(rect) }
            // It would show the old state behind the new one. If someone has zoomed in the meantime, this level is the last
            // one, and shows the change until the next one is ready.
            if level !== last { last?.remove { _, rect in hasChanged(rect) } }
            dropLastIfCovered()
            fill()
        }
    }

    private var missing: [Key] {
        let middle = CGPoint(x: visible.midX, y: visible.midY)
        func distance(_ key: Key) -> CGFloat {
            let rect = level.rect(key)
            return hypot(rect.midX - middle.x, rect.midY - middle.y)
        }
        let near = visible.insetBy(dx: -visible.width * 0.3, dy: -visible.height * 0.3)
        return level.keys(in: near).filter { level.tiles[$0] == nil }.sorted { distance($0) < distance($1) }
    }

    private func fill() {
        guard filling == nil, picture != nil, !missing.isEmpty else { return }
        filling = Task {
            while let picture, case let keys = Array(missing.prefix(Self.batch)), !keys.isEmpty {
                let (level, version) = (level, version)
                let images = await Self.draw(keys.map(level.rect), of: picture, scale: level.scale, isDark: isDark)
                guard level === self.level, version == self.version else { continue }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                for (key, image) in zip(keys, images) { level.show(image, at: key) }
                dropLastIfCovered()
                CATransaction.commit()
            }
            filling = nil
        }
    }

    private func dropLastIfCovered() {
        guard !missing.contains(where: { level.rect($0).intersects(visible) }) else { return }
        last?.layer.removeFromSuperlayer()
        last = nil
    }

    @InkRendering
    private static func draw(_ rects: [CGRect], of picture: PagePicture, scale: CGFloat, isDark: Bool) -> [CGImage?] {
        // An empty tile takes no memory.
        rects.map { picture.isEmpty(in: $0) ? nil : picture.objectsImage(of: $0, scale: scale, isDark: isDark) }
    }
}
