import Foundation
import NotebookFormat
import TestSupport
import Testing

@testable import NotebookStore

private let first = PageID.numbered(1)
private let second = PageID.numbered(2)
private let left = stroke(10, x: 100, y: 100)
private let right = stroke(11, x: 300, y: 100)
private let overlapping = stroke(12, x: 105, y: 105)
private let time = "2026-12-26T12:00:00Z"

@Suite struct InterruptionTests {
    /// Stops an exchange before each of its steps, on either side, and starts the app again.
    @Test(arguments: [true, false])
    func stoppingAnExchangeAnywhereLosesNothing(inPrivateCopy: Bool) async throws {
        var stops = 0
        while try await !finishes(stoppingAt: stops, inPrivateCopy: inPrivateCopy) {
            stops += 1
        }
        #expect(stops > 6)
    }

    private func finishes(stoppingAt stop: Int, inPrivateCopy: Bool) async throws -> Bool {
        let test = try TestFolder()
        var theirs = notebook(1, 2, 3)
        let prepared = try test.privateCopy(of: theirs)
        theirs.write(overlapping, on: first, by: "b")
        theirs.write(right, on: second, by: "b")
        let shared = try test.putNotebook(theirs)
        try await prepared.edit { notebook in
            notebook.write(left, on: first, by: "a")
            notebook.write(stroke(13, x: 10, y: 500), on: second, by: "a")
            notebook.deletePage(.numbered(3), by: "a", at: time)
        }

        let steps = Counter()
        func stopping(_ folder: PackageFolder) -> PackageFolder {
            PackageFolder(folder.url) { step throws(FileError) in
                if steps.next() == stop { throw .failed(name: step, code: EINTR) }
            }
        }
        let folder = test.url.appending(path: "private")
        let own = PackageFolder(folder.appending(path: "notebook"))
        let copy = try PrivateCopy(at: folder, files: inPrivateCopy ? stopping(own) : own)
        var isFinished = true
        do {
            _ = try await copy.exchange(with: inPrivateCopy ? shared : stopping(shared))
        } catch {
            isFinished = false
        }

        let expected: Set<StrokeID> = Set([10, 11, 12, 13].map { StrokeID(value: $0) })
        #expect(try own.notebook().merged(with: shared.notebook()).0.strokeIDs == expected, "stopped at \(stop)")
        let again = try PrivateCopy(at: folder)
        _ = try await again.exchange(with: shared)
        #expect(try shared.notebook().strokeIDs == expected, "stopped at \(stop)")
        #expect(try shared.notebook().pageList.pages.contains(.numbered(3)) == false)
        #expect(try await again.notebook == shared.notebook())
        return isFinished
    }
}

@Suite struct UnreliableCloudTests {
    /// Three devices edit while the service delays, reverts, and drops files. Once it works again, all have everything.
    @Test(arguments: 0..<8 as Range<UInt64>)
    func nothingIsLost(seed: UInt64) async throws {
        let test = try TestFolder()
        let cloud = UnreliableCloud(seed: seed)
        let start = try test.putNotebook(notebook(1, 2, 3))
        let changes = try start.list().map {
            FileChange.write(name: $0.name, contents: try start.read($0), replacing: nil)
        }
        try await UnreliableFiles(cloud: cloud, device: 0).apply(changes)
        let copies = try (0..<3).map { try test.privateCopy(of: notebook(1, 2, 3), "device \($0)", flushes: false) }

        var random = SeededGenerator(seed: seed + 1000)
        var number = 1
        for _ in 0..<40 {
            let device = Int.random(in: 0..<3, using: &random)
            if Bool.random(using: &random) {
                let id = PageID.numbered(Int.random(in: 1...3, using: &random))
                let new = stroke(
                    number,
                    x: Int.random(in: 0..<12, using: &random) * 40,
                    y: Int.random(in: 0..<16, using: &random) * 40
                )
                number += 1
                try await copies[device].edit { $0.write(new, on: id, by: DeviceID(value: UInt32(device + 1))) }
            } else {
                do {
                    _ = try await copies[device].exchange(with: UnreliableFiles(cloud: cloud, device: device))
                } catch StoreError.keepsChanging, StoreError.sharedNotebookIsGone,
                    StoreError.file(.notDownloaded("notebook.json"))
                {
                    continue
                }
            }
        }
        cloud.becomeReliable()
        for _ in 0..<4 {
            for (device, copy) in copies.enumerated() {
                _ = try await copy.exchange(with: UnreliableFiles(cloud: cloud, device: device))
            }
        }
        let expected = try await copies[0].notebook
        #expect(expected.strokeIDs == Set((1..<number).map { StrokeID(value: UInt32($0)) }))
        #expect(try await UnreliableFiles(cloud: cloud, device: 0).strokeIDs == expected.strokeIDs)
        for copy in copies {
            #expect(try await copy.notebook == expected)
            #expect(await !copy.hasUnsentChanges)
        }
    }
}
