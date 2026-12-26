import UIKit

/// The room around the pages. Only the side with the tools needs more of it.
struct PageMargins: Equatable {
    static let gutter: CGFloat = 60
    private static let margin: CGFloat = 12
    /// Wider pages make the lines of a text too long to read at a glance.
    private static let widestPage: CGFloat = 860

    let edge: RailEdge

    private var toolSide: CGFloat { edge == .bottom ? Self.margin : Self.gutter }

    /// How wide a page is at the usual zoom.
    func pageWidth(in width: CGFloat) -> CGFloat {
        min(width - toolSide - Self.margin, Self.widestPage)
    }

    /// Centers narrow content, and leaves enough room beside wide content to scroll it out from under the tools.
    func insets(contentWidth: CGFloat, in width: CGFloat) -> UIEdgeInsets {
        let free = width - contentWidth
        let near = max(free / 2, toolSide)
        let far = max(free - near, Self.margin)
        return UIEdgeInsets(
            top: 0,
            left: edge == .right ? far : near,
            bottom: edge == .bottom ? Self.gutter + 24 : 40,
            right: edge == .right ? near : far
        )
    }
}
