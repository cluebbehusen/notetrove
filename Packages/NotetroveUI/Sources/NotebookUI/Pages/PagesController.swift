import NotebookEditing
import NotebookFormat
import PencilKit
import SwiftUI
import UIKit

/// The pages of a notebook in one scroll view, and the pen on top of them.
final class PagesController: UIViewController {
    /// A page that can be changed, and a point in its coordinates.
    struct Target {
        let view: PageView
        let page: LoadedPage
        let point: CGPoint
    }

    let session: NotebookSession
    let tools: ToolModel
    let settings: AppSettings
    let editor: EditorState

    let scrollView = PagesScrollView()
    let content = UIView()
    private let penGesture = PenGesture()
    /// The tool that the current movement began with. It can be changed on the way.
    private var usedTool: Tool?
    let touches = TouchWatcher()
    private(set) var pageViews: [PageID: PageView] = [:]
    /// The pages in the order in which they are laid out. The notebook can be ahead of it by an update.
    private var order: [PageID] = []
    private var layout = PageLayout([])
    /// Sizes stay known after a page was unloaded, so that nothing jumps.
    private var sizes: [PageID: CGSize] = [:]
    private var hasFittedZoom = false
    private var margins = PageMargins(edge: .left)
    private var loading: Task<Void, Never>?
    /// The page of something that is being dragged. It stays, however far away it is.
    var heldPage: PageID?

    private lazy var canvas = CanvasController(self)
    private(set) lazy var eraser = EraserController(self)
    private(set) lazy var lasso = LassoController(self)
    private(set) lazy var hover = HoverController(self)
    let traces = StrokeTraces()
    private var pencil: PencilController?

    init(session: NotebookSession, tools: ToolModel, settings: AppSettings, editor: EditorState) {
        self.session = session
        self.tools = tools
        self.settings = settings
        self.editor = editor
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("not used")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(Theme.desk)
        scrollView.frame = view.bounds
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollView.delegate = self
        scrollView.alwaysBounceVertical = true
        scrollView.backgroundColor = .clear
        scrollView.accessibilityIdentifier = "pages"
        view.addSubview(scrollView)
        scrollView.addSubview(content)
        scrollView.addSubview(canvas.view)
        penGesture.onPen = { [weak self] phase, positions in self?.pen(phase, positions) }
        penGesture.delegate = self
        scrollView.addGestureRecognizer(penGesture)
        touches.onTwoFingers = { [weak self] in self?.canvas.discardStroke() }
        touches.onTouch = { [weak self] in self?.editor.palette = nil }
        scrollView.addGestureRecognizer(touches)
        editor.showPage = { [weak self] in self?.scroll(to: $0) }
        let pencil = PencilController(self)
        self.pencil = pencil
        editor.togglePalette = { [weak pencil] in pencil?.togglePalette() }
        editor.selectionActions = { [weak self] in self?.lasso.perform($0) }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        keepingPosition {}
        updateVisiblePages()
    }

    /// Runs again whenever something changes that it has read.
    override func updateProperties() {
        super.updateProperties()
        updateTools()
        // Nothing moves under the pen. Lifting it runs this again.
        if !session.isPenDown {
            updateMargins()
            updateLayout()
        }
        updateVisiblePages()
        lasso.refresh()
        hover.refresh()
    }

    private var isDark: Bool {
        settings.showsDarkPaper(for: session.pageList, isDark: traitCollection.userInterfaceStyle == .dark)
    }
}

// MARK: - Pages

extension PagesController {
    private func updateMargins() {
        let new = PageMargins(edge: settings.railEdge)
        guard new != margins else { return }
        keepingPosition { margins = new }
    }

    private func updateLayout() {
        let pages = session.pageList.pages
        for page in pages {
            if let loaded = session.pages[page]?.loaded {
                sizes[page] = CGSize(width: loaded.page.width, height: loaded.page.height)
            }
        }
        let first = pages.first.flatMap { sizes[$0] } ?? PageLayout.usualSize
        let new = PageLayout(pages.map { sizes[$0] ?? first })
        guard new != layout || pages != order else { return }
        keepingPosition {
            order = pages
            layout = new
        }
    }

    private func updateVisiblePages() {
        guard view.bounds.width > 0 else { return }
        let visible = layout.pages(in: visibleRect.insetBy(dx: 0, dy: -visibleRect.height / 2))
        let wanted = Set(order[visible]).union(heldPage.map { [$0] } ?? [])
        for (id, view) in pageViews where !wanted.contains(id) {
            view.removeFromSuperview()
            pageViews[id] = nil
        }
        for index in visible {
            let id = order[index]
            let pageView = pageViews[id] ?? addPageView(id)
            pageView.place(layout.places[index])
            pageView.isDark = isDark
            pageView.baseScale = fittingZoom * layout.places[index].scale * traitCollection.displayScale
            pageView.accessibilityLabel = "Page \(index + 1) of \(order.count)"
            pageView.show(session.pages[id])
        }
        loadPages()
        let current = middlePage.flatMap(order.firstIndex).map { $0 + 1 } ?? 1
        if editor.currentPage != current {
            editor.currentPage = current
        }
    }

    private func addPageView(_ id: PageID) -> PageView {
        let pageView = PageView(id)
        content.insertSubview(pageView, at: 0)
        pageViews[id] = pageView
        return pageView
    }

    /// The pages that can be seen soon.
    private var nearPages: ArraySlice<PageID> {
        let visible = layout.pages(in: visibleRect)
        return order[(visible.lowerBound - 3..<visible.upperBound + 3).clamped(to: order.indices)]
    }

    private func loadPages() {
        guard loading == nil, nearPages.contains(where: { session.pages[$0] == nil }) else { return }
        loading = Task {
            // Scrolling goes on while a page is read, so what is needed next is decided anew each time.
            while let next = nearPages.first(where: { session.pages[$0] == nil }) {
                await session.load(next)
            }
            session.unloadPages(except: Set(nearPages).union(pageViews.keys))
            loading = nil
        }
    }

    func scroll(to page: PageID) {
        guard let place = place(of: page) else { return }
        let inset = scrollView.adjustedContentInset
        let top = (place.frame.minY - PageLayout.margin) * scrollView.zoomScale - inset.top
        let last = scrollView.contentSize.height + inset.bottom - scrollView.bounds.height
        scrollView.setContentOffset(
            CGPoint(x: scrollView.contentOffset.x, y: max(min(top, last), -inset.top)),
            animated: !UIAccessibility.isReduceMotionEnabled
        )
        updateVisiblePages()
    }

    func place(of page: PageID) -> PageLayout.Place? {
        order.firstIndex(of: page).map { layout.places[$0] }
    }

    var middlePage: PageID? {
        layout.page(at: CGPoint(x: visibleRect.midX, y: visibleRect.midY)).map { order[$0] }
    }

    /// The page at a point, or the nearest one if there is none.
    func editablePage(at point: CGPoint) -> Target? {
        guard let id = layout.page(at: point).map({ order[$0] }), let view = pageViews[id],
            let page = session.pages[id]?.loaded, page.isEditable
        else { return nil }
        return Target(view: view, page: page, point: view.convert(point, from: content))
    }

    /// Shows the current state of a page at once, and not only with the next update.
    func show(_ page: PageID, then: (() -> Void)? = nil) {
        guard let view = pageViews[page] else {
            then?()
            return
        }
        view.show(session.pages[page], then: then)
    }

    func showFromCanvas(_ strokes: Set<StrokeID>, on page: PageID, then: @escaping () -> Void) {
        guard let view = pageViews[page] else { return then() }
        view.show(session.pages[page])
        view.takeFromCanvas(strokes, then: then)
    }
}

// MARK: - Zoom

extension PagesController {
    private static let largestZoom: CGFloat = 8
    /// The part of the content that can be seen.
    private var visibleRect: CGRect {
        content.convert(scrollView.bounds, from: scrollView)
    }

    private var fittingZoom: CGFloat {
        max(margins.pageWidth(in: view.bounds.width) / layout.size.width, 0.1)
    }

    /// Changes the layout, and then scrolls so that the same part of the same page is at the top as before.
    private func keepingPosition(_ change: () -> Void) {
        let top = visibleRect.minY + scrollView.adjustedContentInset.top / scrollView.zoomScale
        let page = layout.page(at: CGPoint(x: visibleRect.midX, y: top)).map { order[$0] }
        let distance = top - (page.flatMap(place)?.frame.minY ?? 0)
        change()
        fitZoom()
        placeContent()
        if let place = page.flatMap(place) {
            let offset = (place.frame.minY + distance) * scrollView.zoomScale - scrollView.adjustedContentInset.top
            if abs(offset - scrollView.contentOffset.y) > 0.5 {
                scrollView.contentOffset.y = offset
            }
        }
        canvas.place()
    }

    /// Keeps the zoom at the width of the page until someone has changed it.
    private func fitZoom() {
        guard view.bounds.width > 0 else { return }
        let wasFitting = !hasFittedZoom || abs(scrollView.zoomScale - scrollView.minimumZoomScale * 2) < 0.001
        scrollView.minimumZoomScale = fittingZoom / 2
        scrollView.maximumZoomScale = Self.largestZoom
        if wasFitting {
            scrollView.zoomScale = fittingZoom
            hasFittedZoom = true
        }
    }

    private func placeContent() {
        let zoom = scrollView.zoomScale
        content.bounds = CGRect(origin: .zero, size: layout.size)
        content.frame.origin = .zero
        scrollView.contentSize = CGSize(width: layout.size.width * zoom, height: layout.size.height * zoom)
        updateInsets()
    }

    private func updateInsets() {
        let insets = margins.insets(contentWidth: scrollView.contentSize.width, in: view.bounds.width)
        guard scrollView.contentInset != insets else { return }
        scrollView.contentInset = insets
        if scrollView.contentSize.width + insets.left + insets.right <= view.bounds.width + 1 {
            scrollView.contentOffset.x = -insets.left
        }
    }

    private func sharpen() {
        let scale = scrollView.zoomScale * traitCollection.displayScale
        for pageView in pageViews.values {
            let part = pageView.convert(visibleRect, from: content).intersection(pageView.bounds)
            pageView.showDetail(part.isNull ? nil : .init(part: part, scale: scale * pageView.placeScale))
        }
    }
}

// MARK: - Tools

extension PagesController {
    private func updateTools() {
        let pencil = UITouch.TouchType.pencil.rawValue as NSNumber
        let fingers = [UITouch.TouchType.direct, .indirectPointer].map { $0.rawValue as NSNumber }
        canvas.use(tools.preset)
        canvas.view.drawingPolicy = settings.drawsWithFinger ? .anyInput : .pencilOnly
        canvas.view.overrideUserInterfaceStyle = isDark ? .dark : .light
        penGesture.isEnabled = tools.preset == nil
        penGesture.allowedTouchTypes = settings.drawsWithFinger ? [pencil] + fingers : [pencil]
        scrollView.panGestureRecognizer.allowedTouchTypes = fingers
        scrollView.panGestureRecognizer.minimumNumberOfTouches = settings.drawsWithFinger ? 2 : 1
        if tools.tool != .lasso, usedTool == nil {
            lasso.deselect()
        }
    }

    /// Pages stay where they are while someone draws with the Pencil, even if a hand touches the screen.
    func setDrawing(_ isDrawing: Bool, withPencil isPencil: Bool) {
        let canScroll = !isDrawing || !isPencil
        scrollView.isScrollEnabled = canScroll
        scrollView.pinchGestureRecognizer?.isEnabled = canScroll
    }

    private func pen(_ phase: PenGesture.Phase, _ positions: [CGPoint]) {
        let points = positions.map { content.convert($0, from: scrollView) }
        if phase == .began {
            usedTool = tools.tool
            hover.hide()
        }
        if usedTool == .eraser {
            eraser.pen(phase, points)
        } else {
            lasso.pen(phase, points)
        }
        let isDown = phase == .began || phase == .moved
        if !isDown {
            usedTool = nil
        }
        session.isPenDown = isDown
        setDrawing(isDown, withPencil: penGesture.isPencil)
    }
}

// MARK: - Scrolling

extension PagesController: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        content
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        hover.hide()
        canvas.place()
        updateVisiblePages()
        let isScrolling = scrollView.isDragging || scrollView.isDecelerating
        if editor.isScrolling != isScrolling {
            editor.isScrolling = isScrolling
        }
        lasso.refresh()
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        updateInsets()
        canvas.place()
        hover.hide()
        lasso.updateAppearance()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        finishScrolling()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate: Bool) {
        if !willDecelerate { finishScrolling() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        finishScrolling()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        finishScrolling()
    }

    private func finishScrolling() {
        editor.isScrolling = false
        sharpen()
        lasso.refresh()
    }
}

// MARK: - Gestures

extension PagesController: UIGestureRecognizerDelegate {
    /// Two fingers scroll and zoom while a tool waits for one.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
