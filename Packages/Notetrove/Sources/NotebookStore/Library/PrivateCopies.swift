import Foundation
import NotebookFormat

/// What is known about a private copy without opening it.
struct PrivateCopyRecord: Codable, Hashable, Sendable {
    var notebook: String
    var place: NotebookReference
    var lastOpened: Date

    /// Whether this is the id that a device gives the notebook if it takes it for a duplicate.
    func wasRenamed(to id: NotebookID) -> Bool {
        NotebookID(notebook)?.forDuplicate(named: place.path) == id
    }
}

/// The folder with all private copies of a library.
///
/// Each copy has a folder of its own with the notebook, its history, a record, and the id under which this device edits
/// it.
struct PrivateCopies: Sendable {
    static let lifetime: TimeInterval = 30 * 24 * 3600

    let url: URL

    /// The folders are always made from their names, because the system can return other URLs for the same folder.
    func records() throws -> [(folder: URL, record: PrivateCopyRecord)] {
        try folders().compactMap { folder in
            guard FileManager.default.fileExists(atPath: recordURL(folder).path) else { return nil }
            let data = try Data(contentsOf: recordURL(folder))
            return (folder, try JSONDecoder().decode(PrivateCopyRecord.self, from: data))
        }
    }

    private func folders() throws -> [URL] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: url.path).sorted().map { url.appending(path: $0) }
    }

    func write(_ record: PrivateCopyRecord, in folder: URL) throws {
        try JSONEncoder().encode(record).write(to: recordURL(folder), options: .atomic)
    }

    /// Copies all files of a shared notebook. An interrupted copy has no record and is removed by `removeUnfinished`.
    func add(_ files: any NotebookFiles, _ record: PrivateCopyRecord) async throws -> URL {
        let folder = url.appending(path: UUID().uuidString)
        let notebook = folder.appending(path: "notebook")
        for name in ["pages", "assets"] {
            try FileManager.default.createDirectory(
                at: notebook.appending(path: name),
                withIntermediateDirectories: true
            )
        }
        for entry in try await files.list() where !entry.isConflictVersion && FileName(entry.name).belongsInCopy {
            do {
                try await files.copy(entry, to: notebook.appending(path: entry.name))
            } catch .notFound, .changed {
                // It arrives with the next exchange.
                continue
            }
        }
        try write(record, in: folder)
        return folder
    }

    /// Moves a copy here from the folder of another library.
    ///
    /// The new place is written first. If the app is ended in between, the old library finds the notebook by its id.
    func takeOver(_ folder: URL, _ record: PrivateCopyRecord) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try write(record, in: folder)
        try FileManager.default.moveItem(at: folder, to: url.appending(path: folder.lastPathComponent))
    }

    func removeUnfinished() throws {
        for folder in try folders() where !FileManager.default.fileExists(atPath: recordURL(folder).path) {
            try remove(folder)
        }
    }

    func remove(_ folder: URL) throws {
        try FileManager.default.removeItem(at: folder)
    }

    func removeIfPresent(_ folder: URL) throws {
        if FileManager.default.fileExists(atPath: folder.path) {
            try remove(folder)
        }
    }

    /// Copies that hold nothing unsent and haven't been opened for a while.
    func unused(now: Date = Date()) throws -> [(folder: URL, record: PrivateCopyRecord)] {
        try records().filter { folder, record in
            now.timeIntervalSince(record.lastOpened) > Self.lifetime && !hasUnsentChanges(in: folder)
        }
    }

    func hasUnsentChanges(in folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: folder.appending(path: "unsent").path)
    }

    /// The id under which this device edits a notebook.
    ///
    /// It isn't part of backups. A restored private copy may be older than what this device has sent, and with the old
    /// id its next edit could count as newer than edits it has forgotten.
    func device(in folder: URL) throws -> DeviceID {
        let text = FileManager.default.contents(atPath: deviceURL(folder).path).map {
            String(decoding: $0, as: UTF8.self)
        }
        if let device = text.flatMap(DeviceID.init) { return device }
        return try renewDevice(in: folder)
    }

    func renewDevice(in folder: URL) throws -> DeviceID {
        let device = DeviceID(value: .random(in: 1 ... .max))
        var url = deviceURL(folder)
        try Data(device.description.utf8).write(to: url, options: .atomic)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        return device
    }

    private func recordURL(_ folder: URL) -> URL {
        folder.appending(path: "record.json")
    }

    private func deviceURL(_ folder: URL) -> URL {
        folder.appending(path: "device")
    }
}

extension FileName {
    fileprivate var belongsInCopy: Bool {
        switch self {
        case .pageList, .page, .asset: true
        case .otherPageList, .otherPage, .leftoverPageList, .leftoverPage, .unknown: false
        }
    }
}
