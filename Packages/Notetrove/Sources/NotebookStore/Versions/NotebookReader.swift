import Foundation
import NotebookFormat

/// Finds out which versions of which documents the files of a notebook contain.
///
/// Files that it has seen before aren't read again, so looking at a large notebook a second time is quick.
struct NotebookReader: Sendable {
    /// Younger temporary files may belong to a save that is still going on.
    static let leftoverAge: TimeInterval = 3600
    /// How many files are in memory at the same time.
    private static let batchSize = 64

    /// How old a temporary file has to be. Nobody else saves into a private copy, so there it can be read at once.
    private let leftoverAge: TimeInterval
    private var known: [FileEntry: Document] = [:]

    init(leftoverAge: TimeInterval = Self.leftoverAge) {
        self.leftoverAge = leftoverAge
    }

    /// Reads a folder without giving anyone else a chance to run in between.
    ///
    /// With `pages`, only the page list and the files named after these pages are read.
    mutating func readFolder(
        _ folder: PackageFolder,
        pages: Set<PageID>? = nil,
        now: Date = Date()
    ) throws(FileError) -> NotebookVersions {
        let entries: [FileEntry]
        if let pages {
            let files = pages.flatMap { page in
                [true, false].map { FileName.path(of: page, isCompressed: $0) }
            }
            entries = try folder.entries(named: ["notebook.json"] + files)
        } else {
            entries = try folder.list()
        }
        for entry in unread(entries, now: now) {
            known[entry] = Document(entry, in: folder)
        }
        return versions(of: entries, now: now)
    }

    mutating func read(_ files: any NotebookFiles, now: Date = Date()) async throws(FileError) -> NotebookVersions {
        let entries = try await files.list()
        var waiting = unread(entries, now: now)[...]
        while !waiting.isEmpty {
            let batch = Array(waiting.prefix(Self.batchSize))
            waiting = waiting.dropFirst(batch.count)
            let contents = await files.read(batch)
            await withTaskGroup(of: (FileEntry, Document).self) { group in
                for (entry, bytes) in zip(batch, contents) {
                    group.addTask { (entry, Document(bytes, name: entry.name)) }
                }
                for await (entry, document) in group {
                    known[entry] = document
                }
            }
        }
        return versions(of: entries, now: now)
    }

    static func page(_ version: PageVersion, from files: any NotebookFiles) async throws(FileError) -> Page {
        do {
            return try DocumentFile.readPage(try await files.read(version.entry))
        } catch let error as FileError {
            throw error
        } catch {
            throw .changed(version.entry.name)
        }
    }

    /// Returns the files that have to be read, and forgets older versions of them.
    private mutating func unread(_ entries: [FileEntry], now: Date) -> [FileEntry] {
        let current = Set(entries)
        let names = Set(entries.map(\.name))
        known = known.filter { entry, document in
            (current.contains(entry) || !names.contains(entry.name)) && !document.hasFailed
        }
        return entries.filter { known[$0] == nil && FileName($0.name).isDocument && isDue($0, now: now) }
    }

    private func isDue(_ entry: FileEntry, now: Date) -> Bool {
        !FileName(entry.name).isLeftover || now.timeIntervalSince(entry.modified) > leftoverAge
    }

    private func versions(of entries: [FileEntry], now: Date) -> NotebookVersions {
        var collector = VersionCollector()
        let documents = entries.compactMap { entry in known[entry].map { (entry, $0) } }
        for (entry, document) in documents where FileName(entry.name).isPageList {
            collector.addPageList(document, entry)
        }
        collector.finishPageLists(allEntries: entries)
        for (entry, document) in documents where !FileName(entry.name).isPageList {
            collector.addPage(document, entry)
        }
        return collector.versions
    }
}

/// What a file turned out to contain.
enum Document: Sendable {
    case pageList(PageList)
    case page(PageHeader, ContentDigest)
    case unusable(FileProblem.Reason)

    init(_ entry: FileEntry, in folder: PackageFolder) {
        do {
            self.init(try folder.read(entry), name: entry.name)
        } catch {
            self = .unusable(.failed(error))
        }
    }

    init(_ bytes: Result<[UInt8], FileError>, name: String) {
        do {
            self.init(try bytes.get(), name: name)
        } catch {
            self = .unusable(.failed(error))
        }
    }

    private init(_ bytes: [UInt8], name: String) {
        do {
            self =
                FileName(name).isPageList
                ? .pageList(try DocumentFile.readPageList(bytes))
                : .page(PageHeader(try DocumentFile.readPage(bytes)), ContentDigest(bytes))
        } catch {
            self = .unusable(.unreadable(error))
        }
    }

    /// Whether trying again could help.
    var hasFailed: Bool {
        if case .unusable(.failed) = self { true } else { false }
    }
}

private struct VersionCollector {
    var versions = NotebookVersions()
    private var pages: Set<PageID> = []

    mutating func addPageList(_ document: Document, _ entry: FileEntry) {
        switch document {
        case .pageList(let list):
            let isInPlace = FileName(entry.name) == .pageList && !entry.isConflictVersion
            let version = PageListVersion(pageList: list, entry: entry, isInPlace: isInPlace)
            versions.pageLists.insert(version, at: isInPlace ? 0 : versions.pageLists.count)
        case .unusable(let reason): addUnusable(entry, page: nil, reason)
        case .page: break
        }
    }

    /// Other notebooks' page lists are left alone. Then collects the ids that belong to this notebook.
    mutating func finishPageLists(allEntries: [FileEntry]) {
        let id = versions.pageLists.first?.pageList.id
        for version in versions.pageLists where version.pageList.id != id {
            versions.problems.append(FileProblem(name: version.entry.name, page: nil, reason: .otherNotebook))
        }
        versions.pageLists.removeAll { $0.pageList.id != id }
        pages = Set(versions.pageLists.flatMap(\.pageList.pages))
        for entry in allEntries {
            switch FileName(entry.name) {
            case .page(let id, _): pages.insert(id)
            case .asset(let asset) where entry.isConflictVersion: versions.conflictAssets[asset] = entry
            case .asset(let asset): versions.assets[asset] = entry
            default: break
            }
        }
    }

    mutating func addPage(_ document: Document, _ entry: FileEntry) {
        let name = FileName(entry.name)
        var expected: PageID?
        var isInPlace = false
        if case .page(let id, let isCompressed) = name {
            expected = id
            isInPlace = isCompressed == versions.isCompressed && !entry.isConflictVersion
        }
        switch document {
        case .page(let header, _) where expected != nil && expected != header.id:
            addUnusable(entry, page: expected, .wrongName)
        case .page(let header, _) where !pages.contains(header.id) && !name.isLeftover:
            addUnusable(entry, page: nil, .belongsToNoPage)
        case .page(let header, let digest):
            let version = PageVersion(header: header, digest: digest, entry: entry, isInPlace: isInPlace)
            let others = versions.pages[header.id] ?? []
            versions.pages[header.id] = isInPlace ? [version] + others : others + [version]
        case .unusable(let reason): addUnusable(entry, page: expected, reason)
        case .pageList: break
        }
    }

    private mutating func addUnusable(_ entry: FileEntry, page: PageID?, _ reason: FileProblem.Reason) {
        if FileName(entry.name).isLeftover, case .unreadable(let error) = reason, error.isFromAnInterruption {
            versions.garbage.append(entry)
        } else {
            versions.problems.append(FileProblem(name: entry.name, page: page, reason: reason))
        }
    }
}

extension FileName {
    fileprivate var isDocument: Bool {
        switch self {
        case .asset, .unknown: false
        default: true
        }
    }

    fileprivate var isPageList: Bool {
        switch self {
        case .pageList, .otherPageList, .leftoverPageList: true
        default: false
        }
    }

    var isLeftover: Bool {
        switch self {
        case .leftoverPage, .leftoverPageList: true
        default: false
        }
    }
}

extension DocumentError {
    /// Whether the file can be incomplete because writing it was interrupted. A complete one is never removed.
    fileprivate var isFromAnInterruption: Bool {
        switch self {
        case .empty, .damagedArchive, .invalidJSON: true
        case .tooLarge, .wrongKind, .newerVersion, .invalidField, .notWritable: false
        }
    }
}
