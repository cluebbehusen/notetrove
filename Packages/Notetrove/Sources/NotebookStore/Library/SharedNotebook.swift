import Foundation

/// A notebook in a folder that others may use at the same time. In iCloud Drive this includes download states and the
/// versions that iCloud keeps after a conflict.
struct SharedNotebook: NotebookFiles {
    private static let versionMark = "conflict "

    let url: URL
    let coordination: FileCoordination

    func list() async throws(FileError) -> [FileEntry] {
        try requestDownload()
        return try await coordination.read(url) { url in
            var entries = try PackageFolder(url).list()
            for (id, folder) in Self.conflictVersions(of: url) {
                do {
                    entries += try folder.list().map { entry in
                        let mark = Self.versionMark + id + " " + entry.mark
                        return FileEntry(
                            name: entry.name,
                            mark: mark,
                            modified: entry.modified,
                            isConflictVersion: true
                        )
                    }
                } catch FileError.notFound {
                    // iCloud sometimes reports a version whose files are already gone.
                    continue
                }
            }
            return entries
        }
    }

    func read(_ entry: FileEntry) async throws(FileError) -> [UInt8] {
        try await coordination.read(url) { url in
            let (folder, original) = try Self.locate(entry, in: url)
            return try folder.read(original)
        }
    }

    func read(_ entries: [FileEntry]) async -> [Result<[UInt8], FileError>] {
        do {
            return try await coordination.read(url) { url in
                entries.map { entry in
                    Result { () throws(FileError) in
                        let (folder, original) = try Self.locate(entry, in: url)
                        return try folder.read(original)
                    }
                }
            }
        } catch {
            return entries.map { _ in .failure(error) }
        }
    }

    func copy(_ entry: FileEntry, to target: URL) async throws(FileError) {
        try await coordination.read(url) { url in
            let (folder, original) = try Self.locate(entry, in: url)
            try folder.copy(original, to: target)
        }
    }

    func apply(_ changes: [FileChange]) async throws(FileError) {
        try await coordination.write(url, options: .forMerging) { url in
            var settled: [String: Set<String>] = [:]
            var ordinary: [FileChange] = []
            for change in changes {
                if case .remove(let entry) = change, let id = Self.version(of: entry) {
                    settled[id, default: []].insert(entry.name)
                } else {
                    ordinary.append(change)
                }
            }
            try PackageFolder(url).apply(ordinary)
            try Self.resolve(settled, of: url)
        }
    }

    /// Fails while the notebook has never been downloaded. An older version than the one in the cloud is good enough,
    /// because the newer one is merged when it arrives.
    private func requestDownload() throws(FileError) {
        do {
            var url = url
            if FolderLocation.isNotDownloaded(url) {
                try FileManager.default.startDownloadingUbiquitousItem(at: url)
                throw FileError.notDownloaded(url.lastPathComponent)
            }
            url.removeAllCachedResourceValues()
            let values = try url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
            guard values.isUbiquitousItem == true, values.ubiquitousItemDownloadingStatus != .current else { return }
            try FileManager.default.startDownloadingUbiquitousItem(at: url)
            if values.ubiquitousItemDownloadingStatus == .notDownloaded {
                throw FileError.notDownloaded(url.lastPathComponent)
            }
        } catch {
            throw FileError(error, name: "")
        }
    }
}

// MARK: - Conflict versions

extension SharedNotebook {
    private static func conflictVersions(of url: URL) -> [(id: String, folder: PackageFolder)] {
        (NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []).map { (id(of: $0), PackageFolder($0.url)) }
    }

    private static func id(of version: NSFileVersion) -> String {
        version.url.lastPathComponent.replacing(" ", with: "_")
    }

    private static func version(of entry: FileEntry) -> String? {
        guard entry.isConflictVersion else { return nil }
        return entry.mark.dropFirst(versionMark.count).split(separator: " ").first.map(String.init)
    }

    private static func locate(_ entry: FileEntry, in url: URL) throws(FileError) -> (PackageFolder, FileEntry) {
        guard let id = version(of: entry) else { return (PackageFolder(url), entry) }
        guard let version = conflictVersions(of: url).first(where: { $0.id == id }) else { throw .changed(entry.name) }
        let mark = String(entry.mark.dropFirst(versionMark.count + id.count + 1))
        return (version.folder, FileEntry(name: entry.name, mark: mark, modified: entry.modified))
    }

    /// Marks versions as resolved if everything in them has become part of the notebook. One with a file that couldn't be
    /// read stays, and so does one that has arrived in the meantime.
    private static func resolve(_ settled: [String: Set<String>], of url: URL) throws {
        for version in NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? [] {
            guard let names = settled[id(of: version)] else { continue }
            let documents = try PackageFolder(version.url).list().map(\.name).filter { name in
                switch FileName(name) {
                case .asset, .unknown: false
                default: true
                }
            }
            guard names.isSuperset(of: documents) else { continue }
            version.isResolved = true
            try version.remove()
        }
    }
}
