public import Foundation

/// The files of a notebook in a folder on this device.
///
/// Its functions don't wait for anything but the disk. An actor that uses them isn't interrupted, which `NotebookFiles`
/// alone wouldn't guarantee.
public struct PackageFolder: NotebookFiles {
    static let largestDocument = 64 << 20

    public let url: URL
    /// Whether a file is on the disk before it replaces another one. Only tests that don't depend on it turn it off.
    let flushes: Bool
    /// Called before each step of a change, so that tests can stop there.
    let onStep: @Sendable (String) throws(FileError) -> Void

    public init(_ url: URL) {
        self.init(url) { _ in }
    }

    init(_ url: URL, flushes: Bool = true, onStep: @escaping @Sendable (String) throws(FileError) -> Void) {
        self.url = url
        self.flushes = flushes
        self.onStep = onStep
    }

    public func list() throws(FileError) -> [FileEntry] {
        var paths: [String] = []
        for folder in ["", "pages/", "assets/"] {
            paths += try names(in: folder).map { folder + $0 }
        }
        return try entries(named: paths)
    }

    /// The files with these names that exist. Folders and links are left out.
    func entries(named paths: [String]) throws(FileError) -> [FileEntry] {
        var entries: [FileEntry] = []
        for path in paths {
            do {
                let (mark, modified, _) = try SystemFile.mark(of: url(of: path), name: path)
                entries.append(FileEntry(name: path, mark: mark, modified: modified))
            } catch .notFound {
                continue
            } catch .failed(_, EFTYPE) {
                continue
            }
        }
        return entries
    }

    public func read(_ entry: FileEntry) throws(FileError) -> [UInt8] {
        try SystemFile.read(url(of: entry.name), name: entry.name, mark: entry.mark, limit: Self.largestDocument)
    }

    public func copy(_ entry: FileEntry, to target: URL) throws(FileError) {
        try SystemFile.clone(url(of: entry.name), to: target, name: entry.name)
    }

    public func apply(_ changes: [FileChange]) throws(FileError) {
        for change in changes {
            switch change {
            case .write(let name, let contents, let old): try write(contents, to: name, replacing: old)
            case .addAsset(let name, let source): try addAsset(name, from: source)
            case .remove(let entry): try remove(entry)
            }
        }
    }

    private func url(of name: String) -> URL {
        url.appending(path: name, directoryHint: .notDirectory)
    }

    private func names(in folder: String) throws(FileError) -> [String] {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: url.appending(path: folder).path).sorted()
        } catch CocoaError.fileReadNoSuchFile where !folder.isEmpty {
            return []
        } catch CocoaError.fileReadNoSuchFile {
            throw .notFound("")
        } catch {
            throw .failed(name: folder, code: EIO)
        }
    }

    private func write(_ contents: [UInt8], to name: String, replacing old: FileEntry?) throws(FileError) {
        let target = url(of: name)
        try createFolder(of: target, name: name)
        let temporary = temporaryURL(for: target)
        try onStep("write \(name)")
        let mark = try SystemFile.write(contents, to: temporary, name: name, flushes: flushes)
        try onStep("replace \(name)")
        guard let old else {
            try moveIntoPlace(temporary, target, name: name)
            return
        }
        do {
            try SystemFile.rename(temporary, to: target, flags: RENAME_SWAP, name: name)
        } catch {
            try SystemFile.remove(temporary, name: name)
            throw error.isNotFound ? .changed(name) : error
        }
        try onStep("check \(name)")
        guard try isFile(temporary, version: old.mark) else {
            try undoSwap(temporary, target, name: name, mark: mark)
            throw .changed(name)
        }
        try SystemFile.remove(temporary, name: name)
    }

    /// Puts back a version that nobody has read yet. If yet another one has arrived, it stays as a temporary file, which
    /// is merged when it is found later.
    private func undoSwap(_ temporary: URL, _ target: URL, name: String, mark: String) throws(FileError) {
        try SystemFile.rename(temporary, to: target, flags: RENAME_SWAP, name: name)
        if try isFile(temporary, version: mark) {
            try SystemFile.remove(temporary, name: name)
        }
    }

    /// Someone can have put anything in the place of a file, for example a link.
    private func isFile(_ url: URL, version mark: String) throws(FileError) -> Bool {
        do {
            return try SystemFile.mark(of: url, name: url.lastPathComponent).mark == mark
        } catch .failed(_, EFTYPE) {
            return false
        }
    }

    private func addAsset(_ name: String, from source: URL) throws(FileError) {
        let target = url(of: name)
        try createFolder(of: target, name: name)
        let temporary = temporaryURL(for: target)
        try onStep("write \(name)")
        try SystemFile.clone(source, to: temporary, name: name)
        do {
            try moveIntoPlace(temporary, target, name: name)
        } catch .changed {
            return
        }
    }

    private func moveIntoPlace(_ temporary: URL, _ target: URL, name: String) throws(FileError) {
        do {
            try SystemFile.rename(temporary, to: target, flags: RENAME_EXCL, name: name)
        } catch {
            try SystemFile.remove(temporary, name: name)
            guard case .failed(_, EEXIST) = error else { throw error }
            throw .changed(name)
        }
    }

    /// Moves the file away before looking at it, since it could be replaced between a look and its removal.
    private func remove(_ entry: FileEntry) throws(FileError) {
        let target = url(of: entry.name)
        let temporary = temporaryURL(for: target)
        try onStep("remove \(entry.name)")
        do {
            try SystemFile.rename(target, to: temporary, flags: RENAME_EXCL, name: entry.name)
        } catch .notFound {
            return
        }
        try onStep("check \(entry.name)")
        guard try isFile(temporary, version: entry.mark) else {
            // If this fails because another version has arrived, the temporary file stays and is merged later.
            try SystemFile.rename(temporary, to: target, flags: RENAME_EXCL, name: entry.name)
            throw .changed(entry.name)
        }
        try SystemFile.remove(temporary, name: entry.name)
    }

    /// The folder of the notebook has to exist. If someone has just moved it, there would be two of them otherwise.
    private func createFolder(of target: URL, name: String) throws(FileError) {
        let folder = target.deletingLastPathComponent()
        guard !FileManager.default.fileExists(atPath: folder.path) else { return }
        guard FileManager.default.fileExists(atPath: url.path) else { throw .changed(name) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch CocoaError.fileWriteOutOfSpace {
            throw .diskFull
        } catch {
            throw .failed(name: name, code: EIO)
        }
    }

    private func temporaryURL(for target: URL) -> URL {
        let digits = String(UInt32.random(in: .min ... .max), radix: 16)
        let suffix = String(repeating: "0", count: 8 - digits.count) + digits
        let name = target.lastPathComponent
        let hidden = name.hasPrefix(".") ? name : "." + name
        return target.deletingLastPathComponent().appending(path: "\(hidden).\(suffix).tmp")
    }
}

extension FileError {
    var isNotFound: Bool {
        if case .notFound = self { true } else { false }
    }
}
