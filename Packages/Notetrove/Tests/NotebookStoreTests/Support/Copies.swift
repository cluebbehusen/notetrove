import Foundation
import NotebookFormat
import TestSupport

@testable import NotebookStore

extension TestFolder {
    /// Writes a notebook into `name` as it would be found in a library.
    func putNotebook(_ notebook: Notebook, _ name: String = "shared") throws -> PackageFolder {
        try put(try DocumentFile.write(notebook.pageList), "\(name)/notebook.json")
        for page in notebook.pages.values {
            let isCompressed = notebook.pageList.storesPagesCompressed
            let file = "\(name)/" + FileName.path(of: page.id, isCompressed: isCompressed)
            try put(try DocumentFile.write(page, compressed: isCompressed), file)
        }
        return PackageFolder(url.appending(path: name))
    }

    func privateCopy(
        of notebook: Notebook,
        _ name: String = "private",
        flushes: Bool = true
    ) throws -> PrivateCopy {
        let files = try putNotebook(notebook, "\(name)/notebook")
        return try PrivateCopy(
            at: url.appending(path: name),
            files: PackageFolder(files.url, flushes: flushes) { _ in }
        )
    }
}

extension PackageFolder {
    /// All documents, without any interpretation.
    func notebook() throws -> Notebook {
        var reader = NotebookReader()
        let versions = try reader.readFolder(self)
        guard let list = versions.pageLists.first?.pageList else { throw FileError.notFound("notebook.json") }
        let pages = try versions.pages.values.compactMap(\.first).map { try DocumentFile.readPage(try read($0.entry)) }
        return Notebook(pageList: list, pages: Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0) }))
    }
}

extension PrivateCopy {
    /// Everything in the copy.
    var notebook: Notebook {
        get throws {
            var pages: [PageID: Page] = [:]
            for id in pageList.pages {
                if case .ready(let page) = page(id) { pages[id] = page }
            }
            return Notebook(pageList: pageList, pages: pages)
        }
    }

    func ready(_ id: PageID) throws -> Page {
        guard case .ready(let page) = page(id) else { throw FileError.notFound("\(id)") }
        return page
    }

    /// Changes the notebook as the app would, and saves it.
    func edit(_ change: @Sendable (inout Notebook) -> Void) throws {
        let before = try notebook
        var after = before
        change(&after)
        let changed = after.pages.values.filter { before.pages[$0.id] != $0 }
        _ = try save(changed, pageList: after.pageList == before.pageList ? nil : after.pageList)
    }
}

extension NotebookFiles {
    /// The strokes in all page files.
    var strokeIDs: Set<StrokeID> {
        get async throws {
            var strokes: Set<StrokeID> = []
            for entry in try await list() where entry.name.hasPrefix("pages/") {
                strokes.formUnion(try DocumentFile.readPage(try await read(entry)).strokeIDs)
            }
            return strokes
        }
    }
}

extension PageList {
    /// The list of a notebook whose page files aren't compressed.
    func storingPagesPlain(by device: DeviceID) throws -> PageList {
        var list = self
        list.clock = list.clock.advanced(by: device)
        let text = String(decoding: try DocumentFile.write(list), as: UTF8.self)
        return try DocumentFile.readPageList(Array(text.replacing("\n}", with: ",\n \"pageFiles\":\"plain\"\n}")))
    }
}

/// Runs something each time before changes are written.
struct InterruptingFiles: NotebookFiles {
    let files: PackageFolder
    let beforeChanges: @Sendable () async throws -> Void

    func list() async throws(FileError) -> [FileEntry] {
        try files.list()
    }

    func read(_ entry: FileEntry) async throws(FileError) -> [UInt8] {
        try files.read(entry)
    }

    func copy(_ entry: FileEntry, to url: URL) async throws(FileError) {
        try files.copy(entry, to: url)
    }

    func apply(_ changes: [FileChange]) async throws(FileError) {
        do {
            try await beforeChanges()
        } catch let error as FileError {
            throw error
        } catch {
            // The interruption has failed, which is what some tests want.
        }
        try files.apply(changes)
    }
}

/// Offers the files of a second folder as a conflict version.
struct FilesWithConflict: NotebookFiles {
    let files: PackageFolder
    let conflict: PackageFolder

    func list() async throws(FileError) -> [FileEntry] {
        try files.list()
            + conflict.list().map {
                FileEntry(name: $0.name, mark: $0.mark, modified: $0.modified, isConflictVersion: true)
            }
    }

    func read(_ entry: FileEntry) async throws(FileError) -> [UInt8] {
        try entry.isConflictVersion ? conflict.read(entry) : files.read(entry)
    }

    func copy(_ entry: FileEntry, to url: URL) async throws(FileError) {
        try entry.isConflictVersion ? conflict.copy(entry, to: url) : files.copy(entry, to: url)
    }

    func apply(_ changes: [FileChange]) async throws(FileError) {
        try files.apply(changes)
    }
}
