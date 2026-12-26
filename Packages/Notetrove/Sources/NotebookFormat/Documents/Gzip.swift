import CZlib

/// Compresses and decompresses whole files in memory.
enum Gzip {
    private static let windowBits = MAX_WBITS + 16
    private static let streamSize = Int32(MemoryLayout<z_stream>.size)
    private static let chunkSize = 1 << 16
    private static let unknownSystem: UInt8 = 255

    static func isCompressed(_ bytes: [UInt8]) -> Bool {
        bytes.starts(with: [0x1F, 0x8B])
    }

    static func compress(_ bytes: [UInt8]) -> [UInt8] {
        var stream = z_stream()
        deflateInit2_(&stream, 6, Z_DEFLATED, windowBits, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, streamSize)
        defer { deflateEnd(&stream) }
        let capacity = Int(deflateBound(&stream, UInt(bytes.count)))
        var output = withInput(bytes, of: &stream) { stream in
            nextChunk(of: &stream, capacity: capacity) { deflate(&$0, Z_FINISH) }
        }
        // zlib writes the operating system here, and equal documents should give equal files everywhere.
        output[9] = unknownSystem
        return output
    }

    static func decompress(_ bytes: [UInt8], limit: Int) throws(DocumentError) -> [UInt8] {
        var stream = z_stream()
        inflateInit2_(&stream, windowBits, ZLIB_VERSION, streamSize)
        defer { inflateEnd(&stream) }
        var status = Z_OK
        let output = withInput(bytes, of: &stream) { stream in
            var output: [UInt8] = []
            while status == Z_OK, output.count <= limit {
                output += nextChunk(of: &stream, capacity: chunkSize) { stream in
                    status = inflate(&stream, Z_NO_FLUSH)
                }
            }
            return output
        }
        guard output.count <= limit else { throw .tooLarge }
        guard status == Z_STREAM_END, stream.avail_in == 0 else { throw .damagedArchive }
        return output
    }

    private static func withInput(
        _ bytes: [UInt8],
        of stream: inout z_stream,
        _ body: (inout z_stream) -> [UInt8]
    ) -> [UInt8] {
        var bytes = bytes
        return bytes.withUnsafeMutableBufferPointer { input in
            stream.next_in = input.baseAddress
            stream.avail_in = UInt32(input.count)
            return body(&stream)
        }
    }

    private static func nextChunk(
        of stream: inout z_stream,
        capacity: Int,
        step: (inout z_stream) -> Void
    ) -> [UInt8] {
        [UInt8](unsafeUninitializedCapacity: capacity) { output, count in
            stream.next_out = output.baseAddress
            stream.avail_out = UInt32(capacity)
            step(&stream)
            count = capacity - Int(stream.avail_out)
        }
    }
}
