import CoreGraphics
import NotebookFormat
import NotebookRender

/// Everything that is needed to draw the current state of a page, away from the main actor.
nonisolated struct PageDrawing: Sendable {
    /// A part of the page that is shown sharper than the rest. The scale is in pixels for each point of the page.
    struct Detail: Hashable, Sendable {
        let part: CGRect
        let scale: CGFloat
    }

    struct Patch: Sendable {
        let image: CGImage
        let part: CGRect
    }

    struct Result: Sendable {
        let picture: PagePicture
        /// The whole page, or only the part of it that has changed.
        var whole: CGImage?
        var patch: Patch?
        /// The same for the sharper part.
        var detail: Patch?
        var detailPatch: Patch?
    }

    let contents: PageContents
    /// The last picture of the page. What hasn't changed since is taken from it.
    var old: PagePicture?
    /// `nil` if the whole page has to be drawn.
    let changed: PageSelection?
    /// What is shown somewhere else.
    let hidden: PageSelection
    let scale: CGFloat
    let isDark: Bool
    var detail: Detail?

    @InkRendering
    func result() -> Result {
        let picture = PagePicture(contents.removing(hidden), reusing: old)
        var result = Result(picture: picture)
        guard let changed, let old else {
            result.whole = picture.image(of: CGRect(origin: .zero, size: picture.size), scale: scale, isDark: isDark)
            result.detail = detail.flatMap { patch($0.part, of: picture, scale: $0.scale) }
            return result
        }
        let bounds = [old.bounds(of: changed), picture.bounds(of: changed)].compactMap(\.self)
        guard let first = bounds.first else { return result }
        let part = bounds.dropFirst().reduce(first) { $0.union($1) }
        result.patch = patch(part, of: picture, scale: scale)
        result.detailPatch = detail.flatMap { patch(part.intersection($0.part), of: picture, scale: $0.scale) }
        return result
    }

    /// `nil` if nothing of this part is on the page.
    @InkRendering
    func patch(_ part: CGRect, of picture: PagePicture, scale: CGFloat) -> Patch? {
        guard !part.isNull else { return nil }
        let part = part.insetBy(dx: -2, dy: -2).aligned(to: scale)
            .intersection(CGRect(origin: .zero, size: picture.size))
        guard !part.isEmpty, let image = picture.image(of: part, scale: scale, isDark: isDark) else { return nil }
        return Patch(image: image, part: part)
    }
}

extension CGRect {
    /// The smallest rectangle around this one whose edges are between pixels. A patch would show a seam otherwise.
    fileprivate nonisolated func aligned(to scale: CGFloat) -> CGRect {
        let left = (minX * scale).rounded(.down) / scale
        let top = (minY * scale).rounded(.down) / scale
        let right = (maxX * scale).rounded(.up) / scale
        let bottom = (maxY * scale).rounded(.up) / scale
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}
