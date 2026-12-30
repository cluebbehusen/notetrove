import Foundation
import NotebookFormat

@testable import NotebookStore

/// A temporary folder that is removed when the test ends.
final class TestFolder: Sendable {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "NotebookStoreTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    var trash: URL { url.appending(path: "Trash") }

    /// A location that never puts anything into the Trash of the person who runs the tests.
    func location(at root: URL) -> FolderLocation {
        let trash = trash
        return FolderLocation(root) { item in
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            var target = trash.appending(path: item.lastPathComponent)
            if FileManager.default.fileExists(atPath: target.path) {
                target = trash.appending(path: "\(UUID().uuidString) \(item.lastPathComponent)")
            }
            try FileManager.default.moveItem(at: item, to: target)
        }
    }

    deinit {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            print("could not remove \(url.path): \(error)")
        }
    }

    func bytes(_ name: String) throws -> [UInt8] {
        [UInt8](try Data(contentsOf: url.appending(path: name)))
    }

    /// Writes a file as another program would, without any checks.
    func put(_ bytes: [UInt8], _ name: String, age: TimeInterval = 0) throws {
        let target = url.appending(path: name)
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(bytes).write(to: target, options: .atomic)
        let date = Date(timeIntervalSinceNow: -age)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: target.path)
    }

    var names: [String] {
        get throws {
            try PackageFolder(url).list().map(\.name)
        }
    }

    func names(in folder: String) throws -> [String] {
        try PackageFolder(url.appending(path: folder)).list().map(\.name)
    }
}

extension [UInt8] {
    init(_ text: String) {
        self.init(text.utf8)
    }
}
