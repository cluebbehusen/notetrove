import Accessibility
import NotebookEditing
import NotebookFormat
import NotebookRender
import NotebookStore
import SwiftUI
import UIKit

/// Shows a page with its finished ink as images.
///
/// A picture of the whole page lies at the bottom. A changed part gets a small picture on top, because drawing it takes a
/// few milliseconds and the whole page many. At high zoom, a sharper picture covers what can be seen.
class PageView: UIView, AXCustomContentProvider {
    /// With more of these, drawing the page once is cheaper.
    private static let mostPatches = 24

    let page: PageID
    private(set) var loaded: LoadedPage?
    var picture: PagePicture?
    private let base = LayeredImage()
    private let detail = LayeredImage()
    private let message = PageMessageView()
    /// Drawings are made one after the other, so that a later one never ends up below an earlier one.
    private var drawing: Task<Void, Never>?
    private var pendingDrawings = 0
    private var shownDetail: PageDrawing.Detail?
    private var wantedDetail: PageDrawing.Detail?
    /// What is shown somewhere else while it is moved.
    private var moved = PageSelection()
    /// Strokes that are still shown by the canvas. A highlight would look darker if it were here too.
    private var canvasStrokes: Set<StrokeID> = []

    /// The text in shapes and on connectors.
    private var labels: [String] = []
    /// Read out on request.
    var accessibilityCustomContent: [AXCustomContent]? {
        get { labels.map { AXCustomContent(label: "Label", value: $0) } }
        set { _ = newValue }
    }

    /// How large one point of the page is in the content.
    private(set) var placeScale: CGFloat = 1

    /// Pixels for each point of the page when the whole page is drawn.
    var baseScale: CGFloat = 2 {
        didSet { if abs(baseScale - oldValue) > 0.01 { redraw() } }
    }

    var isDark = false {
        didSet {
            guard isDark != oldValue else { return }
            updateColor()
            redraw()
        }
    }

    init(_ page: PageID) {
        self.page = page
        super.init(frame: .zero)
        updateColor()
        backgroundColor = UIColor(Theme.paper)
        layer.addSublayer(base.layer)
        layer.addSublayer(detail.layer)
        clipsToBounds = true
        isAccessibilityElement = true
        accessibilityIdentifier = "page"
        addSubview(message)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("not used")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for layer in [base.layer, detail.layer] {
            layer.bounds = bounds
            layer.frame = bounds
        }
        message.frame = bounds
    }

    /// The view keeps the size of the page as its own coordinates.
    func place(_ place: PageLayout.Place) {
        placeScale = place.scale
        if bounds != place.region {
            bounds = place.region
            // A canvas shows more or less than before.
            if loaded != nil { redraw() }
        }
        transform = CGAffineTransform(scaleX: place.scale, y: place.scale)
        center = CGPoint(x: place.frame.midX, y: place.frame.midY)
    }

    private func updateColor() {
        overrideUserInterfaceStyle = isDark ? .dark : .light
    }

    /// How many pixels of the screen a point of the page has.
    var pixelScale: CGFloat {
        let size = convert(CGRect(x: 0, y: 0, width: 1, height: 1), to: nil).width
        return max(size, placeScale) * traitCollection.displayScale
    }

    /// Leads from the coordinates of the page to those of the content.
    var placeInContent: CGAffineTransform {
        CGAffineTransform(
            a: placeScale,
            b: 0,
            c: 0,
            d: placeScale,
            tx: frame.minX - bounds.minX * placeScale,
            ty: frame.minY - bounds.minY * placeScale
        )
    }

    // MARK: Contents

    /// Shows the current state of the page. `then` runs in the same frame in which it can be seen.
    func show(_ presentation: PagePresentation?, then: (() -> Void)? = nil) {
        message.show(presentation)
        accessibilityHint = message.text
        guard let new = presentation?.loaded else {
            loaded = nil
            picture = nil
            base.show(nil)
            showDetail(nil)
            accessibilityValue = nil
            labels = []
            then?()
            return
        }
        let old = loaded
        guard new.revision != old?.revision || new.page.clock != old?.page.clock else {
            runAfterDrawing(then)
            return
        }
        loaded = new
        labels = new.contents.labels
        accessibilityValue = Wording.contents(of: new)
        draw(changed: old.flatMap { new.contents.changes(since: $0.contents) }, then: then)
    }

    /// Hides what is moved, and shows what was moved before again.
    func hide(_ selection: PageSelection, then: (() -> Void)? = nil) {
        let changed = PageSelection(
            strokes: selection.strokes.symmetricDifference(moved.strokes),
            items: selection.items.symmetricDifference(moved.items)
        )
        moved = selection
        if changed.isEmpty {
            runAfterDrawing(then)
        } else {
            draw(changed: changed, then: then)
        }
    }

    /// Leaves out a new stroke that the canvas shows. To be called before the stroke is added to the page.
    func leaveToCanvas(_ stroke: StrokeID) {
        canvasStrokes.insert(stroke)
    }

    func takeFromCanvas(_ strokes: Set<StrokeID>, then: @escaping () -> Void) {
        canvasStrokes.subtract(strokes)
        draw(changed: PageSelection(strokes: strokes), then: then)
    }

    // MARK: Drawing

    func redraw() {
        draw(changed: nil, then: nil)
    }

    /// What is shown somewhere else.
    var shownElsewhere: PageSelection {
        PageSelection(strokes: moved.strokes.union(canvasStrokes), items: moved.items)
    }

    func draw(changed: PageSelection?, then: (() -> Void)?) {
        guard let loaded else {
            then?()
            return
        }
        let request = PageDrawing(
            contents: loaded.contents,
            changed: base.patches.count + pendingDrawings < Self.mostPatches ? changed : nil,
            hidden: shownElsewhere,
            region: bounds,
            scale: baseScale,
            isDark: isDark
        )
        enqueue { view in
            var request = request
            request.old = view.picture
            request.detail = view.shownDetail
            let result = await request.result()
            Self.withoutAnimation {
                view.show(result, for: request)
                then?()
            }
        }
    }

    func enqueue(_ work: @escaping (PageView) async -> Void) {
        let previous = drawing
        pendingDrawings += 1
        // The view stays until everything is drawn, even if it was scrolled away. The canvas waits for the end.
        drawing = Task {
            await previous?.value
            await work(self)
            pendingDrawings -= 1
        }
    }

    private func runAfterDrawing(_ then: (() -> Void)?) {
        guard let then else { return }
        if pendingDrawings == 0 {
            then()
        } else {
            enqueue { _ in then() }
        }
    }

    private func show(_ result: PageDrawing.Result, for request: PageDrawing) {
        // The page may have been taken away in the meantime.
        guard loaded != nil else { return }
        picture = result.picture
        if let image = result.whole {
            base.show(PageDrawing.Patch(image: image, part: bounds))
        }
        if let patch = result.patch { base.add(patch) }
        // Someone can have zoomed out in the meantime. The sharp part would stay on top of all later changes.
        guard shownDetail == request.detail else { return }
        if let image = result.detail { detail.show(image) }
        if let patch = result.detailPatch { detail.add(patch) }
    }

    static func withoutAnimation(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    // MARK: Zoom

    /// Draws a part of the page sharply if the picture of the whole page isn't sharp enough for this scale.
    func showDetail(_ new: PageDrawing.Detail?) {
        let new = new.flatMap { $0.part.isEmpty || $0.scale <= baseScale * 1.05 ? nil : $0 }
        guard new != wantedDetail else { return }
        wantedDetail = new
        guard let new else {
            shownDetail = nil
            detail.show(nil)
            return
        }
        enqueue { view in
            guard view.wantedDetail == new, let picture = view.picture, let loaded = view.loaded else { return }
            let request = PageDrawing(
                contents: loaded.contents,
                changed: nil,
                hidden: PageSelection(),
                region: view.bounds,
                scale: new.scale,
                isDark: view.isDark
            )
            let image = await request.patch(new.part, of: picture, scale: new.scale)
            guard view.wantedDetail == new else { return }
            Self.withoutAnimation {
                view.shownDetail = new
                view.detail.show(image)
            }
        }
    }
}

/// A picture with smaller and newer ones on top.
private final class LayeredImage {
    let layer = CALayer()
    private(set) var patches: [CALayer] = []
    private let image = CALayer()

    init() {
        layer.addSublayer(image)
    }

    func show(_ new: PageDrawing.Patch?) {
        image.contents = new?.image
        image.frame = new?.part ?? .zero
        for patch in patches {
            patch.removeFromSuperlayer()
        }
        patches = []
    }

    func add(_ new: PageDrawing.Patch) {
        let patch = CALayer()
        patch.contents = new.image
        patch.frame = new.part
        layer.addSublayer(patch)
        patches.append(patch)
    }
}
