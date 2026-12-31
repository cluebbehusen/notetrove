import NotebookGeometry
import SwiftUI

/// Everything about how selected shapes lie next to and above each other.
struct ArrangeMenu: View {
    let style: SelectionStyle
    let perform: (SelectionAction) -> Void

    var body: some View {
        Menu("More", systemImage: "ellipsis") {
            if style.units > 1 {
                ControlGroup {
                    button("Left", "align.horizontal.left", .arrange(.align(.left)))
                    button("Center", "align.horizontal.center", .arrange(.align(.center)))
                    button("Right", "align.horizontal.right", .arrange(.align(.right)))
                }
                .controlGroupStyle(.compactMenu)
                ControlGroup {
                    button("Top", "align.vertical.top", .arrange(.align(.top)))
                    button("Middle", "align.vertical.center", .arrange(.align(.middle)))
                    button("Bottom", "align.vertical.bottom", .arrange(.align(.bottom)))
                }
                .controlGroupStyle(.compactMenu)
            }
            if style.units > 2 {
                ControlGroup {
                    button("Distribute Across", "distribute.horizontal.center", .arrange(.distribute(.horizontal)))
                    button("Distribute Down", "distribute.vertical.center", .arrange(.distribute(.vertical)))
                }
                .controlGroupStyle(.compactMenu)
            }
            Section {
                button("Bring to Front", "square.3.layers.3d.top.filled", .arrange(.order(toFront: true)))
                button("Send to Back", "square.3.layers.3d.bottom.filled", .arrange(.order(toFront: false)))
            }
            Section {
                if style.canGroup { button("Group", "rectangle.3.group", .group) }
                if style.isGroup { button("Ungroup", "rectangle.3.group.dashed", .ungroup) }
                button("Lock", "lock", .arrange(.lock(true)))
            }
        }
        .frame(width: 44, height: 44)
        .contentShape(.rect)
    }

    private func button(_ title: String, _ symbol: String, _ action: SelectionAction) -> some View {
        Button(title, systemImage: symbol) { perform(action) }
    }
}
