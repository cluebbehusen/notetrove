public import NotebookFormat

/// A file that can't be used. It is never overwritten or removed.
public struct FileProblem: Hashable, Sendable {
    public enum Reason: Hashable, Sendable {
        case unreadable(DocumentError)
        case failed(FileError)
        /// The file is named after another page than the one it contains.
        case wrongName
        /// The page isn't listed and its file has an unusual name, so it may be from another notebook.
        case belongsToNoPage
        case otherNotebook
        /// The document couldn't be read again after writing it, for example because it is too large. The file still
        /// has the version from before.
        case notWritable(DocumentError)
        /// Something is gone from this page and may have moved to one that couldn't be written, so this one waits.
        case waitsForOtherPage
        /// The version from before couldn't be added to the history. The page itself is saved.
        case notInHistory(FileError)
        /// The contents of an image or PDF don't match its name.
        case damagedAsset
    }

    public let name: String
    /// The page that the file should contain, if its name says so.
    public let page: PageID?
    public let reason: Reason

    /// Files that have nothing to do with this notebook don't stand in the way of an exchange.
    var keepsSomethingUnsent: Bool {
        switch reason {
        case .belongsToNoPage, .otherNotebook, .notInHistory, .damagedAsset: false
        case .unreadable, .failed, .wrongName, .notWritable, .waitsForOtherPage: true
        }
    }
}

struct PageVersion: Hashable, Sendable {
    let header: PageHeader
    /// Files with the same digest have the same bytes.
    let digest: ContentDigest
    let entry: FileEntry
    /// Whether the file has the name under which the notebook stores this page.
    let isInPlace: Bool
}

struct PageListVersion: Hashable, Sendable {
    let pageList: PageList
    let entry: FileEntry
    let isInPlace: Bool
}

/// Every version of every document in the files of a notebook.
struct NotebookVersions: Sendable {
    /// The one in `notebook.json` is the first, if it can be read.
    var pageLists: [PageListVersion] = []
    /// The version that is in place is the first, if there is one.
    var pages: [PageID: [PageVersion]] = [:]
    var assets: [AssetName: FileEntry] = [:]
    /// Assets that only a conflict version has. They are gone when that version is settled.
    var conflictAssets: [AssetName: FileEntry] = [:]
    var problems: [FileProblem] = []
    /// Incomplete files of interrupted saves.
    var garbage: [FileEntry] = []

    var isCompressed: Bool {
        pageLists.first?.pageList.storesPagesCompressed ?? true
    }
}
