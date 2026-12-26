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
