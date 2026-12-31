import SwiftUI

/// The front of a notebook that has a cover, with a binding on the left.
struct CoverView: View {
    let design: CoverDesign
    let title: String
    var size = CoverPictures.Size.large
    @State private var picture: UIImage?

    nonisolated static let aspectRatio: CGFloat = 3 / 4

    var body: some View {
        Theme.paper
            .overlay {
                if let picture = picture ?? CoverPictures.shared.known(design, size) {
                    Image(uiImage: picture)
                        .resizable()
                }
            }
            .aspectRatio(Self.aspectRatio, contentMode: .fit)
            .overlay {
                if let place = design.title {
                    GeometryReader { CoverTitle(text: title, title: place, size: $0.size) }
                }
            }
            .overlay { binding }
            .clipShape(
                .rect(topLeadingRadius: 3, bottomLeadingRadius: 3, bottomTrailingRadius: 7, topTrailingRadius: 7)
            )
            .shadow(color: .black.opacity(0.2), radius: 5, y: 2)
            .task(id: design) { picture = await CoverPictures.shared.picture(of: design, size) }
    }

    /// The fold next to the spine.
    private var binding: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0.27), location: 0),
                .init(color: .clear, location: 0.022),
                .init(color: .white.opacity(0.2), location: 0.034),
                .init(color: .clear, location: 0.05),
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
        .allowsHitTesting(false)
    }
}

/// The title in the place that a cover has for it.
private struct CoverTitle: View {
    let text: String
    let title: CoverDesign.Title
    let size: CGSize

    var body: some View {
        let frame = frame
        content
            .foregroundStyle(Color(hex: title.color))
            .multilineTextAlignment(.center)
            .frame(width: frame.width, height: frame.height, alignment: title.place == .label ? .center : .top)
            .offset(x: frame.minX, y: frame.minY)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var content: some View {
        switch title.place {
        case .top: scaled(0.1, lines: 4)
        case .label: scaled(0.074, lines: 3)
        case .line:
            ViewThatFits(in: .horizontal) {
                Text(text).font(font(0.1)).lineLimit(1)
                Text(text).font(font(0.078)).lineLimit(1)
                Color.clear
            }
        }
    }

    private func scaled(_ part: CGFloat, lines: Int) -> some View {
        Text(text)
            .font(font(part))
            .lineLimit(lines)
            .minimumScaleFactor(0.6)
    }

    /// The size is a part of the width of the cover.
    private func font(_ part: CGFloat) -> Font {
        .system(size: size.width * part, weight: .semibold, design: .serif)
    }

    private var frame: CGRect {
        let part =
            switch title.place {
            case .top, .line: CGRect(x: 0.2, y: 0.19, width: 0.72, height: 0.5)
            case .label: CGRect(x: 0.29, y: 0.255, width: 0.49, height: 0.16)
            }
        return CGRect(
            x: part.minX * size.width,
            y: part.minY * size.height,
            width: part.width * size.width,
            height: part.height * size.height
        )
    }
}

extension Color {
    /// For example `#F4EAD2`. Black if it is anything else.
    fileprivate init(hex: String) {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        let parts = [16, 8, 0].map { Double(value >> $0 & 0xFF) / 255 }
        self.init(red: parts[0], green: parts[1], blue: parts[2])
    }
}
