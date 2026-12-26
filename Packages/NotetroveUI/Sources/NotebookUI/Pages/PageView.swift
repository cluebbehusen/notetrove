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
final class PageView: UIView {
    /// With more of these, drawing the page once is cheaper.
    private static let mostPatches = 24

    let page: PageID
    private var loaded: LoadedPage?
    private var picture: PagePicture?
    private let base = LayeredImage()
    private let detail = LayeredImage()
    private let message = PageMessageView()
    /// Drawings are made one after the other, so that a later one never ends up below an earlier one.
    private var drawing: Task<Void, Never>?
    private var pendingDrawings = 0
    private var shownDetail: PageDrawing.Detail?
    private var wantedDetail: PageDrawing.Detail?
    /// Strokes that are shown somewhere else while they are moved.
    private var movedStrokes: Set<StrokeID> = []
    /// Strokes that are still shown by the canvas. A highlight would look darker if it were here too.
    private var canvasStrokes: Set<StrokeID> = []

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
        base.layer.frame = bounds
        detail.layer.frame = bounds
        message.frame = bounds
    }

    /// The view keeps the size of the page as its own coordinates.
    func place(_ place: PageLayout.Place) {
        placeScale = place.scale
        let size = CGSize(width: place.frame.width / place.scale, height: place.frame.height / place.scale)
        if bounds.size != size { bounds.size = size }
        transform = CGAffineTransform(scaleX: place.scale, y: place.scale)
        center = CGPoint(x: place.frame.midX, y: place.frame.midY)
    }

    private func updateColor() {
        overrideUserInterfaceStyle = isDark ? .dark : .light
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
            then?()
            return
        }
        let old = loaded
        guard new.revision != old?.revision || new.page.clock != old?.page.clock else {
            runAfterDrawing(then)
            return
        }
        loaded = new
        accessibilityValue = "\(new.layers.reduce(0) { $0 + $1.strokes.count }) strokes"
        draw(changed: old.flatMap { Self.changedStrokes(from: $0, to: new) }, then: then)
    }

    /// Hides strokes that are moved, and shows the ones from before again.
    func hide(_ strokes: Set<StrokeID>, then: (() -> Void)? = nil) {
        let changed = strokes.symmetricDifference(movedStrokes)
        movedStrokes = strokes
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
        draw(changed: strokes, then: then)
    }

    /// `nil` if so much has changed that the whole page has to be drawn.
    private static func changedStrokes(from old: LoadedPage, to new: LoadedPage) -> Set<StrokeID>? {
        guard old.contents.background == new.contents.background, old.layers.count == new.layers.count else {
            return nil
        }
        var changed: Set<StrokeID> = []
        for (before, after) in zip(old.layers, new.layers) {
            for change in after.strokes.difference(from: before.strokes) {
                switch change {
                case .insert(_, let stroke, _), .remove(_, let stroke, _): changed.insert(stroke.id)
                }
            }
        }
        return changed
    }

    // MARK: Drawing

    private func redraw() {
        draw(changed: nil, then: nil)
    }

    private func draw(changed: Set<StrokeID>?, then: (() -> Void)?) {
        guard let loaded else {
            then?()
            return
        }
        let request = PageDrawing(
            contents: loaded.contents,
            changed: base.patches.count + pendingDrawings < Self.mostPatches ? changed : nil,
            hidden: movedStrokes.union(canvasStrokes),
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

    private func enqueue(_ work: @escaping (PageView) async -> Void) {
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

    private static func withoutAnimation(_ change: () -> Void) {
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
                hidden: [],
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
