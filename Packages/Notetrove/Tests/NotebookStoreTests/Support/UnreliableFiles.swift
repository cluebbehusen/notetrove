import Foundation
import NotebookFormat
import Synchronization
import TestSupport

@testable import NotebookStore

/// A shared notebook as a bad sync service would provide it. Every device sees its own state of the files, which changes
/// late, goes back to an old version, or loses a file for a while.
final class UnreliableCloud: Sendable {
    struct File: Hashable {
        let contents: [UInt8]
        let mark: Int
    }

    private struct State {
        var files: [String: File] = [:]
        var old: [(String, File)] = []
        var views: [Int: [String: File]] = [:]
        var random: SeededGenerator
        var nextMark = 1
        var isReliable = false
    }

    private let state: Mutex<State>

    init(seed: UInt64) {
        state = Mutex(State(random: SeededGenerator(seed: seed)))
    }

    /// From now on, every device sees the latest version of every file.
    func becomeReliable() {
        state.withLock { $0.isReliable = true }
    }

    fileprivate func files(for device: Int) -> [String: File] {
        state.withLock { state in
            guard !state.isReliable, var view = state.views[device] else {
                state.views[device] = state.files
                return state.files
            }
            for name in Set(state.files.keys).union(view.keys).sorted() {
                switch Int.random(in: 0..<10, using: &state.random) {
                case 0..<6: view[name] = state.files[name]
                case 6: view[name] = state.old.filter { $0.0 == name }.randomElement(using: &state.random)?.1
                case 7 where name != "notebook.json": view[name] = nil
                default: break
                }
            }
            state.views[device] = view
            return view
        }
    }

    /// Writes if the device has seen the latest version. A bad service also accepts some writes based on an old one,
    /// and the last one wins.
    fileprivate func write(_ contents: [UInt8]?, to name: String, replacing mark: Int?, by device: Int) -> Bool {
        state.withLock { state in
            let current = state.views[device]?[name] ?? (state.isReliable ? state.files[name] : nil)
            guard current?.mark == mark else { return false }
            if state.files[name]?.mark != mark, state.isReliable || Bool.random(using: &state.random) { return false }
            if let replaced = state.files[name] { state.old.append((name, replaced)) }
            let file = contents.map { File(contents: $0, mark: state.nextMark) }
            state.nextMark += 1
            state.files[name] = file
            state.views[device]?[name] = file
            return true
        }
    }
}

struct UnreliableFiles: NotebookFiles {
    let cloud: UnreliableCloud
    let device: Int

    func list() async throws(FileError) -> [FileEntry] {
        let files = cloud.files(for: device)
        guard !files.isEmpty else { throw .notFound("") }
        return files.map { name, file in
            FileEntry(name: name, mark: "\(file.mark)-\(file.contents.hashValue)", modified: .now)
        }
    }

    func read(_ entry: FileEntry) async throws(FileError) -> [UInt8] {
        await Task.yield()
        let mark = entry.mark
        guard let file = cloud.files(for: device)[entry.name], "\(file.mark)-\(file.contents.hashValue)" == mark else {
            throw .changed(entry.name)
        }
        return file.contents
    }

    func copy(_ entry: FileEntry, to url: URL) async throws(FileError) {
        do {
            try Data(try await read(entry)).write(to: url)
        } catch {
            throw error as? FileError ?? .failed(name: entry.name, code: EIO)
        }
    }

    func apply(_ changes: [FileChange]) async throws(FileError) {
        for change in changes {
            await Task.yield()
            switch change {
            case .write(let name, let contents, let old):
                let mark = old.flatMap { Int($0.mark.prefix { $0 != "-" }) }
                guard cloud.write(contents, to: name, replacing: mark, by: device) else { throw .changed(name) }
            case .addAsset(let name, let url):
                do {
                    _ = cloud.write([UInt8](try Data(contentsOf: url)), to: name, replacing: nil, by: device)
                } catch {
                    throw .failed(name: name, code: EIO)
                }
            case .remove(let entry):
                let mark = Int(entry.mark.prefix { $0 != "-" })
                guard cloud.write(nil, to: entry.name, replacing: mark, by: device) else { throw .changed(entry.name) }
            }
        }
    }
}
