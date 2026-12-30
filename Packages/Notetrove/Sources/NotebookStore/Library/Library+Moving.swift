import Foundation
import NotebookFormat

extension Library {
    /// Moves a notebook to another library, together with its history and with edits that haven't been sent yet.
    ///
    /// The original goes to the trash at the very end. If something fails before, it stays where it is, and moving it
    /// again goes on from there. The notebook must not be open.
    @discardableResult
    public func move(
        _ reference: NotebookReference,
        to other: Library,
        in folder: String? = nil
    ) async throws -> NotebookReference {
        let notebook = try await openNotebook(reference)
        defer { close(notebook) }
        let files = location.files(of: reference)
        let (original, damaged) = try await takeIn(files, notebook)

        let (target, isThere) = try await other.place(
            for: NotebookReference(title: reference.title, folder: folder ?? reference.folder),
            await notebook.copy.pageList.id
        )
        if !isThere {
            try await copy(reference, to: other, as: target)
        }
        // If both libraries were the same, this would remove the only notebook in the end.
        guard try await other.location.files(of: target).list() != original else {
            throw FileError.changed(reference.path)
        }
        try await other.takeOver(notebook, at: target, damaged: damaged)

        // Someone can have changed the original in the meantime.
        try await compareFiles(of: reference, with: target, in: other, damaged: damaged)
        guard try await files.list() == original else { throw FileError.changed(reference.path) }
        if !isThere {
            let copied = Set(try await other.location.files(of: target).list().map(\.name))
            guard copied.isSuperset(of: original.map(\.name)) else { throw StoreError.changesNotSent }
        }
        try await location.remove(reference)
        try copies.removeIfPresent(notebook.folder)
        return target
    }

    /// Exchanges until the private copy has everything in exactly these files. Also returns those that can't be read.
    private func takeIn(
        _ files: any NotebookFiles,
        _ notebook: OpenNotebook
    ) async throws -> (files: [FileEntry], damaged: Set<String>) {
        for _ in 0..<5 {
            let before = try await files.list()
            let report = try await exchange(notebook)
            if try await files.list() == before {
                return (before, Set(report.problems.map(\.name)))
            }
        }
        throw StoreError.keepsChanging
    }

    /// Fails if a file that an exchange can't merge isn't the same in both places, because it can have changed since it was
    /// copied. These are damaged files and files from other programs. The latter can also be in folders that
    /// `NotebookFiles` doesn't list.
    private func compareFiles(
        of reference: NotebookReference,
        with target: NotebookReference,
        in other: Library,
        damaged: Set<String>
    ) async throws {
        let temporary = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { removeTemporary(temporary) }
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        let mine = temporary.appending(path: "mine")
        let theirs = temporary.appending(path: "theirs")
        try await location.copy(reference, to: mine)
        try await other.location.copy(target, to: theirs)
        for name in try FileManager.default.subpathsOfDirectory(atPath: mine.path)
        where FileName(name) == .unknown || damaged.contains(name) {
            let file = mine.appending(path: name)
            guard try file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory != true else { continue }
            guard FileManager.default.contentsEqual(atPath: file.path, andPath: theirs.appending(path: name).path)
            else { throw StoreError.changesNotSent }
        }
    }

    private func copy(_ reference: NotebookReference, to other: Library, as target: NotebookReference) async throws {
        let temporary = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { removeTemporary(temporary) }
        try await location.copy(reference, to: temporary)
        try await other.location.add(temporary, as: target)
    }

    /// The place where an earlier attempt has put the notebook, or a free one with the same name.
    private func place(
        for reference: NotebookReference,
        _ id: NotebookID
    ) async throws -> (NotebookReference, isThere: Bool) {
        try await addFolders(reference.folder)
        var taken: Set<NotebookReference> = []
        for case .notebook(let other, _) in try await location.items(in: reference.folder) {
            taken.insert(other)
            guard other.title.hasPrefix(reference.title) else { continue }
            do {
                if try await self.id(of: location.files(of: other)) == id { return (other, true) }
            } catch {
                // It can't be read at the moment, so it has to be taken for another notebook.
                continue
            }
        }
        for number in 1...1000 {
            let title = number == 1 ? reference.title : "\(reference.title) \(number)"
            let candidate = NotebookReference(title: title, folder: reference.folder)
            if !taken.contains(candidate), await !location.exists(candidate) { return (candidate, false) }
        }
        throw FileError.changed(reference.path)
    }

    /// Adds a folder and the ones around it, as far as they are missing.
    public func addFolders(_ path: String) async throws {
        var parent = ""
        for name in path.split(separator: "/") {
            let folder = parent.isEmpty ? String(name) : "\(parent)/\(name)"
            if try await !location.items(in: parent).contains(.folder(path: folder)) {
                try await location.addFolder(folder)
            }
            parent = folder
        }
    }

    /// Goes on with the private copy that another library had of a notebook.
    ///
    /// The exchange proves that everything in it has arrived at its new place. Files that were `damaged` before are
    /// there too, and are still damaged.
    private func takeOver(_ notebook: OpenNotebook, at reference: NotebookReference, damaged: Set<String>) async throws
    {
        let report = try await notebook.copy.exchange(with: location.files(of: reference))
        guard await !notebook.copy.hasUnsentChanges, damaged.isSuperset(of: report.problems.map(\.name)) else {
            throw StoreError.changesNotSent
        }
        let id = await notebook.copy.pageList.id.description
        if let own = try copies.records().first(where: { $0.record.notebook == id }) {
            // This library has a private copy already, and it gets everything with its next exchange. The other one is
            // removed, so it must not be the only one that has a readable version of something.
            guard report.problems.isEmpty else { throw StoreError.changesNotSent }
            try PageHistory(ofCopyIn: own.folder).add(PageHistory(ofCopyIn: notebook.folder))
            return
        }
        try copies.takeOver(notebook.folder, PrivateCopyRecord(notebook: id, place: reference, lastOpened: Date()))
    }
}
