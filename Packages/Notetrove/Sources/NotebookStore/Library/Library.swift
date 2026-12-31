public import Foundation
public import NotebookFormat

/// A notebook that is open for editing.
public struct OpenNotebook: Sendable {
    public let copy: PrivateCopy
    /// The id under which this device edits the notebook.
    public let device: DeviceID
    let folder: URL
}

/// What the library shows of a notebook without opening it.
public struct NotebookPreview: Sendable {
    public let pageList: PageList
    /// `nil` if the notebook has no pages, or if the page isn't needed.
    public let firstPage: PageState?
}

/// The notebooks in one place, together with the private copies that this device has of them.
public actor Library {
    public nonisolated let location: any Location
    let copies: PrivateCopies
    /// Open notebooks by the folder of their private copy. Everyone who opens the same one shares it, because two objects
    /// for one copy wouldn't notice what the other saves.
    private var open: [URL: (notebook: OpenNotebook, users: Int)] = [:]

    /// `folder` is where this device keeps its private copies.
    public init(_ location: any Location, privateCopies folder: URL) {
        self.location = location
        copies = PrivateCopies(url: folder)
    }

    /// Removes what is left of interrupted or long unused private copies, and old versions of pages. To be called once,
    /// when the app starts.
    public func cleanUp(now: Date = Date()) async throws {
        try copies.removeUnfinished()
        for (folder, _) in try copies.records() {
            try PageHistory(ofCopyIn: folder).removeOldVersions(now: now)
        }
        for (folder, record) in try copies.unused(now: now) where open[folder] == nil {
            let isInLibrary = await isInLibrary(folder, record)
            // Someone can have opened the notebook in the meantime.
            guard isInLibrary, open[folder] == nil else { continue }
            if try copies.unused(now: now).contains(where: { $0.folder == folder }) {
                try copies.remove(folder)
            }
        }
    }

    /// Whether nothing would be lost without a private copy.
    ///
    /// A sync service can have brought back an old version of the notebook since it was used last, and then this is the
    /// only place with the latest edits. An exchange sends them again.
    private func isInLibrary(_ folder: URL, _ record: PrivateCopyRecord) async -> Bool {
        do {
            let notebook = try await share(folder)
            defer { close(notebook) }
            // What the library has damaged may only be readable here.
            return try await exchange(notebook).problems.isEmpty
        } catch StoreError.sharedNotebookIsGone {
            // Someone has deleted it. If the whole library is out of reach, it may still be there.
            return await canBeListed(record.place.folder)
        } catch {
            return false
        }
    }

    /// Also `true` if the folder itself was deleted, as long as the library can be read.
    private func canBeListed(_ folder: String) async -> Bool {
        do {
            _ = try await location.items(in: folder)
            return true
        } catch .notFound where !folder.isEmpty {
            return await canBeListed(folder.split(separator: "/").dropLast().joined(separator: "/"))
        } catch {
            return false
        }
    }

    /// Notebooks with edits that haven't reached the library yet.
    public func unsentNotebooks() throws -> [NotebookReference] {
        try copies.records().filter { copies.hasUnsentChanges(in: $0.folder) }.map(\.record.place)
    }

    /// Creates a notebook and opens it.
    public func create(_ notebook: Notebook, as reference: NotebookReference) async throws -> OpenNotebook {
        let temporary = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { removeTemporary(temporary) }
        let versions = NotebookVersions()
        let plan = ChangePlan(from: versions, loaded: [:], to: notebook)
        if let problem = plan.problems.first {
            throw StoreError.notWritable(problem)
        }
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        try PackageFolder(temporary).apply(plan.changes)
        try await location.add(temporary, as: reference)
        return try await openNotebook(reference)
    }

    /// Opens the private copy of a notebook, and makes one if there is none yet.
    ///
    /// The shared notebook doesn't have to be available or readable if there is a private copy.
    public func openNotebook(_ reference: NotebookReference) async throws -> OpenNotebook {
        let files = location.files(of: reference)
        let id: NotebookID
        do {
            id = try await self.id(of: files)
        } catch {
            guard let (folder, record) = try copies.records().first(where: { $0.record.place == reference }) else {
                throw error
            }
            return try await openCopy(folder, record)
        }
        // The cleanup can have removed a copy while the notebook was read.
        let records = try copies.records()
        for (folder, record) in records where record.place == reference && record.wasRenamed(to: id) {
            let notebook = try await openCopy(folder, record)
            do {
                try await adopt(id, by: notebook)
                return notebook
            } catch {
                close(notebook)
                throw error
            }
        }
        for (folder, record) in records where record.notebook == id.description {
            if record.place == reference {
                return try await openCopy(folder, record)
            }
            if await !location.exists(record.place) {
                var moved = record
                moved.place = reference
                return try await openCopy(folder, moved)
            }
            return try await openDuplicate(of: id, at: reference, files)
        }
        return try await addCopy(id, reference, files)
    }

    /// Where an open notebook is now. Someone can have moved it.
    public func place(of notebook: OpenNotebook) throws -> NotebookReference? {
        try copies.records().first { $0.folder == notebook.folder }?.record.place
    }

    /// Exchanges a notebook with the library.
    public func exchange(_ notebook: OpenNotebook) async throws -> ChangeReport {
        guard let record = try copies.records().first(where: { $0.folder == notebook.folder })?.record else {
            throw StoreError.sharedNotebookIsGone
        }
        let files = location.files(of: record.place)
        do {
            return try await notebook.copy.exchange(with: files)
        } catch StoreError.differentNotebook {
            let id = try await self.id(of: files)
            guard record.wasRenamed(to: id) else { throw StoreError.differentNotebook }
            try await adopt(id, by: notebook)
            return try await notebook.copy.exchange(with: files)
        }
    }

    /// Two devices don't always agree about which of two notebooks is the duplicate. One of them can have edited this one
    /// before the other has given it a new id.
    private func adopt(_ id: NotebookID, by notebook: OpenNotebook) async throws {
        try await notebook.copy.adopt(id, by: notebook.device)
        guard var record = try copies.records().first(where: { $0.folder == notebook.folder })?.record else { return }
        record.notebook = id.description
        try copies.write(record, in: notebook.folder)
    }

    /// Reads the beginning of a notebook.
    ///
    /// Edits that haven't been sent are only in the private copy. Without any, the library is at least as new.
    /// `needsPage` can say that the page list is enough.
    public func preview(
        of reference: NotebookReference,
        needsPage: @Sendable (PageList) -> Bool = { _ in true }
    ) async throws -> NotebookPreview {
        guard let folder = try copies.records().first(where: { $0.record.place == reference })?.folder else {
            return try await sharedPreview(of: reference, needsPage)
        }
        if !copies.hasUnsentChanges(in: folder) {
            do {
                return try await sharedPreview(of: reference, needsPage)
            } catch {
                // The private copy can still be shown, for example without a connection.
            }
        }
        let copy = try open[folder]?.notebook.copy ?? PrivateCopy(at: folder)
        let list = await copy.pageList
        guard needsPage(list), let first = list.pages.first else {
            return NotebookPreview(pageList: list, firstPage: nil)
        }
        return NotebookPreview(pageList: list, firstPage: await copy.page(first))
    }

    private func sharedPreview(
        of reference: NotebookReference,
        _ needsPage: @Sendable (PageList) -> Bool
    ) async throws -> NotebookPreview {
        let files = location.files(of: reference)
        let entries = try await files.list().filter { !$0.isConflictVersion }
        guard let entry = entries.first(where: { $0.name == "notebook.json" }) else {
            throw FileError.notFound("notebook.json")
        }
        let list = try DocumentFile.readPageList(try await files.read(entry))
        guard needsPage(list), let first = list.pages.first else {
            return NotebookPreview(pageList: list, firstPage: nil)
        }
        let names = [true, false].map { FileName.path(of: first, isCompressed: $0) }
        guard let pageEntry = entries.first(where: { names.contains($0.name) }) else {
            return NotebookPreview(pageList: list, firstPage: .missing)
        }
        do {
            let page = try DocumentFile.readPage(try await files.read(pageEntry))
            return NotebookPreview(pageList: list, firstPage: .ready(page))
        } catch let error as DocumentError {
            return NotebookPreview(pageList: list, firstPage: .unusable(.unreadable(error)))
        }
    }

    public func rename(_ reference: NotebookReference, to target: NotebookReference) async throws {
        try await location.move(reference, to: target)
        for (folder, var record) in try copies.records() where record.place == reference {
            record.place = target
            try copies.write(record, in: folder)
        }
    }

    /// Deletes a notebook. Nothing is deleted if edits can't be sent before.
    public func remove(_ reference: NotebookReference) async throws {
        try await remove(copies.records().filter { $0.record.place == reference }) {
            try await location.remove(reference)
        }
    }

    /// Deletes something together with the private copies of the notebooks in it.
    ///
    /// The person can still get everything back from the trash, and then it has to be complete. If a page is damaged there,
    /// the private copy can have the only readable version, so it stays until the cleanup.
    func remove(_ known: [(folder: URL, record: PrivateCopyRecord)], _ delete: () async throws -> Void) async throws {
        var unneeded: [URL] = []
        for (folder, record) in known where await isAtPlace(record) {
            let isComplete = await isInLibrary(folder, record)
            try await sendChanges(in: folder, record)
            if isComplete {
                unneeded.append(folder)
            } else if var record = try copies.records().first(where: { $0.folder == folder })?.record {
                // The cleanup counts from now on.
                record.lastOpened = Date()
                try copies.write(record, in: folder)
            }
        }
        try await delete()
        for folder in unneeded {
            open[folder] = nil
            try copies.remove(folder)
        }
    }

    private func sendChanges(in folder: URL, _ record: PrivateCopyRecord) async throws {
        guard copies.hasUnsentChanges(in: folder) else { return }
        let notebook = try await openCopy(folder, record)
        defer { close(notebook) }
        _ = try await exchange(notebook)
        guard !copies.hasUnsentChanges(in: folder) else { throw StoreError.changesNotSent }
    }

    /// Whether the notebook of a private copy is still where it was. Another one can have its name now.
    private func isAtPlace(_ record: PrivateCopyRecord) async -> Bool {
        guard await location.exists(record.place) else { return false }
        do {
            let id = try await id(of: location.files(of: record.place))
            return id.description == record.notebook || record.wasRenamed(to: id)
        } catch {
            // It can't be read at the moment, so it has to be taken for the same one.
            return true
        }
    }

    /// Writes a notebook to the library again after someone has deleted or moved it. The app has to ask first, because
    /// that may have been on purpose.
    public func putBack(_ notebook: OpenNotebook, as reference: NotebookReference) async throws {
        try await location.add(notebook.folder.appending(path: "notebook"), as: reference)
        guard var record = try copies.records().first(where: { $0.folder == notebook.folder })?.record else { return }
        record.place = reference
        try copies.write(record, in: notebook.folder)
    }

    /// To be called once by everyone who has opened the notebook. After the last one, it is read from its files again.
    public func close(_ notebook: OpenNotebook) {
        guard let users = open[notebook.folder]?.users else { return }
        if users > 1 {
            open[notebook.folder]?.users = users - 1
        } else {
            open[notebook.folder] = nil
        }
    }

    /// The device has to continue under a new id after a conflict copy was made again.
    public func renewDevice(of notebook: OpenNotebook) throws -> OpenNotebook {
        let device = try copies.renewDevice(in: notebook.folder)
        let renewed = OpenNotebook(copy: notebook.copy, device: device, folder: notebook.folder)
        open[notebook.folder]?.notebook = renewed
        return renewed
    }

    func id(of files: any NotebookFiles) async throws -> NotebookID {
        guard let entry = try await files.list().first(where: { $0.name == "notebook.json" && !$0.isConflictVersion })
        else { throw FileError.notFound("notebook.json") }
        do {
            return try DocumentFile.readPageList(try await files.read(entry)).id
        } catch let error as DocumentError {
            throw StoreError.unreadablePageList(error)
        }
    }

    private func openCopy(_ folder: URL, _ record: PrivateCopyRecord) async throws -> OpenNotebook {
        var record = record
        record.lastOpened = Date()
        try copies.write(record, in: folder)
        return try await share(folder)
    }

    private func share(_ folder: URL) async throws -> OpenNotebook {
        if let (notebook, users) = open[folder] {
            open[folder]?.users = users + 1
            return notebook
        }
        let notebook = OpenNotebook(
            copy: try PrivateCopy(at: folder),
            device: try copies.device(in: folder),
            folder: folder
        )
        open[folder] = (notebook, 1)
        do {
            try await notebook.copy.recover()
            return notebook
        } catch {
            // People can still read their notes, for example if the iPad is full. Edits under a new id don't count as
            // newer than what was left behind, so the next exchange merges both.
            do {
                return try renewDevice(of: notebook)
            } catch {
                close(notebook)
                throw error
            }
        }
    }

    private func addCopy(
        _ id: NotebookID,
        _ reference: NotebookReference,
        _ files: any NotebookFiles
    ) async throws -> OpenNotebook {
        let record = PrivateCopyRecord(notebook: id.description, place: reference, lastOpened: Date())
        let folder = try await copies.add(files, record)
        // Someone else may have opened the same notebook while its files were copied.
        let other = try copies.records().first { $0.record.notebook == record.notebook && $0.folder != folder }
        guard let other, other.record.place == reference else { return try await openCopy(folder, record) }
        try copies.remove(folder)
        return try await openCopy(other.folder, other.record)
    }

    /// Someone has duplicated a notebook in a file manager. The duplicate gets an id of its own before it is edited.
    private func openDuplicate(
        of id: NotebookID,
        at reference: NotebookReference,
        _ files: any NotebookFiles
    ) async throws -> OpenNotebook {
        let newID = id.forDuplicate(named: reference.path)
        guard let entry = try await files.list().first(where: { $0.name == "notebook.json" && !$0.isConflictVersion })
        else { throw FileError.changed("notebook.json") }
        let list = try DocumentFile.readPageList(try await files.read(entry))
        guard list.id == id else { throw FileError.changed("notebook.json") }
        let renamed = list.duplicated(as: newID, by: DeviceID(value: .random(in: 1 ... .max)))
        try await files.apply([
            .write(name: entry.name, contents: try DocumentFile.write(renamed), replacing: entry)
        ])
        return try await openNotebook(reference)
    }

    func removeTemporary(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            // The system empties the temporary directory by itself.
        }
    }
}
