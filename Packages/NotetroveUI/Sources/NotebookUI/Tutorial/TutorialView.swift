import SwiftUI

/// Shows what someone wouldn't find out by looking at the app.
struct TutorialView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                Text("Getting Started")
                    .font(Theme.title(.largeTitle))
                    .accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 20, alignment: .top)], spacing: 24) {
                    ForEach(Tip.allCases, id: \.self) { tip in
                        VStack(spacing: 10) {
                            TipPicture(tip: tip)
                                .frame(maxWidth: .infinity, minHeight: 170)
                                .background(Theme.desk, in: .rect(cornerRadius: 18))
                                .accessibilityHidden(true)
                            Text(tip.text)
                                .font(.callout)
                                .multilineTextAlignment(.center)
                        }
                    }
                }
            }
            .padding(28)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaBar(edge: .bottom) {
            Button(action: { dismiss() }) {
                Text("Continue")
                    .fontWeight(.semibold)
                    .frame(maxWidth: 320, minHeight: 34)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.filledAccent)
            .padding(.vertical, 16)
            .accessibilityIdentifier("closeTutorial")
        }
        .presentationSizing(.page)
        .presentationBackground(Theme.paper)
    }
}

enum Tip: CaseIterable {
    case organize, files, squeeze, finger, paper, lasso

    var text: LocalizedStringKey {
        switch self {
        case .organize: "Folders hold notebooks, and notebooks have pages."
        case .files: "Your notebooks are in the Files app, too."
        case .squeeze: "With Apple Pencil Pro, squeeze to open your tools."
        case .finger: "To draw with a finger, turn it on in the settings."
        case .paper: "Hold the plus button to add a page with other paper."
        case .lasso: "Circle your writing to move it, even to another page."
        }
    }
}
