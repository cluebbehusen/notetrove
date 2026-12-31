import NotebookEditing
import NotebookFormat
import NotebookRender
import SwiftUI

/// The part of a form in which someone chooses paper.
struct PaperForm: View {
    @Binding var paper: PaperChoice
    @FocusState private var editedSide: Side?
    private let unit = PaperUnit.usual(in: .current)

    private enum Side { case width, height }

    var body: some View {
        Section("Paper") {
            ScrollView(.horizontal) {
                HStack(alignment: .bottom, spacing: 18) {
                    ForEach(PaperChoice.Pattern.allCases, id: \.self) { pattern in
                        PatternButton(pattern: pattern, size: paper.size, isSelected: paper.pattern == pattern) {
                            paper.pattern = pattern
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
        }
        Section {
            Picker("Size", selection: format) {
                ForEach(PaperChoice.Format.allCases, id: \.self) { Text(Self.name(of: $0)).tag($0) }
            }
            .accessibilityIdentifier("paperSize")
            if paper.format == .custom {
                side(.width, "Width", $paper.customWidth)
                    .onAppear {
                        settle(.width)
                        settle(.height)
                    }
                side(.height, "Height", $paper.customHeight)
            } else {
                Picker("Orientation", selection: $paper.isLandscape) {
                    Text("Portrait").tag(false)
                    Text("Landscape").tag(true)
                }
                .pickerStyle(.segmented)
            }
        }
        .onChange(of: editedSide) { side, _ in settle(side) }
    }

    private func settle(_ side: Side?) {
        switch side {
        case .width: paper.settleWidth(in: unit)
        case .height: paper.settleHeight(in: unit)
        case nil: break
        }
    }

    /// A custom size begins with the one that was chosen before.
    private var format: Binding<PaperChoice.Format> {
        Binding(
            get: { paper.format },
            set: { format in
                if format == .custom, paper.format != .custom {
                    paper.customWidth = paper.size.width
                    paper.customHeight = paper.size.height
                }
                paper.format = format
            }
        )
    }

    private func side(_ side: Side, _ name: LocalizedStringKey, _ points: Binding<Double>) -> some View {
        LabeledContent(name) {
            HStack(spacing: 6) {
                TextField(
                    name,
                    value: Binding(
                        get: { points.wrappedValue / unit.points },
                        set: { points.wrappedValue = $0 * unit.points }
                    ),
                    format: .number.precision(.fractionLength(0...2))
                )
                .focused($editedSide, equals: side)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 90)
                Text(unit.name)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private static func name(of format: PaperChoice.Format) -> LocalizedStringKey {
        switch format {
        case .letter: "Letter"
        case .legal: "Legal"
        case .tabloid: "Tabloid"
        case .a3: "A3"
        case .a4: "A4"
        case .a5: "A5"
        case .custom: "Custom"
        }
    }
}

private struct PatternButton: View {
    /// Room for a page of any shape.
    private static let box = CGSize(width: 84, height: 110)

    let pattern: PaperChoice.Pattern
    let size: PaperSize
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(spacing: 6) {
                EmptyPageView(pattern: pattern, size: size)
                    .frame(width: shape.width, height: shape.height)
                    .clipShape(.rect(cornerRadius: 6))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(
                                isSelected ? Theme.accent : .gray.opacity(0.35),
                                lineWidth: isSelected ? 3 : 1
                            )
                    }
                Text(name)
                    .font(.footnote.weight(isSelected ? .semibold : .regular))
            }
            .frame(width: Self.box.width)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The shape of the page, as large as the box allows.
    private var shape: CGSize {
        let scale = min(Self.box.width / size.width, Self.box.height / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    private var name: LocalizedStringKey {
        switch pattern {
        case .blank: "Blank"
        case .ruled: "Ruled"
        case .grid: "Grid"
        case .dots: "Dots"
        }
    }
}

/// A page before anything is written on it.
struct EmptyPageView: View {
    let pattern: PaperChoice.Pattern
    let size: PaperSize
    @Environment(\.colorScheme) private var colorScheme
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Theme.paper
            if let image { Image(decorative: image, scale: 1).resizable() }
        }
        .aspectRatio(size.width / size.height, contentMode: .fit)
        .task(id: Request(pattern: pattern, size: size, isDark: colorScheme == .dark)) {
            image = await Self.draw(pattern, size, isDark: colorScheme == .dark)
        }
    }

    private struct Request: Hashable {
        let pattern: PaperChoice.Pattern
        let size: PaperSize
        let isDark: Bool
    }

    @InkRendering
    private static func draw(_ pattern: PaperChoice.Pattern, _ size: PaperSize, isDark: Bool) -> CGImage? {
        let notebook = Notebook.new(size: size, pattern: pattern.kind, by: DeviceID(value: 1))
        guard let page = notebook.pages.values.first else { return nil }
        // Only the upper part, at a scale at which the lines can still be told apart.
        let width = min(size.width / 2, 306)
        let part = CGRect(x: 0, y: 0, width: width, height: width * size.height / size.width)
        return PagePicture(page.contents).image(of: part, scale: 1, isDark: isDark)
    }
}
