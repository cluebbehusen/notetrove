import UIKit

/// Follows the pen for tools that PencilKit doesn't draw: the eraser and the lasso.
final class PenGesture: UIGestureRecognizer {
    enum Phase {
        case began, moved, ended, cancelled
    }

    /// Called with the positions since the last call, in the view of the recognizer.
    var onPen: ((Phase, [CGPoint]) -> Void)?
    private var pen: UITouch?
    private(set) var isPencil = false

    init() {
        super.init(target: nil, action: nil)
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard pen == nil, touches.count == 1, let touch = touches.first else {
            // A second finger means that someone wants to scroll or zoom.
            if pen != nil { cancel() }
            return
        }
        pen = touch
        isPencil = touch.type == .pencil
        state = .began
        onPen?(.began, [touch.preciseLocation(in: view)])
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let pen, touches.contains(pen) else { return }
        state = .changed
        let positions = (event.coalescedTouches(for: pen) ?? [pen]).map { $0.preciseLocation(in: view) }
        onPen?(.moved, positions)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let pen, touches.contains(pen) else { return }
        onPen?(.ended, [pen.preciseLocation(in: view)])
        self.pen = nil
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let pen, touches.contains(pen) else { return }
        cancel()
    }

    private func cancel() {
        pen = nil
        state = .cancelled
        onPen?(.cancelled, [])
    }

    /// Also called when the recognizer is turned off, without `touchesCancelled`.
    override func reset() {
        super.reset()
        guard pen != nil else { return }
        pen = nil
        onPen?(.cancelled, [])
    }
}
