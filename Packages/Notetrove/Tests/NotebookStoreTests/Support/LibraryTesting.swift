import Foundation
import NotebookFormat
import TestSupport

@testable import NotebookStore

/// A folder with a library that two devices share.
protocol LibraryTesting {
    var test: TestFolder { get }
    var location: FolderLocation { get }
    var library: Library { get }
}

extension LibraryTesting {
    static func setUp() throws -> (TestFolder, FolderLocation, Library) {
        let test = try TestFolder()
        let root = test.url.appending(path: "Library")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let location = test.location(at: root)
        return (test, location, Library(location, privateCopies: test.url.appending(path: "Private")))
    }

    var mechanics: NotebookReference { NotebookReference(title: "Mechanics", folder: "Physics") }

    /// The library of another device that shares the folder.
    var otherLibrary: Library {
        Library(location, privateCopies: test.url.appending(path: "Other"))
    }

    func createMechanics() async throws -> OpenNotebook {
        try await location.addFolder("Physics")
        return try await library.create(notebook(1, 2), as: mechanics)
    }

    func write(_ stroke: JSONValue, in notebook: OpenNotebook) async throws {
        let device = notebook.device
        try await notebook.copy.edit { $0.write(stroke, on: .numbered(1), by: device) }
    }

    func exchange(_ notebook: OpenNotebook, _ reference: NotebookReference) async throws {
        _ = try await notebook.copy.exchange(with: location.files(of: reference))
    }
}
