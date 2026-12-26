import UIKit

/// Scrolls while someone holds something near the upper or lower edge of the screen.
final class EdgeScroller {
    /// How fast to scroll, in points of the screen per second. Negative values scroll up.
    ///
    /// Something that is picked up near an edge stays there until it is moved toward the edge.
    static func speed(at position: CGFloat, from start: CGFloat, in visible: ClosedRange<CGFloat>) -> CGFloat {
        let zone = min(90, (visible.upperBound - visible.lowerBound) / 6)
        let top = visible.lowerBound + zone - position
        let bottom = position - (visible.upperBound - zone)
        if top > 0, position < start - shortestWay {
            return -fastest * min(top / zone, 1)
        }
        if bottom > 0, position > start + shortestWay {
            return fastest * min(bottom / zone, 1)
        }
        return 0
    }

    private static let fastest: CGFloat = 900
    private static let shortestWay: CGFloat = 12

    private let scrollView: UIScrollView
    private var link: CADisplayLink?
    private var speed: CGFloat = 0
    private var start: CGFloat?
    /// Runs after each step, because what is held has to follow.
    var onScroll: (() -> Void)?

    init(_ scrollView: UIScrollView) {
        self.scrollView = scrollView
    }

    /// `position` is the height on the screen, in the coordinates of the view around the scroll view.
    func hold(at position: CGFloat) {
        let inset = scrollView.adjustedContentInset
        let visible = (scrollView.frame.minY + inset.top)...(scrollView.frame.maxY - inset.bottom)
        let start = start ?? position
        self.start = start
        speed = Self.speed(at: position, from: start, in: visible)
        if speed != 0, link == nil {
            let link = CADisplayLink(target: self, selector: #selector(step))
            link.add(to: .main, forMode: .common)
            self.link = link
        } else if speed == 0 {
            pause()
        }
    }

    func stop() {
        pause()
        start = nil
    }

    private func pause() {
        link?.invalidate()
        link = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        // The notebook can be closed while the pen is down.
        guard scrollView.window != nil else { return stop() }
        let inset = scrollView.adjustedContentInset
        let last = max(scrollView.contentSize.height + inset.bottom - scrollView.bounds.height, -inset.top)
        let way = speed * (link.targetTimestamp - link.timestamp)
        let offset = min(max(scrollView.contentOffset.y + way, -inset.top), last)
        guard offset != scrollView.contentOffset.y else { return }
        scrollView.contentOffset.y = offset
        onScroll?()
    }
}
