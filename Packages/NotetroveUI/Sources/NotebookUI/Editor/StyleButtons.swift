import NotebookFormat
import NotebookRender
import SwiftUI

/// Shows how shapes are filled, and lets someone choose another color. The tints are light, so that writing on them can be
/// read.
struct FillButton: View {
    private static let colors: [UInt32] = [
        0xE9EB_EEFF, 0xDCE8_F8FF, 0xDDF1_E1FF, 0xFFF0_C8FF, 0xFBDE_D9FF, 0xEBE0_F6FF,
    ]

    let color: PageColor?
    let isDark: Bool
    let perform: (SelectionAction) -> Void
    @State private var isOpen = false

    var body: some View {
        Button {
            isOpen = true
        } label: {
            swatch(color)
                .frame(width: 24, height: 24)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel("Fill")
        .popover(isPresented: $isOpen) {
            HStack(spacing: 6) {
                choice(nil, name: "No Fill")
                ForEach(Self.colors, id: \.self) { choice(PageColor(rgba: $0), name: "Tint") }
            }
            .padding(12)
            .presentationCompactAdaptation(.popover)
        }
    }

    private func choice(_ new: PageColor?, name: String) -> some View {
        Button {
            perform(.look(.fill(new?.rgba)))
            isOpen = false
        } label: {
            swatch(new)
                .frame(width: 30, height: 30)
                .padding(5)
                .overlay {
                    if new == color { RoundedRectangle(cornerRadius: 11).strokeBorder(Theme.accent, lineWidth: 2) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(new == color ? .isSelected : [])
    }

    /// An empty one is crossed out.
    @ViewBuilder
    private func swatch(_ color: PageColor?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        if let color {
            shape.fill(Color(cgColor: color.fillColor(isDark: isDark)))
                .overlay { shape.strokeBorder(.secondary.opacity(0.6)) }
        } else {
            shape.strokeBorder(.secondary, lineWidth: 1.5)
                .overlay {
                    GeometryReader { geometry in
                        Path { path in
                            path.move(to: CGPoint(x: 3, y: geometry.size.height - 3))
                            path.addLine(to: CGPoint(x: geometry.size.width - 3, y: 3))
                        }
                        .stroke(.secondary, lineWidth: 1.5)
                    }
                }
        }
    }
}

/// How wide lines are, and whether they are dashed.
struct LineButton: View {
    private static let widths = [1.2, 2.4, 4.8]

    let line: LineStyle
    let perform: (SelectionAction) -> Void
    @State private var isOpen = false

    var body: some View {
        Button {
            isOpen = true
        } label: {
            // The usual symbol: three lines, each thicker than the last.
            Image(systemName: "lineweight")
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel("Line")
        .popover(isPresented: $isOpen) {
            VStack(spacing: 6) {
                row(Self.widths, name: { "\($0.formatted()) Points" }, isSelected: { abs($0 - line.width) < 0.05 }) {
                    LineStyle(color: line.color, width: $0)
                } choose: {
                    .look(.lineWidth($0))
                }
                Divider()
                row(LineStyle.Dash.allCases, name: \.rawValue.capitalized, isSelected: { $0 == line.dash }) {
                    LineStyle(color: line.color, width: 2.4, dash: $0)
                } choose: {
                    .look(.dash($0))
                }
            }
            .padding(12)
            .fixedSize()
            .presentationCompactAdaptation(.popover)
        }
    }

    private func row<Value: Hashable>(
        _ values: [Value],
        name: @escaping (Value) -> String,
        isSelected: @escaping (Value) -> Bool,
        sample: @escaping (Value) -> LineStyle,
        choose: @escaping (Value) -> SelectionAction
    ) -> some View {
        HStack(spacing: 6) {
            ForEach(values, id: \.self) { value in
                Button {
                    perform(choose(value))
                } label: {
                    LineSample(style: sample(value))
                        .frame(width: 60, height: 44)
                        .background(
                            isSelected(value) ? Theme.accent.opacity(0.16) : .clear,
                            in: .rect(cornerRadius: 10)
                        )
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name(value))
                .accessibilityAddTraits(isSelected(value) ? .isSelected : [])
            }
        }
    }
}

private struct LineSample: View {
    let style: LineStyle

    var body: some View {
        GeometryReader { geometry in
            Path { path in
                path.move(to: CGPoint(x: 10, y: geometry.size.height / 2))
                path.addLine(to: CGPoint(x: geometry.size.width - 10, y: geometry.size.height / 2))
            }
            .stroke(.primary, style: StrokeStyle(lineWidth: style.width, lineCap: .round, dash: style.dashLengths))
        }
    }
}
