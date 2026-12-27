import NotebookFormat
import NotebookRender
import SwiftUI

/// Shows a tip without words.
struct TipPicture: View {
    let tip: Tip

    var body: some View {
        switch tip {
        case .organize:
            HStack(spacing: 11) {
                symbol("folder.fill", size: 46)
                arrow
                symbol("book.closed.fill", size: 46)
                arrow
                SmallPage()
            }
        case .files:
            symbol("folder.fill", size: 108)
                .overlay { SmallPage().scaleEffect(0.8).offset(y: 9) }
        case .squeeze: squeeze
        case .finger:
            Image(systemName: "hand.draw.fill")
                .font(.system(size: 86))
                .foregroundStyle(Theme.accent)
        case .paper:
            HStack(spacing: 20) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(Theme.accent)
                SmallPage()
                SmallPage(size: CGSize(width: 78, height: 60))
            }
        case .lasso:
            HStack(spacing: 18) {
                SmallPage(hasWriting: false)
                Image(systemName: "arrow.left")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                Image(systemName: "scribble")
                    .font(.system(size: 44))
                    .padding(18)
                    .overlay {
                        Ellipse()
                            .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [6, 6]))
                    }
            }
        }
    }

    /// The tools in an arc around the tip, as in the palette.
    private var squeeze: some View {
        ZStack {
            Image(systemName: "applepencil")
                .font(.system(size: 84))
                .offset(x: 34, y: -12)
            ForEach(Array(Preset.usual.prefix(4).enumerated()), id: \.offset) { index, preset in
                let angle = Double(index) * .pi / 5 + 0.55 * .pi
                Circle()
                    .fill(Color(PageColor(rgba: preset.color).platformColor))
                    .stroke(.white.opacity(0.5), lineWidth: 1)
                    .frame(width: 24, height: 24)
                    .offset(x: -8 + 54 * cos(angle), y: 24 - 54 * sin(angle))
            }
        }
    }

    private func symbol(_ name: String, size: CGFloat) -> some View {
        Image(systemName: name)
            .font(.system(size: size))
            .foregroundStyle(Theme.filledAccent)
    }

    private var arrow: some View {
        Image(systemName: "chevron.forward")
            .font(.callout.weight(.bold))
            .foregroundStyle(Theme.quietText)
    }
}

private struct SmallPage: View {
    var size = CGSize(width: 60, height: 78)
    var hasWriting = true

    var body: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(Theme.paper)
            .stroke(Theme.quietText.opacity(0.5), lineWidth: 1)
            .frame(width: size.width, height: size.height)
            .overlay {
                if hasWriting {
                    Image(systemName: "scribble")
                        .font(.system(size: 26))
                }
            }
    }
}
