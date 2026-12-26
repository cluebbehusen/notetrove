import Foundation
import NotebookFormat
import NotebookStore

/// Says in plain words what has happened to a file.
nonisolated enum Wording {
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
        case .notWritable: "It contains something that can’t be saved."
        case .differentNotebook: "Another notebook is in its place now."
        case .sharedNotebookIsGone: "The notebook was moved or deleted. Everything is still on this iPad."
        case .changesNotSent: "It has changes that can’t be added to the library."
        case .keepsChanging: "Another device keeps changing it. Trying again in a moment will help."
        }
    }

    private static func explanation(of error: FileError) -> String {
        switch error {
        case .changed: "Another device has just changed it. Try again."
        case .notFound: "It isn’t there anymore."
        case .notDownloaded: "It is still being downloaded."
        case .tooLarge: "It is too large."
        case .diskFull: "This iPad is full. Free some space, and it will be saved."
        case .failed(_, let code): "The iPad reported error \(code)."
        }
    }

    static func explanation(of error: DocumentError) -> String {
        switch error {
        case .empty: "The file is empty. It may still be on its way from another device."
        case .newerVersion: "It was made with a newer version of Notetrove. Update the app to open it."
        case .tooLarge, .notWritable: "It is too large, or contains something that can’t be saved."
        case .damagedArchive, .invalidJSON, .wrongKind, .invalidField: "The file is damaged. It stays as it is."
        }
    }

    /// `nil` if nothing is wrong with the page.
    static func explanation(of page: PageState) -> String? {
        switch page {
        case .ready: nil
        case .missing: "The first page hasn’t arrived yet."
        case .unusable(let reason): explanation(of: reason)
        }
    }

    static func explanation(of reason: FileProblem.Reason) -> String {
        switch reason {
        case .unreadable(let error), .notWritable(let error): explanation(of: error)
        case .failed(let error): explanation(of: error)
        case .wrongName: "The file belongs to another page."
        case .belongsToNoPage, .otherNotebook: "The file is from another notebook."
        case .waitsForOtherPage: "It is saved as soon as the page that things were moved to can be saved."
        case .notInHistory: "The version from before couldn’t be kept."
        case .damagedAsset: "An image or a PDF is damaged."
        }
    }
}
