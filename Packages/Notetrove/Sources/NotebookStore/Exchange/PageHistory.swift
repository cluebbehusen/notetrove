public import Foundation
public import NotebookFormat

/// Earlier versions of pages, kept on this device for a while.
struct PageHistory: Sendable {
    static let lifetime: TimeInterval = 30 * 24 * 3600

    let url: URL

    init(ofCopyIn folder: URL) {
        url = folder.appending(path: "history")
    }

    /// Keeps the version of a page that a file contains. Cloning takes hardly any space until the file changes.
    func keep(_ page: PageID, in entry: FileEntry, of folder: PackageFolder) throws(FileError) {
        let pageFolder = url.appending(path: page.description)
        do {
            try FileManager.default.createDirectory(at: pageFolder, withIntermediateDirectories: true)
        } catch CocoaError.fileWriteOutOfSpace {
            throw .diskFull
        } catch {
            throw .failed(name: "history", code: EIO)
        }
        let suffix = entry.name.hasSuffix(".gz") ? "json.gz" : "json"
        try folder.copy(entry, to: pageFolder.appending(path: "\(UUID().uuidString).\(suffix)"))
    }

    /// The versions of a page, the latest first.
    func versions(of page: PageID) throws -> [EarlierPage] {
        try files(of: page.description).map { EarlierPage(url: $0.url, date: $0.date ?? .distantPast) }
            .sorted { $0.date > $1.date }
    }

    /// Adds the versions from another private copy of the same notebook. They count as replaced today, because the date
    /// is when a file was added to its folder. The oldest are added first, so that they stay in order.
    func add(_ other: PageHistory) throws {
        for page in try other.names(in: other.url) {
            let folder = url.appending(path: page)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (file, _) in try other.files(of: page).sorted(by: { $0.date ?? .distantPast < $1.date ?? .distantPast })
            {
                let target = folder.appending(path: file.lastPathComponent)
                if !FileManager.default.fileExists(atPath: target.path) {
                    try FileManager.default.copyItem(at: file, to: target)
                }
            }
        }
    }

    /// A version whose age isn't known stays.
    func removeOldVersions(now: Date = Date()) throws {
        for folder in try names(in: url) {
            for (file, date) in try files(of: folder) {
                if let date, now.timeIntervalSince(date) > Self.lifetime {
                    try FileManager.default.removeItem(at: file)
                }
            }
        }
    }

    /// With the date at which each was added to its folder. A clone has the creation date of the file it was made from.
    private func files(of folder: String) throws -> [(url: URL, date: Date?)] {
        let folder = url.appending(path: folder)
        return try names(in: folder).map { name in
            let file = folder.appending(path: name)
            return (file, try file.resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate)
        }
    }

    private func names(in folder: URL) throws -> [String] {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: folder.path)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }
}

public struct EarlierPage: Hashable, Sendable {
    let url: URL
    /// When this version was replaced.
    public let date: Date

    public func load() throws -> Page {
        try DocumentFile.readPage([UInt8](Data(contentsOf: url)))
    }
}
