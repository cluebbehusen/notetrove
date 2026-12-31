import NotebookEditing
import NotebookFormat
import NotebookGeometry
import NotebookRender
import SwiftUI
import UIKit

/// What is different when a canvas is open instead of the pages of a notebook: it has no edges, dots instead of paper, and
/// another range of zoom.
final class CanvasBoard {
    private static let leastZoom: CGFloat = 0.05
    private static let largestZoom: CGFloat = 4
    /// Around everything, in points of the screen.
    private static let margin: CGFloat = 40

    let page: PageID
    private unowned let pages: PagesController
    private let dots = DotGrid()
    private var hasBegun = false
    /// What can be reached at all.
    private(set) var room = PageLayout.canvasRoom(around: nil)
    /// The box around everything, in the coordinates of the canvas. `nil` if it is empty.
    private var extent: CGRect?
    private var measuredRevision: Int?
    private var measuring: Task<Void, Never>?
    private var link: CADisplayLink?

    init(_ page: PageID, in pages: PagesController) {
        self.page = page
        self.pages = pages
    }

    private var scrollView: UIScrollView { pages.scrollView }

    func attach() {
        pages.view.layer.insertSublayer(dots.layer, at: 0)
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.maximumZoomScale = Self.largestZoom
    }

    func use(isDark: Bool) {
        let color = pages.session.pages[page]?.loaded?.contents.background.color ?? .white
        pages.view.backgroundColor = UIColor(cgColor: color.fillColor(isDark: isDark))
        dots.use(isDark: isDark)
        move()
    }

    /// Shows everything when the canvas is opened, as soon as it is known what is on it.
    func begin() {
        guard !hasBegun, pages.view.bounds.width > 0, let loaded = pages.session.pages[page]?.loaded else { return }
        hasBegun = true
        extent = loaded.contents.extent.map { CGRect($0) }
        measuredRevision = loaded.revision
        makeRoom()
        showEverything(isAnimated: false)
    }

    /// Follows a change of the contents. With thousands of strokes, someone who writes would notice how long it takes.
    func measure() {
        guard hasBegun, measuring == nil, let loaded = pages.session.pages[page]?.loaded,
            loaded.revision != measuredRevision
        else { return }
        measuring = Task { [weak self] in
            let extent = await Self.extent(of: loaded.contents)
            // The canvas can have been closed.
            guard let self else { return }
            measuring = nil
            self.extent = extent
            // Nothing may move under the pen. Lifting it leads here again.
            guard !pages.session.isPenDown else { return }
            measuredRevision = loaded.revision
            makeRoom()
            updateLimits()
            measure()
        }
    }

    /// Another device can have added something far away. What can be seen stays where it is.
    private func makeRoom() {
        if let extent, room.contains(extent) { return }
        let (old, new) = (room, PageLayout.canvasRoom(around: extent))
        guard new != old else { return }
        let (offset, zoom) = (scrollView.contentOffset, scrollView.zoomScale)
        room = new
        pages.updateLayout()
        updateLimits()
        scrollView.contentOffset = CGPoint(
            x: offset.x + (old.minX - new.minX) * zoom,
            y: offset.y + (old.minY - new.minY) * zoom
        )
    }

    @concurrent
    private nonisolated static func extent(of contents: PageContents) async -> CGRect? {
        contents.extent.map { CGRect($0) }
    }

    /// Not larger than it was written. An empty canvas begins in the middle of the screen.
    func showEverything(isAnimated: Bool) {
        let (size, inset) = (pages.view.bounds.size, pages.view.safeAreaInsets)
        let extent = extent ?? .zero
        let scale = zoomForEverything
        // The bars cover more at the top than at the bottom.
        let middle = CGPoint(x: extent.midX, y: extent.midY - (inset.top - inset.bottom) / 2 / scale)
        // The scroll view would keep the zoom above it otherwise.
        scrollView.minimumZoomScale = min(scale, Self.leastZoom)
        let show = { [self] in
            scrollView.zoomScale = scale
            updateLimits()
            scrollView.contentOffset = CGPoint(
                x: (middle.x - room.minX) * scale - size.width / 2,
                y: (middle.y - room.minY) * scale - size.height / 2
            )
        }
        if isAnimated, !UIAccessibility.isReduceMotionEnabled {
            watch()
            UIView.animate(withDuration: 0.35, delay: 0, options: .curveEaseInOut, animations: show)
        } else {
            show()
            move()
        }
    }

    private var zoomForEverything: CGFloat {
        let (size, inset, extent) = (pages.view.bounds.size, pages.view.safeAreaInsets, extent ?? .zero)
        return min(
            max(size.width - 2 * Self.margin, 1) / max(extent.width, 1),
            max(size.height - inset.top - inset.bottom - 2 * Self.margin, 1) / max(extent.height, 1),
            1
        )
    }

    /// Someone can move one screen beyond what is on the canvas, and doesn't get lost.
    func updateLimits() {
        scrollView.minimumZoomScale = min(zoomForEverything, Self.leastZoom)
        let zoom = scrollView.zoomScale
        let size = pages.view.bounds.size
        let limits = (extent ?? .zero).insetBy(dx: -size.width / zoom, dy: -size.height / zoom)
        let insets = UIEdgeInsets(
            top: -(limits.minY - room.minY) * zoom,
            left: -(limits.minX - room.minX) * zoom,
            bottom: -(room.maxY - limits.maxY) * zoom,
            right: -(room.maxX - limits.maxX) * zoom
        )
        if scrollView.contentInset != insets { scrollView.contentInset = insets }
    }

    /// To be called after every movement.
    func move() {
        guard link == nil else { return }
        let origin = pages.content.convert(origin, to: pages.view)
        dots.place(
            origin: origin,
            zoom: scrollView.zoomScale,
            in: pages.view.bounds,
            displayScale: pages.traitCollection.displayScale
        )
        look()
    }

    private func look() {
        guard let view = pages.pageViews[page] as? CanvasPageView else { return }
        view.look(
            at: view.convert(scrollView.bounds, from: scrollView),
            scale: scrollView.zoomScale * pages.traitCollection.displayScale
        )
    }

    /// Where the coordinates of the canvas begin, among all pages.
    private var origin: CGPoint {
        CGPoint(x: -room.minX, y: -room.minY)
    }

    // MARK: Animations

    /// The system only says where an animation ends. The dots follow what can be seen in between.
    func watch() {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(follow))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func follow() {
        guard let content = pages.content.layer.presentation(), let bounds = scrollView.layer.presentation()?.bounds
        else {
            return stopWatching()
        }
        let zoom = content.affineTransform().a
        dots.place(
            origin: CGPoint(
                x: content.frame.minX + origin.x * zoom - bounds.minX,
                y: content.frame.minY + origin.y * zoom - bounds.minY
            ),
            zoom: zoom,
            in: pages.view.bounds,
            displayScale: pages.traitCollection.displayScale
        )
        look()
        let isStill =
            abs(zoom - scrollView.zoomScale) < 0.000_1 && abs(bounds.minX - scrollView.bounds.minX) < 0.01
            && abs(bounds.minY - scrollView.bounds.minY) < 0.01
        if isStill, !scrollView.isZooming, !scrollView.isZoomBouncing { stopWatching() }
    }

    private func stopWatching() {
        stop()
        move()
    }

    /// To be called when the canvas is closed, maybe in the middle of an animation.
    func stop() {
        link?.invalidate()
        link = nil
    }
}
