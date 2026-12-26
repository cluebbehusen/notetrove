import CoreGraphics
import Testing

@testable import NotebookUI

@MainActor
@Suite struct PaletteLayoutTests {
    /// An iPad mini in portrait, below its toolbar.
    private let bounds = CGRect(x: 0, y: 80, width: 744, height: 1040)

    private var tips: [CGPoint] {
        [0, 30, 200, 372, 600, 744].flatMap { x in
            [80, 120, 400, 800, 1119].map { CGPoint(x: x, y: $0) }
        }
    }

    private func layouts(_ shape: PaletteLayout.Shape) -> [(tip: CGPoint, layout: PaletteLayout)] {
        tips.flatMap { tip in
            stride(from: 0, to: 2 * CGFloat.pi, by: .pi / 8).flatMap { angle in
                [4, 7, 11].map { count in
                    (tip, PaletteLayout(shape, count: count, tip: tip, handAngle: angle, in: bounds))
                }
            }
        }
    }

    @Test(arguments: PaletteLayout.Shape.allCases)
    func staysOnTheScreenAndKeepsItemsApart(shape: PaletteLayout.Shape) {
        for (tip, layout) in layouts(shape) {
            #expect(bounds.insetBy(dx: -0.01, dy: -0.01).contains(layout.frame), "tip \(tip)")
            for (index, item) in layout.items.enumerated() {
                #expect(layout.frame.contains(item))
                for other in layout.items[(index + 1)...] {
                    let distance = hypot(item.x - other.x, item.y - other.y)
                    #expect(distance >= PaletteLayout.itemSize - 0.01, "tip \(tip)")
                }
            }
        }
    }

    /// The Pencil touches the glass at the tip, so nothing can be chosen there by accident.
    @Test(arguments: PaletteLayout.Shape.allCases)
    func leavesTheTipFree(shape: PaletteLayout.Shape) {
        for (tip, layout) in layouts(shape) {
            for item in layout.items {
                #expect(hypot(item.x - tip.x, item.y - tip.y) > PaletteLayout.itemSize / 2, "tip \(tip)")
            }
        }
    }

    @Test func opensAwayFromTheHand() {
        let tip = CGPoint(x: 372, y: 600)
        // The hand of a right-handed person is below and to the right of the tip.
        let arc = PaletteLayout(.arc, count: 7, tip: tip, handAngle: .pi / 4, in: bounds)
        #expect(arc.center == tip)
        #expect(arc.items[3].x < tip.x - 50)
        #expect(arc.items[3].y < tip.y - 50)
        #expect(abs(hypot(arc.items[0].x - tip.x, arc.items[0].y - tip.y) - arc.radius) < 0.01)
        let box = PaletteLayout(.box, count: 7, tip: tip, handAngle: .pi / 4, in: bounds)
        #expect(box.frame.midX < tip.x - 50)
        #expect(box.frame.maxY < tip.y)
        #expect(box.items[4].y > box.items[3].y)
    }

    @Test func aLongArcGetsWiderInsteadOfLonger() {
        let tip = CGPoint(x: 372, y: 600)
        let short = PaletteLayout(.arc, count: 7, tip: tip, handAngle: 0, in: bounds)
        let long = PaletteLayout(.arc, count: 11, tip: tip, handAngle: 0, in: bounds)
        #expect(long.radius > short.radius)
        #expect(long.angles.upperBound - long.angles.lowerBound <= .pi + 0.01)
    }

    @Test func turnsAtTheEdge() {
        let tip = CGPoint(x: 20, y: 600)
        let layout = PaletteLayout(.arc, count: 7, tip: tip, handAngle: 0, in: bounds)
        #expect(layout.items.allSatisfy { $0.x > 20 })
    }
}
