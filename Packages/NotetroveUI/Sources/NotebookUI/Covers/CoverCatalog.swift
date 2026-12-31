import Foundation

/// A picture for the front of a notebook. Notebooks refer to it by its id.
nonisolated struct CoverDesign: Decodable, Hashable, Identifiable {
    /// Where the title goes. Most covers have no room for one.
    struct Title: Decodable, Hashable {
        enum Place: String, Decodable {
            /// Several lines near the top.
            case top
            /// One line near the top, because there is a picture below. A longer title isn't shown.
            case line
            /// On a label.
            case label
        }

        let place: Place
        /// For example `#F4EAD2`.
        let color: String
    }

    let id: String
    let name: String
    let title: Title?

    var url: URL? { CoverCatalog.folder?.appending(path: "\(id).webp") }
}

nonisolated struct CoverCollection: Decodable, Identifiable {
    let name: String
    let covers: [CoverDesign]
    var id: String { name }
}

/// The covers that come with the app.
nonisolated enum CoverCatalog {
    static let folder = Bundle.module.url(forResource: "Covers", withExtension: nil)

    static let collections: [CoverCollection] = {
        struct Catalog: Decodable {
            let collections: [CoverCollection]
        }
        do {
            guard let url = folder?.appending(path: "covers.json") else { throw CocoaError(.fileNoSuchFile) }
            return try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url)).collections
        } catch {
            preconditionFailure("the catalog is a part of the app: \(error)")
        }
    }()

    private static let designs = Dictionary(uniqueKeysWithValues: collections.flatMap(\.covers).map { ($0.id, $0) })

    /// `nil` if the notebook has no cover, or one that this version of the app doesn't know.
    static func design(_ id: String?) -> CoverDesign? {
        id.flatMap { designs[$0] }
    }
}
