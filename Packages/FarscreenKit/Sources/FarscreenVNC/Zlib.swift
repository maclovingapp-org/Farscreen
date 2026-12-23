import FarscreenCore
import Foundation
import zlib

/// A persistent zlib inflate stream (ZRLE and Tight keep their dictionaries across rectangles).
final class InflateStream {
    private var stream = z_stream()
    private var initialized = false

    init() {}

    deinit {
        if initialized { inflateEnd(&stream) }
    }

    func reset() {
        if initialized { inflateEnd(&stream) }
        initialized = false
    }

    private func ensure() throws(SessionError) {
        guard !initialized else { return }
        stream = z_stream()
        let rc = inflateInit_(&stream, zlibVersion(), Int32(MemoryLayout<z_stream>.size))
        guard rc == Z_OK else { throw .protocolError("zlib") }
        initialized = true
    }

    /// Inflates `input`. With `expected`, exactly that many bytes are produced.
    func inflate(_ input: [UInt8], expected: Int? = nil) throws(SessionError) -> [UInt8] {
        try ensure()
        var output = [UInt8](repeating: 0, count: expected ?? max(input.count * 4, 4096))
        var produced = 0
        var mutableInput = input
        let result: Int32 = mutableInput.withUnsafeMutableBufferPointer { inBuf in
            stream.next_in = inBuf.baseAddress
            stream.avail_in = uInt(inBuf.count)
            while true {
                if produced == output.count {
                    if expected != nil { return Z_OK }
                    output += [UInt8](repeating: 0, count: output.count)
                }
                let rc: Int32 = output.withUnsafeMutableBufferPointer { outBuf in
                    stream.next_out = outBuf.baseAddress! + produced
                    stream.avail_out = uInt(outBuf.count - produced)
                    let rc = zlib.inflate(&stream, Z_SYNC_FLUSH)
                    produced = outBuf.count - Int(stream.avail_out)
                    return rc
                }
                if rc == Z_BUF_ERROR || (rc == Z_OK && stream.avail_in == 0 && stream.avail_out > 0) { return Z_OK }
                if rc == Z_STREAM_END { return Z_OK }
                if rc != Z_OK { return rc }
            }
        }
        guard result == Z_OK else { throw .protocolError("compressed data") }
        if let expected, produced < expected { throw .protocolError("short compressed data") }
        return Array(output.prefix(produced))
    }

    /// One self-contained zlib stream (extended clipboard).
    static func inflateWhole(_ input: [UInt8]) -> [UInt8]? {
        let s = InflateStream()
        return try? s.inflate(input)
    }

    static func deflateWhole(_ input: [UInt8]) -> [UInt8] {
        var size = compressBound(uLong(input.count))
        var out = [UInt8](repeating: 0, count: Int(size))
        _ = compress2(&out, &size, input, uLong(input.count), Z_DEFAULT_COMPRESSION)
        return Array(out.prefix(Int(size)))
    }
}
