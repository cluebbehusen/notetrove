import UIKit

/// Knows what touches the pages, without taking the touches from anyone.
final class TouchWatcher: UIGestureRecognizer {
    private(set) var isPencilDown = false
    /// Whether two fingers scroll or zoom. It stays so until all of them are lifted.
    private(set) var isTwoFingerGesture = false
    /// Called when such a gesture begins.
    var onTwoFingers: (() -> Void)?
    /// Called with every new touch.
    var onTouch: (() -> Void)?
    /// Where something has touched the pages last, in the view of the recognizer.
    private(set) var lastPosition: CGPoint?
    private var down: Set<UITouch> = []
    var count: Int { down.count }

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouch?()
        down.formUnion(touches)
        lastPosition = touches.first?.location(in: view)
        isPencilDown = down.contains { $0.type == .pencil }
        if !isPencilDown, !isTwoFingerGesture, down.count >= 2 {
            isTwoFingerGesture = true
            onTwoFingers?()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches)
    }

    private func lift(_ touches: Set<UITouch>) {
        down.subtract(touches)
        isPencilDown = down.contains { $0.type == .pencil }
        if down.isEmpty {
            state = .failed
        }
    }

    override func reset() {
        super.reset()
        down = []
        isPencilDown = false
        isTwoFingerGesture = false
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
}

/// Lets two fingers scroll and zoom although the first one has begun a stroke. The stroke is discarded then.
final class PagesScrollView: UIScrollView, UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
