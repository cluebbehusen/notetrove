import UIKit

/// Follows a pen or a finger.
final class PenGesture: UIGestureRecognizer {
    enum Mode {
        /// Nothing else gets the touch. For tools that PencilKit doesn't draw: the eraser and the lasso.
        case takesAll
        /// Leaves taps, and a second finger, to others. It begins with the first point, but only after some movement.
        case takesDrags
        /// Leaves the touch to PencilKit and only watches.
        case watches
    }

    enum Phase {
        case began, moved, ended, cancelled
    }

    /// Asked before a drag begins.
    var canBegin: (() -> Bool)?
    /// Called with the positions since the last call, in the view of the recognizer.
    var onPen: ((Phase, [CGPoint]) -> Void)?
    private static let shortestDrag: CGFloat = 8
    private let mode: Mode
    private var pen: UITouch?
    /// Where a touch began that isn't a drag yet.
    private var start: CGPoint?
    private(set) var isPencil = false

    init(_ mode: Mode) {
        self.mode = mode
        super.init(target: nil, action: nil)
        delaysTouchesEnded = false
        cancelsTouchesInView = mode != .watches
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard pen == nil, touches.count == 1, let touch = touches.first else {
            // A second finger means that someone wants to scroll or zoom.
            if start == nil, pen != nil { cancel() } else { fail() }
            return
        }
        pen = touch
        isPencil = touch.type == .pencil
        let position = touch.preciseLocation(in: view)
        if mode == .takesDrags {
            start = position
        } else {
            begin(at: position)
        }
    }

    private func begin(at position: CGPoint) {
        start = nil
        // A recognizer that only watches must not take the touch away from others.
        if mode != .watches { state = .began }
        onPen?(.began, [position])
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let pen, touches.contains(pen) else { return }
        if let start {
            let position = pen.location(in: view?.window)
            let first = view?.convert(start, to: nil) ?? start
            guard hypot(position.x - first.x, position.y - first.y) >= Self.shortestDrag else { return }
            guard canBegin?() != false else { return fail() }
            begin(at: start)
        } else if mode != .watches {
            state = .changed
        }
        let positions = (event.coalescedTouches(for: pen) ?? [pen]).map { $0.preciseLocation(in: view) }
        onPen?(.moved, positions)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let pen, touches.contains(pen) else { return }
        guard start == nil else { return fail() }
        onPen?(.ended, [pen.preciseLocation(in: view)])
        self.pen = nil
        state = mode == .watches ? .failed : .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let pen, touches.contains(pen) else { return }
        if start == nil { cancel() } else { fail() }
    }

    private func cancel() {
        pen = nil
        state = mode == .watches ? .failed : .cancelled
        onPen?(.cancelled, [])
    }

    private func fail() {
        pen = nil
        start = nil
        state = .failed
    }

    /// Also called when the recognizer is turned off, without `touchesCancelled`.
    override func reset() {
        super.reset()
        let hasBegun = pen != nil && start == nil
        pen = nil
        start = nil
        if hasBegun { onPen?(.cancelled, []) }
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool {
        mode != .watches && super.canPrevent(other)
    }

    override func canBePrevented(by other: UIGestureRecognizer) -> Bool {
        mode != .watches && super.canBePrevented(by: other)
    }
}
