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
    let touches = TouchWatcher()
    private(set) lazy var gestures = PageGestures(self)
    private(set) var pageViews: [PageID: PageView] = [:]
    /// The pages in the order in which they are laid out. The notebook can be ahead of it by an update.
    private var order: [PageID] = []
    private var layout = PageLayout([])
    /// Sizes stay known after a page was unloaded, so that nothing jumps.
    private var regions: [PageID: (region: PageLayout.Region, revision: Int)] = [:]
    /// A canvas that is open, instead of all pages.
    private(set) lazy var board = canvasID.map { CanvasBoard($0, in: self) }
    private let canvasID: PageID?
    /// Whether an open canvas lies on top. Nothing has to be drawn then.
    var isCovered = false {
        didSet {
            guard isCovered != oldValue else { return }
            if isCovered { selection.deselect() } else { takeOver() }
            setNeedsUpdateProperties()
        }
    }
    private var hasFittedZoom = false
    private var margins = PageMargins(edge: .left)
    private var loading: Task<Void, Never>?
    /// The page of something that is being dragged. It stays, however far away it is.
    var heldPage: PageID?

    private(set) lazy var canvas = CanvasController(self)
    private(set) lazy var sketch = SketchController(self)
    private(set) lazy var eraser = EraserController(self)
    private(set) lazy var lasso = LassoController(self)
    private(set) lazy var selection = SelectionController(self)
    private(set) lazy var hover = HoverController(self)
    let traces = StrokeTraces()
    private var pencil: PencilController?

    init(
        session: NotebookSession,
        tools: ToolModel,
        settings: AppSettings,
        editor: EditorState,
        canvas: PageID? = nil
    ) {
        self.session = session
        self.tools = tools
        self.settings = settings
        self.editor = editor
        canvasID = canvas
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
        gestures.attach()
        touches.onTwoFingers = { [weak self] in self?.canvas.discardStroke() }
        touches.onTouch = { [weak self] in self?.editor.palette = nil }
        scrollView.addGestureRecognizer(touches)
        editor.showPage = { [weak self] in self?.scroll(to: $0) }
        editor.revealPage = { [weak self] in self?.reveal($0) }
        let pencil = PencilController(self)
        self.pencil = pencil
        editor.togglePalette = { [weak pencil] in pencil?.togglePalette() }
        editor.selectionActions = { [weak self] in self?.selection.perform($0) }
        editor.showEverything = { [weak self] in self?.board?.showEverything(isAnimated: true) }
        board?.attach()
        takeOver()
    }

    /// Only one of them is on top and has the pen.
    private func takeOver() {
        session.finishStroke = { [weak self] in self?.sketch.finish() }
        session.finishTyping = { [weak self] in self?.selection.labels.finish() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        board?.stop()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        keepingPosition {}
        updateVisiblePages()
    }

    /// Runs again whenever something changes that it has read.
    override func updateProperties() {
        super.updateProperties()
        guard !isCovered else { return }
        if let canvasID, session.pages[canvasID]?.isNoCanvas == true {
            // The pages say what has happened to it.
            editor.isCanvasGone = true
        }
        gestures.update()
        canvas.view.overrideUserInterfaceStyle = isDark ? .dark : .light
        // Nothing moves under the pen. Lifting it runs this again.
        if !session.isPenDown {
            updateMargins()
            updateLayout()
        }
        updateVisiblePages()
        board?.use(isDark: isDark)
        board?.begin()
        board?.measure()
        selection.refresh()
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

    func updateLayout() {
        if let board {
            let new = PageLayout(canvas: board.room)
            guard new != layout || order.isEmpty else { return }
            (order, layout) = ([board.page], new)
            keepingPosition {}
            return
        }
        let pages = session.pageList.pages
        for page in pages {
            guard let loaded = session.pages[page]?.loaded, regions[page]?.revision != loaded.revision else { continue }
            regions[page] = (PageLayout.Region(of: loaded.contents), loaded.revision)
        }
        let first = pages.lazy.compactMap { self.regions[$0]?.region }.first { !$0.isCanvas }
        let new = PageLayout(pages.map { regions[$0]?.region ?? first ?? .init(size: PageLayout.usualSize) })
        guard new != layout || pages != order else { return }
        keepingPosition {
            order = pages
            layout = new
        }
    }

    func updateVisiblePages() {
        guard view.bounds.width > 0 else { return }
        let visible = layout.pages(in: visibleRect.insetBy(dx: 0, dy: -visibleRect.height / 2))
        let wanted = Set(order[visible]).union(heldPage.map { [$0] } ?? [])
        // PencilKit reports a stroke a little after the pen is lifted, and its page has to be there then.
        for (id, view) in pageViews where !wanted.contains(id) && !session.isPenDown {
            view.removeFromSuperview()
            pageViews[id] = nil
        }
        for index in visible {
            let id = order[index]
            let pageView = view(of: id)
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

    /// It is only known after loading whether a page is a canvas.
    private func view(of id: PageID) -> PageView {
        if let known = pageViews[id] {
            let isCanvas = session.pages[id]?.loaded?.page.isCanvas
            if canvasID != nil || isCanvas == nil || isCanvas == (known is CanvasPreviewView) { return known }
            known.removeFromSuperview()
        }
        return addPageView(id)
    }

    private func addPageView(_ id: PageID) -> PageView {
        let isCanvas = session.pages[id]?.loaded?.page.isCanvas == true
        let pageView = canvasID != nil ? CanvasPageView(id) : isCanvas ? CanvasPreviewView(id) : PageView(id)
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
            if canvasID == nil { session.unloadPages(except: Set(nearPages).union(pageViews.keys)) }
            loading = nil
        }
    }

    /// Something else still lies on top, so there is nothing to animate.
    private func reveal(_ page: PageID) {
        updateLayout()
        guard let place = place(of: page), !visibleRect.contains(CGPoint(x: place.frame.midX, y: place.frame.midY))
        else {
            return
        }
        scroll(to: page, isAnimated: false)
    }

    func scroll(to page: PageID, isAnimated: Bool = !UIAccessibility.isReduceMotionEnabled) {
        guard let place = place(of: page) else { return }
        let inset = scrollView.adjustedContentInset
        let top = (place.frame.minY - PageLayout.margin) * scrollView.zoomScale - inset.top
        let last = scrollView.contentSize.height + inset.bottom - scrollView.bounds.height
        scrollView.setContentOffset(
            CGPoint(x: scrollView.contentOffset.x, y: max(min(top, last), -inset.top)),
            animated: isAnimated
        )
        updateVisiblePages()
    }

    func place(of page: PageID) -> PageLayout.Place? {
        order.firstIndex(of: page).map { layout.places[$0] }
    }

    /// A point of a page before everything that can be seen, so far that someone can scroll on while a stroke is finished.
    func beginning(on page: PageID) -> CGPoint? {
        place(of: page).map { place in
            let reserve = Self.reserve / scrollView.zoomScale
            return CGPoint(
                x: (place.region.minX + (visibleRect.minX - reserve - place.frame.minX) / place.scale).rounded(.down),
                y: (place.region.minY + (visibleRect.minY - reserve - place.frame.minY) / place.scale).rounded(.down)
            )
        }
    }

    /// In points of the screen.
    private static let reserve: CGFloat = 1000

    var middlePage: PageID? {
        layout.page(at: CGPoint(x: visibleRect.midX, y: visibleRect.midY)).map { order[$0] }
    }

    /// A page that can be written on, near the middle. A large canvas between the pages has a very small scale.
    var pageForPen: PageID? {
        let visible = layout.pages(in: visibleRect).map { order[$0] }
        return [middlePage].compactMap(\.self).first { !(pageViews[$0] is CanvasPreviewView) }
            ?? visible.first { !(pageViews[$0] is CanvasPreviewView) }
    }

    /// The canvas at a point among other pages, where it can only be opened.
    func canvasPreview(at point: CGPoint) -> PageID? {
        pageViews.values.first { $0 is CanvasPreviewView && $0.frame.contains(point) }?.page
    }

    /// The page at a point, or the nearest one if there is none.
    func editablePage(at point: CGPoint) -> Target? {
        guard let id = layout.page(at: point).map({ order[$0] }), let view = pageViews[id],
            let page = session.pages[id]?.loaded, page.isEditable, !(view is CanvasPreviewView)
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
    var visibleRect: CGRect {
        content.convert(scrollView.bounds, from: scrollView)
    }

    private var fittingZoom: CGFloat {
        max(margins.pageWidth(in: view.bounds.width) / layout.size.width, 0.1)
    }

    /// Changes the layout, and then scrolls so that the same part of the same page is at the top as before.
    private func keepingPosition(_ change: () -> Void) {
        if let board {
            placeContent()
            board.begin()
            board.move()
            canvas.place()
            return
        }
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

    func updateInsets() {
        if let board { return board.updateLimits() }
        let insets = margins.insets(contentWidth: scrollView.contentSize.width, in: view.bounds.width)
        guard scrollView.contentInset != insets else { return }
        scrollView.contentInset = insets
        if scrollView.contentSize.width + insets.left + insets.right <= view.bounds.width + 1 {
            scrollView.contentOffset.x = -insets.left
        }
    }
}
