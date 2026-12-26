import Darwin
import Foundation

/// The few operations on files that need more than Foundation offers.
enum SystemFile {
    /// Fails for symbolic links, which a notebook must not contain.
    static func mark(of url: URL, name: String) throws(FileError) -> (mark: String, modified: Date, size: Int) {
        var status = stat()
        try check(lstat(url.path, &status), name)
        guard status.st_mode & S_IFMT == S_IFREG else { throw .failed(name: name, code: EFTYPE) }
        return describe(status)
    }

    /// Reads a file and makes sure that it is, and stays, the version with this mark.
    static func read(_ url: URL, name: String, mark: String, limit: Int) throws(FileError) -> [UInt8] {
        let file = try open(url, O_RDONLY | O_NOFOLLOW, name)
        defer { close(file) }
        let size = try checkedSize(of: file, name: name, mark: mark)
        guard size <= limit else { throw .tooLarge(name) }
        var bytes = [UInt8](repeating: 0, count: size)
        var position = 0
        while position < size {
            let count = bytes.withUnsafeMutableBytes { buffer in
                Darwin.read(file, buffer.baseAddress?.advanced(by: position), size - position)
            }
            try check(count < 0 ? -1 : 0, name)
            guard count > 0 else { throw .changed(name) }
            position += count
        }
        _ = try checkedSize(of: file, name: name, mark: mark)
        return bytes
    }

    /// Writes a new file, and waits until it is on the disk if `flushes` is set. Returns its mark.
    static func write(_ bytes: [UInt8], to url: URL, name: String, flushes: Bool) throws(FileError) -> String {
        let file = try open(url, O_WRONLY | O_CREAT | O_EXCL, name)
        defer { close(file) }
        var position = 0
        while position < bytes.count {
            let count = bytes.withUnsafeBytes { buffer in
                Darwin.write(file, buffer.baseAddress?.advanced(by: position), bytes.count - position)
            }
            try check(count < 0 ? -1 : 0, name)
            position += count
        }
        // Not every volume supports this, and none has a better alternative than fsync.
        if flushes, fcntl(file, F_FULLFSYNC) != 0 {
            try check(fsync(file), name)
        }
        var status = stat()
        try check(fstat(file, &status), name)
        return describe(status).mark
    }

    static func rename(_ source: URL, to target: URL, flags: Int32, name: String) throws(FileError) {
        try check(renamex_np(source.path, target.path, UInt32(flags)), name)
    }

    static func remove(_ url: URL, name: String) throws(FileError) {
        try check(unlink(url.path), name)
    }

    static func clone(_ source: URL, to target: URL, name: String) throws(FileError) {
        try check(copyfile(source.path, target.path, nil, copyfile_flags_t(COPYFILE_CLONE)), name)
    }

    private static func open(_ url: URL, _ flags: Int32, _ name: String) throws(FileError) -> Int32 {
        let file = Darwin.open(url.path, flags | O_CLOEXEC, 0o644)
        try check(file < 0 ? -1 : 0, name)
        return file
    }

    private static func checkedSize(of file: Int32, name: String, mark: String) throws(FileError) -> Int {
        var status = stat()
        try check(fstat(file, &status), name)
        let found = describe(status)
        guard found.mark == mark else { throw .changed(name) }
        return found.size
    }

    /// The change time isn't part of the mark, because renaming a file changes it.
    private static func describe(_ status: stat) -> (mark: String, modified: Date, size: Int) {
        let time = status.st_mtimespec
        let mark = "\(status.st_ino)-\(status.st_size)-\(time.tv_sec).\(time.tv_nsec)"
        let modified = Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1e9)
        return (mark, modified, Int(status.st_size))
    }

    private static func check(_ result: Int32, _ name: String) throws(FileError) {
        guard result != 0 else { return }
        switch errno {
        case ENOENT: throw .notFound(name)
        case ENOSPC, EDQUOT: throw .diskFull
        case let code: throw .failed(name: name, code: code)
        }
    }
}
