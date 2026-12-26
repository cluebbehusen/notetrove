import Foundation
import Testing

@testable import NotebookStore

@Suite struct PackageFolderTests {
    private let test: TestFolder
    private let folder: PackageFolder

    init() throws {
        test = try TestFolder()
        folder = PackageFolder(test.url)
    }

    private func entry(_ name: String) throws -> FileEntry {
        try #require(try folder.list().first { $0.name == name })
    }

    @Test func listsDocumentsAndAssets() throws {
        for name in ["notebook.json", "pages/a.json", "assets/b.png", "derived/preview.png", "pages/.hidden"] {
            try test.put([1], name)
        }
        try FileManager.default.createSymbolicLink(
            at: test.url.appending(path: "pages/link.json"),
            withDestinationURL: test.url.appending(path: "notebook.json")
        )
        #expect(try test.names == ["notebook.json", "pages/.hidden", "pages/a.json", "assets/b.png"])
    }

    @Test func aMissingFolderIsNotAnEmptyOne() {
        #expect(throws: FileError.notFound("")) { try PackageFolder(test.url.appending(path: "gone")).list() }
    }

    @Test func writesReadsAndReplaces() throws {
        try folder.apply([.write(name: "pages/a.json", contents: Array("one"), replacing: nil)])
        let first = try entry("pages/a.json")
        #expect(try folder.read(first) == Array("one"))
        try folder.apply([.write(name: "pages/a.json", contents: Array("two"), replacing: first)])
        #expect(try test.bytes("pages/a.json") == Array("two"))
        #expect(try test.names == ["pages/a.json"])
        #expect(throws: FileError.changed("pages/a.json")) { try folder.read(first) }
    }

    @Test func aNewFileDoesNotReplaceAnother() throws {
        try test.put(Array("theirs"), "a.json")
        #expect(throws: FileError.changed("a.json")) {
            try folder.apply([.write(name: "a.json", contents: Array("ours"), replacing: nil)])
        }
        #expect(try test.bytes("a.json") == Array("theirs"))
        #expect(try test.names == ["a.json"])
    }

    @Test func aFileThatChangedIsPutBack() throws {
        try test.put(Array("old"), "a.json")
        let old = try entry("a.json")
        try test.put(Array("theirs"), "a.json")
        #expect(throws: FileError.changed("a.json")) {
            try folder.apply([.write(name: "a.json", contents: Array("ours"), replacing: old)])
        }
        #expect(throws: FileError.changed("a.json")) { try folder.apply([.remove(old)]) }
        #expect(try test.bytes("a.json") == Array("theirs"))
        #expect(try test.names == ["a.json"])
    }

    @Test func aLinkInThePlaceOfAFileIsPutBack() throws {
        try test.put(Array("old"), "a.json")
        let old = try entry("a.json")
        let file = test.url.appending(path: "a.json")
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createSymbolicLink(atPath: file.path, withDestinationPath: "elsewhere")
        #expect(throws: FileError.changed("a.json")) {
            try folder.apply([.write(name: "a.json", contents: Array("ours"), replacing: old)])
        }
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.path) == "elsewhere")
    }

    @Test func aFileThatIsGoneIsNotWrittenAgain() throws {
        try test.put(Array("old"), "a.json")
        let old = try entry("a.json")
        try folder.apply([.remove(old), .remove(old)])
        #expect(throws: FileError.changed("a.json")) {
            try folder.apply([.write(name: "a.json", contents: Array("ours"), replacing: old)])
        }
        #expect(try test.names.isEmpty)
    }

    /// Between the check and the replacement of a file there is always a moment in which another version can arrive.
    @Test(arguments: ["replace a.json", "check a.json"])
    func aVersionThatArrivesDuringAReplacementSurvives(step: String) throws {
        try test.put(Array("old"), "a.json")
        let old = try entry("a.json")
        let test = test
        let folder = PackageFolder(test.url) { current throws(FileError) in
            guard current == step else { return }
            do {
                try test.put(Array("theirs"), "a.json")
            } catch {
                throw .failed(name: "a.json", code: EIO)
            }
        }
        do {
            try folder.apply([.write(name: "a.json", contents: Array("ours"), replacing: old)])
        } catch {
            #expect(error == .changed("a.json"))
        }
        #expect(try test.bytes("a.json") == Array("theirs"))
    }

    @Test func assetsAreAddedOnce() throws {
        let other = try TestFolder()
        let source = other.url.appending(path: "source")
        try Data([1, 2]).write(to: source)
        try folder.apply([.addAsset(name: "assets/x.png", from: source), .addAsset(name: "assets/x.png", from: source)])
        #expect(try test.bytes("assets/x.png") == [1, 2])
        #expect(try test.names == ["assets/x.png"])

        let copy = other.url.appending(path: "copy")
        try folder.copy(try entry("assets/x.png"), to: copy)
        #expect(try Data(contentsOf: copy) == Data([1, 2]))
    }

    @Test func rejectsFilesThatAreTooLarge() throws {
        try test.put([], "a.json")
        let handle = try FileHandle(forWritingTo: test.url.appending(path: "a.json"))
        try handle.truncate(atOffset: UInt64(PackageFolder.largestDocument) + 1)
        try handle.close()
        let entry = try entry("a.json")
        #expect(throws: FileError.tooLarge("a.json")) { try folder.read(entry) }
    }

    @Test func reportsAFolderThatCannotBeWritten() throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: test.url.path)
        #expect(throws: FileError.failed(name: "a.json", code: EACCES)) {
            try folder.apply([.write(name: "a.json", contents: [1], replacing: nil)])
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: test.url.path)
    }
}
