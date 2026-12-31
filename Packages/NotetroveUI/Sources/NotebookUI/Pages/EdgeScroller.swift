import UIKit

/// Scrolls while someone holds something near an edge of the screen.
final class EdgeScroller {
    /// How fast to scroll, in points of the screen per second. Negative values scroll up or to the left.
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
    private var speed = CGPoint.zero
    private var start: CGPoint?
    /// Runs after each step, because what is held has to follow.
    var onScroll: (() -> Void)?

    init(_ scrollView: UIScrollView) {
        self.scrollView = scrollView
    }

    /// `position` is in the coordinates of the view around the scroll view.
    func hold(at position: CGPoint) {
        let start = start ?? position
        self.start = start
        speed = CGPoint(
            x: Self.speed(at: position.x, from: start.x, in: visible.minX...visible.maxX),
            y: Self.speed(at: position.y, from: start.y, in: visible.minY...visible.maxY)
        )
        if speed != .zero, link == nil {
            let link = CADisplayLink(target: self, selector: #selector(step))
            link.add(to: .main, forMode: .common)
            self.link = link
        } else if speed == .zero {
            pause()
        }
    }

    /// What nothing covers. On a canvas, the insets only say how far someone can go.
    private var visible: CGRect {
        let (inset, safe) = (scrollView.adjustedContentInset, scrollView.safeAreaInsets)
        let covered = UIEdgeInsets(
            top: max(inset.top, safe.top),
            left: max(inset.left, safe.left),
            bottom: max(inset.bottom, safe.bottom),
            right: max(inset.right, safe.right)
        )
        return scrollView.frame.inset(by: covered)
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
        let time = link.targetTimestamp - link.timestamp
        let offset = offset(movedBy: CGPoint(x: speed.x * time, y: speed.y * time))
        guard offset != scrollView.contentOffset else { return }
        scrollView.contentOffset = offset
        onScroll?()
    }

    /// Not beyond the end of the pages.
    func offset(movedBy way: CGPoint) -> CGPoint {
        let (inset, size, bounds) = (scrollView.adjustedContentInset, scrollView.contentSize, scrollView.bounds)
        func moved(_ start: CGFloat, by way: CGFloat, from first: CGFloat, to last: CGFloat) -> CGFloat {
            // Pages that are narrower than the screen stay in its middle.
            way == 0 || last <= first ? start : min(max(start + way, first), last)
        }
        return CGPoint(
            x: moved(bounds.minX, by: way.x, from: -inset.left, to: size.width + inset.right - bounds.width),
            y: moved(bounds.minY, by: way.y, from: -inset.top, to: size.height + inset.bottom - bounds.height)
        )
    }
}
