import NotebookEditing
import NotebookFormat
import NotebookGeometry
import NotebookRender
import SwiftUI
import UIKit

/// Types the text of a shape or a connector where it will be. It becomes part of the page when someone goes on with
/// something else.
final class LabelEditor: NSObject {
    private struct Typing {
        let id: ItemID
        let page: PageView
        /// What was there before, or an empty text.
        let text: ItemText
        let view: LabelView
    }

    /// Between the shape and the keyboard.
    private static let keyboardGap: CGFloat = 24

    private unowned let pages: PagesController
    private lazy var preview = ItemPreview(in: pages.content.layer)
    private var typing: Typing?
    /// The shape or the connector as it looks with what has been typed.
    private(set) var item: PageItem?

    init(_ pages: PagesController) {
        self.pages = pages
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(makeRoom),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )
    }

    var isTyping: Bool { typing != nil }

    func contains(_ touch: UITouch) -> Bool {
        typing.map { touch.view?.isDescendant(of: $0.view) == true } ?? false
    }

    // MARK: Typing

    func begin(_ item: PageItem, on page: PageView) {
        finish()
        let text = item.label ?? ItemText("", color: Self.color)
        let view = LabelView()
        view.delegate = self
        view.onEscape = { [weak self] in self?.pages.selection.deselect() }
        typing = Typing(id: item.id, page: page, text: text, view: view)
        self.item = item
        pages.heldPage = page.page
        pages.session.isTyping = true
        pages.scrollView.addSubview(view)
        view.text = text.plainText
        update()
        view.becomeFirstResponder()
        view.selectAll(nil)
    }

    /// The ink of the first pen.
    private static let color = PageColor(rgba: 0x1C22_30FF)

    /// The text becomes part of the page.
    func finish() {
        guard let typing else { return }
        self.typing = nil
        item = nil
        pages.heldPage = nil
        let words = typing.view.text ?? ""
        typing.view.delegate = nil
        typing.view.resignFirstResponder()
        typing.view.removeFromSuperview()
        if words != typing.text.plainText {
            let text = typing.text.changed(to: words)
            let selection = PageSelection(items: [typing.id])
            let isDone = pages.selection.change(selection, on: typing.page) { [$0.labeled(text, on: typing.page)] }
            // An undo can have taken the shape away in the meantime.
            if !isDone, !text.isBlank { pages.editor.hasLostStroke = true }
        }
        pages.session.isTyping = false
        typing.page.hide(PageSelection()) { [self] in
            if !isTyping { preview.hide() }
        }
        leaveKeyboard()
    }

    /// Shows the shape as it will be with this text. It gets taller if there isn't enough room.
    private func update() {
        guard let typing, let old = pages.session.pages[typing.page.page]?.loaded?.item(typing.id) else { return }
        let new = old.labeled(typing.text.changed(to: typing.view.text ?? ""), on: typing.page)
        item = new
        let followers = pages.session.pages[typing.page.page]?.loaded?.followers(of: [new]) ?? []
        preview.show([new.labeled(nil, on: typing.page)] + followers, on: typing.page, isSheer: true)
        typing.page.hide(PageSelection(items: Set([new.id] + followers.map(\.id))))
        place()
        pages.selection.showFrame()
    }

    /// Keeps the text in its place while someone scrolls or zooms.
    func place() {
        guard let typing, let area = item?.typingArea else { return }
        let scale = pages.scrollView.zoomScale * typing.page.placeScale
        typing.view.show(typing.text, scale: scale, isDark: typing.page.isDark)
        let width = area.rect.width * scale
        let height = typing.view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        typing.view.transform = .identity
        typing.view.bounds.size = CGSize(width: width, height: height)
        typing.view.center = pages.scrollView.convert(
            CGPoint(area.turn.applied(to: area.rect.center)),
            from: typing.page
        )
        typing.view.transform = CGAffineTransform(rotationAngle: atan2(area.turn.b, area.turn.a))
    }

    // MARK: The keyboard

    @objc private func makeRoom(_ notification: Notification) {
        guard let typing, let bounds = item?.bounds, let window = pages.view.window,
            let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
        else { return }
        let keyboard = pages.view.convert(frame, from: window.screen.coordinateSpace)
        let shape = pages.view.convert(CGRect(bounds), from: typing.page)
        // A floating keyboard can be moved out of the way.
        guard keyboard.maxY >= pages.view.bounds.maxY, keyboard.width >= pages.view.bounds.width else { return }
        let hidden = shape.maxY + Self.keyboardGap - keyboard.minY
        guard hidden > 0 else { return }
        let offset = pages.scrollView.contentOffset
        pages.scrollView.setContentOffset(CGPoint(x: offset.x, y: offset.y + hidden), animated: true)
    }

    /// The end of the last page can have moved up for the keyboard.
    private func leaveKeyboard() {
        let view = pages.scrollView
        let last = view.contentSize.height + view.adjustedContentInset.bottom - view.bounds.height
        let lowest = max(last, -view.adjustedContentInset.top)
        if view.contentOffset.y > lowest {
            view.setContentOffset(CGPoint(x: view.contentOffset.x, y: lowest), animated: true)
        }
    }
}

extension LabelEditor: UITextViewDelegate {
    func textViewDidChange(_ textView: UITextView) {
        update()
    }

    /// Someone has put the keyboard away.
    func textViewDidEndEditing(_ textView: UITextView) {
        finish()
        pages.selection.refresh()
    }
}

/// The text while someone types it.
final class LabelView: UITextView {
    var onEscape: (() -> Void)?
    private var shown: (size: Double, isDark: Bool)?

    init() {
        super.init(frame: .zero, textContainer: nil)
        backgroundColor = .clear
        isScrollEnabled = false
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        clipsToBounds = false
        tintColor = UIColor(Theme.accent)
        accessibilityIdentifier = "label"
        accessibilityLabel = "Text"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("not used")
    }

    /// With the font and the lines that the text will have on the page.
    func show(_ label: ItemText, scale: CGFloat, isDark: Bool) {
        let size = label.size * scale
        guard shown?.size != size || shown?.isDark != isDark else { return }
        shown = (size, isDark)
        let font = label.typingFont(size: size) as UIFont
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = label.paragraphs.first.map(\.alignment)?.textAlignment ?? .center
        paragraph.minimumLineHeight = size * ItemText.lineHeight
        paragraph.maximumLineHeight = paragraph.minimumLineHeight
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: UIColor(cgColor: label.color(isDark: isDark)), .paragraphStyle: paragraph,
            // The room above and below the letters is the same.
            .baselineOffset: (paragraph.minimumLineHeight - font.lineHeight) / 2,
        ]
        typingAttributes = attributes
        textStorage.setAttributes(attributes, range: NSRange(location: 0, length: textStorage.length))
    }

    override var keyCommands: [UIKeyCommand]? {
        [UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(escape))]
    }

    @objc private func escape() {
        onEscape?()
    }
}

extension ItemText.Paragraph.Alignment {
    fileprivate var textAlignment: NSTextAlignment {
        switch self {
        case .start: .natural
        case .center: .center
        case .end: .right
        }
    }
}

extension LoadedPage {
    fileprivate func item(_ id: ItemID) -> PageItem? {
        editableItems.first { $0.id == id }
    }
}

extension PageItem {
    fileprivate var label: ItemText? { shape?.label ?? connector?.label }

    fileprivate func labeled(_ text: ItemText?, on page: PageView) -> PageItem {
        switch self {
        case .shape(let shape):
            let new = shape.labeled(text)
            // At the end of the page, there is only room above.
            let isBelow = CGRect(new.bounds).maxY > max(page.bounds.maxY, CGRect(shape.bounds).maxY)
            return .shape(isBelow ? shape.labeled(text, moving: .top) : new)
        case .connector(let connector): return .connector(connector.labeled(text))
        case .group, .ink, .other: return self
        }
    }

    /// Where the text can be, and how far it is turned.
    fileprivate var typingArea: (rect: PageRect, turn: PageTransform)? {
        if let shape { return (shape.textArea, shape.turn) }
        guard let connector else { return nil }
        let width = PageConnector.widestText
        // Nothing has been typed yet, but the cursor needs its place, too.
        let box = connector.label?.textBox ?? PageRect(x: 0, y: 0, width: 0, height: 15 * ItemText.lineHeight)
        let center = connector.textCenter(width: box.width, height: box.height)
        return (PageRect(x: center.x - width / 2, y: center.y, width: width, height: 0), .identity)
    }
}
