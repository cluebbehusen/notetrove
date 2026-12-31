import SwiftUI

/// All covers, one row for each collection. A tap chooses one.
struct CoverGallery<FirstPage: View>: View {
    let title: String
    /// The name of the current cover, `nil` for the first page.
    let selected: String?
    /// Why the first page can't be shown.
    var problem: String?
    let choose: (String?) -> Void
    @ViewBuilder let firstPage: FirstPage

    var body: some View {
        ScrollViewReader { rows in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 10) {
                        CollectionTitle(name: "First Page")
                        CoverButton(name: "First Page", isSelected: CoverCatalog.design(selected) == nil) {
                            choose(nil)
                        } picture: {
                            firstPage
                        }
                        .accessibilityValue(problem ?? "")
                    }
                    .padding(.horizontal, 24)
                    ForEach(CoverCatalog.collections) { collection in
                        CollectionRow(collection: collection, title: title, selected: selected) { choose($0) }
                    }
                }
                .padding(.vertical, 20)
            }
            .onAppear {
                let collection = CoverCatalog.collections.first { $0.covers.contains { $0.id == selected } }
                if let collection { rows.scrollTo(collection.id, anchor: .center) }
            }
        }
        .background(Theme.desk)
        .navigationTitle("Cover")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CollectionTitle: View {
    let name: String

    var body: some View {
        Text(name)
            .font(Theme.title(.title3))
            .accessibilityAddTraits(.isHeader)
    }
}

private struct CollectionRow: View {
    let collection: CoverCollection
    let title: String
    let selected: String?
    let choose: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CollectionTitle(name: collection.name)
                .padding(.horizontal, 24)
            ScrollViewReader { row in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 18) {
                        ForEach(collection.covers) { design in
                            CoverButton(name: design.name, isSelected: design.id == selected) {
                                choose(design.id)
                            } picture: {
                                CoverView(design: design, title: title, size: .small)
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                .frame(height: CoverButton<EmptyView>.width / CoverView.aspectRatio)
                .onAppear {
                    if let selected, collection.covers.contains(where: { $0.id == selected }) {
                        row.scrollTo(selected, anchor: .center)
                    }
                }
            }
        }
    }
}

private struct CoverButton<Picture: View>: View {
    static var width: CGFloat { 126 }

    let name: String
    let isSelected: Bool
    let choose: () -> Void
    @ViewBuilder let picture: Picture

    var body: some View {
        Button(action: choose) {
            picture
                .frame(width: Self.width)
                .overlay {
                    RoundedRectangle(cornerRadius: 11)
                        .stroke(Theme.accent, lineWidth: 3)
                        .padding(-6)
                        .opacity(isSelected ? 1 : 0)
                }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
