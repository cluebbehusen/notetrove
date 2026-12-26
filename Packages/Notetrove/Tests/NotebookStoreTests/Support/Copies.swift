import Foundation
import NotebookFormat
import TestSupport

@testable import NotebookStore

extension TestFolder {
    /// Writes a notebook into `name` as it would be found in a library.
    func putNotebook(_ notebook: Notebook, _ name: String = "shared") throws -> PackageFolder {
        try put(try DocumentFile.write(notebook.pageList), "\(name)/notebook.json")
        for page in notebook.pages.values {
            try put(try DocumentFile.write(page), "\(name)/pages/\(page.id).json.gz")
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
                if case .ready(let page) = try page(id) { pages[id] = page }
            }
            return Notebook(pageList: pageList, pages: pages)
        }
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
