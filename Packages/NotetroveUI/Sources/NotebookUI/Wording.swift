import Foundation
import NotebookEditing
import NotebookFormat
import NotebookStore

/// Says in a few words why something didn't work.
nonisolated enum Wording {
    private static let damaged = "The file is damaged."
    private static let unknown = "Please try again."

    static func explanation(of error: (any Error)?) -> String {
        switch error {
        case let error as StoreError: explanation(of: error)
        case let error as FileError: explanation(of: error)
        case let error as DocumentError: explanation(of: error)
        case let error?: error.localizedDescription
        case nil: ""
        }
    }

    private static func explanation(of error: StoreError) -> String {
        switch error {
        case .file(let error): explanation(of: error)
        case .unreadablePageList(let error): explanation(of: error)
        case .differentNotebook, .sharedNotebookIsGone: "It was moved or deleted."
        case .changesNotSent: "It has changes that are not synced yet."
        case .notWritable, .keepsChanging: unknown
        }
    }

    private static func explanation(of error: FileError) -> String {
        switch error {
        case .notFound: "It was moved or deleted."
        case .notDownloaded: "It is still downloading."
        case .tooLarge: "It is too large."
        case .diskFull: "This iPad is full."
        case .notEmpty: "Please empty it first."
        case .changed, .failed: unknown
        }
    }

    static func explanation(of error: DocumentError) -> String {
        switch error {
        case .empty: "The file is empty."
        case .newerVersion: "Please update Notetrove."
        case .tooLarge, .notWritable: "It is too large."
        case .damagedArchive, .invalidJSON, .wrongKind, .invalidField: damaged
        }
    }

    /// `nil` if nothing is wrong with the page.
    static func explanation(of page: PageState) -> String? {
        switch page {
        case .ready: nil
        case .missing: "The first page is missing."
        case .unusable(let reason): explanation(of: reason)
        }
    }

    /// `nil` if every page has only one version.
    static func keptVersions(_ notes: [MergeNote]) -> String? {
        switch notes.count(where: { if case .keptBoth = $0 { true } else { false } }) {
        case 0: nil
        case 1: "A page was changed on two devices."
        case let count: "\(count) pages were changed on two devices."
        }
    }

    static func explanation(of reason: FileProblem.Reason) -> String {
        switch reason {
        case .unreadable(let error), .notWritable(let error): explanation(of: error)
        case .failed(let error): explanation(of: error)
        case .wrongName, .belongsToNoPage, .otherNotebook, .damagedAsset: damaged
        case .waitsForOtherPage, .notInHistory: unknown
        }
    }

    /// What is on a page, for people who can't see it.
    static func contents(of page: LoadedPage) -> String {
        let strokes = "\(page.layers.reduce(0) { $0 + $1.strokes.count }) strokes"
        let shapes = page.contents.items.count { $0.shape != nil }
        let lines = page.contents.items.count { $0.connector != nil }
        let objects = [(shapes, "shape"), (lines, "line")].filter { $0.0 > 0 }.map { count, name in
            count == 1 ? "1 \(name)" : "\(count) \(name)s"
        }
        return ([strokes] + objects).joined(separator: ", ")
    }
}
