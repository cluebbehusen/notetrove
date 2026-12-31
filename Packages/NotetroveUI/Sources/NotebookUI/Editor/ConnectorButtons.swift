import NotebookFormat
import SwiftUI

/// The way of a connector, and the heads at its ends.
struct ConnectorButtons: View {
    let connector: PageConnector
    let perform: (SelectionAction) -> Void

    var body: some View {
        let isStraight = connector.route == .straight
        Button {
            perform(.look(.route(isStraight ? .orthogonal : .straight)))
        } label: {
            RouteSymbol(isStraight: isStraight)
                .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .frame(width: 18, height: 14)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel("Right Angles")
        .accessibilityAddTraits(isStraight ? [] : .isSelected)
        ForEach(heads, id: \.isStart) { head in
            Button {
                perform(.look(.toggleHead(atStart: head.isStart)))
            } label: {
                Image(systemName: head.symbol)
                    .frame(width: 34, height: 34)
                    .background(head.isOn ? Theme.accent.opacity(0.18) : .clear, in: .circle)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(head.isStart ? "Arrow at the Start" : "Arrow at the End")
            .accessibilityAddTraits(head.isOn ? .isSelected : [])
        }
    }

    private struct Head {
        let isStart: Bool
        let isOn: Bool
        let symbol: String
    }

    /// In the order in which they are on the screen, and pointing where the line does.
    private var heads: [Head] {
        let (start, end) = (connector.ends[0], connector.ends[1])
        let isLevel = abs(end.x - start.x) >= abs(end.y - start.y)
        let isForward = isLevel ? end.x >= start.x : end.y >= start.y
        let (back, forth) = isLevel ? ("arrow.left", "arrow.right") : ("arrow.up", "arrow.down")
        let heads = [
            Head(isStart: true, isOn: connector.start != .none, symbol: isForward ? back : forth),
            Head(isStart: false, isOn: connector.end != .none, symbol: isForward ? forth : back),
        ]
        return isForward ? heads : heads.reversed()
    }
}

/// A line from the lower left to the upper right.
private nonisolated struct RouteSymbol: Shape {
    let isStraight: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        if !isStraight {
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}
