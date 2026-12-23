import CoreGraphics
import FarscreenCore
import Foundation
import ImageIO

/// RFB encoding numbers.
enum Encoding {
    static let raw: Int32 = 0, copyRect: Int32 = 1, rre: Int32 = 2, hextile: Int32 = 5, tight: Int32 = 7, zrle: Int32 = 16
    static let cursor: Int32 = -239, desktopSize: Int32 = -223, lastRect: Int32 = -224
    static let desktopName: Int32 = -307, extendedDesktopSize: Int32 = -308, qemuExtendedKey: Int32 = -258
    static let fence: Int32 = -312, continuousUpdates: Int32 = -313
    static let extendedClipboard = Int32(bitPattern: 0xC0A1_E5CE)
    static func jpegQuality(_ level: Int) -> Int32 { -32 + Int32(level) }
    static func compressLevel(_ level: Int) -> Int32 { -256 + Int32(level) }
}

/// Reads bytes from a decompressed block.
struct ByteCursor {
    let bytes: [UInt8]
    var offset = 0

    init(_ bytes: [UInt8]) { self.bytes = bytes }

    mutating func u8() throws(SessionError) -> UInt8 {
        guard offset < bytes.count else { throw .protocolError("truncated data") }
        defer { offset += 1 }
        return bytes[offset]
    }

    mutating func take(_ n: Int) throws(SessionError) -> ArraySlice<UInt8> {
        guard offset + n <= bytes.count else { throw .protocolError("truncated data") }
        defer { offset += n }
        return bytes[offset..<(offset + n)]
    }
}

/// Pixel helpers for the framebuffer's 32-bit B,G,R,X layout.
enum Pixel {
    @inline(__always) static func bgr(_ b: UInt8, _ g: UInt8, _ r: UInt8) -> UInt32 {
        UInt32(b) | UInt32(g) << 8 | UInt32(r) << 16 | 0xFF00_0000
    }

    static func fill(_ fb: Framebuffer, _ rect: PixelRect, _ color: UInt32) {
        fb.write { pixels, row, w, h in
            let r = rect.intersection(PixelRect(x: 0, y: 0, width: w, height: h))
            guard !r.isEmpty else { return [] }
            for y in r.y..<r.maxY {
                (pixels + y * row + r.x * 4).bindMemory(to: UInt32.self, capacity: r.width).update(repeating: color, count: r.width)
            }
            return [r]
        }
    }

    /// Writes a tightly packed block of 32-bit pixels (already B,G,R,X).
    static func put(_ fb: Framebuffer, _ rect: PixelRect, _ pixels32: UnsafeBufferPointer<UInt32>) {
        guard let base = pixels32.baseAddress else { return }
        fb.blit(from: UnsafeRawPointer(base), sourceBytesPerRow: rect.width * 4, to: rect)
    }
}

/// The frame decoders. Each reads one rectangle from the socket and writes it to the framebuffer.
final class FrameDecoders {
    let zrleStream = InflateStream()
    let tightStreams = [InflateStream(), InflateStream(), InflateStream(), InflateStream()]

    func reset() {
        zrleStream.reset()
        tightStreams.forEach { $0.reset() }
    }

    // MARK: Raw

    func raw(_ s: BufferedSocket, _ fb: Framebuffer, _ rect: PixelRect) throws(SessionError) {
        let count = rect.width * rect.height
        guard count > 0 else { return }
        var pixels = [UInt32](repeating: 0, count: count)
        let result: Result<Void, SessionError> = pixels.withUnsafeMutableBytes { raw in
            do throws(SessionError) {
                try s.read(into: raw.baseAddress!, count: count * 4)
                return .success(())
            } catch {
                return .failure(error)
            }
        }
        try result.get()
        // The fourth byte is unused padding; the renderer and screenshots ignore it, so no per-pixel pass.
        pixels.withUnsafeBufferPointer { Pixel.put(fb, rect, $0) }
    }

    // MARK: CopyRect

    func copyRect(_ s: BufferedSocket, _ fb: Framebuffer, _ rect: PixelRect) throws(SessionError) {
        let sx = Int(try s.readU16()), sy = Int(try s.readU16())
        fb.write { pixels, row, w, h in
            let bounds = PixelRect(x: 0, y: 0, width: w, height: h)
            guard rect.intersection(bounds) == rect,
                  PixelRect(x: sx, y: sy, width: rect.width, height: rect.height).intersection(bounds).area == rect.area else { return [] }
            let rows = Array(0..<rect.height)
            // Copy in the order that never reads a row already overwritten.
            for line in (sy < rect.y ? rows.reversed() : rows) {
                memmove(pixels + (rect.y + line) * row + rect.x * 4, pixels + (sy + line) * row + sx * 4, rect.width * 4)
            }
            return [rect]
        }
    }

    // MARK: RRE

    func rre(_ s: BufferedSocket, _ fb: Framebuffer, _ rect: PixelRect) throws(SessionError) {
        let count = Int(try s.readU32())
        Pixel.fill(fb, rect, try readPixel(s))
        for _ in 0..<count {
            let color = try readPixel(s)
            let x = Int(try s.readU16()), y = Int(try s.readU16()), w = Int(try s.readU16()), h = Int(try s.readU16())
            Pixel.fill(fb, PixelRect(x: rect.x + x, y: rect.y + y, width: w, height: h).intersection(rect), color)
        }
    }

    private func readPixel(_ s: BufferedSocket) throws(SessionError) -> UInt32 {
        let b = try s.readBytes(4)
        return Pixel.bgr(b[0], b[1], b[2])
    }

    // MARK: Hextile

    private var hextileBackground: UInt32 = 0xFF00_0000
    private var hextileForeground: UInt32 = 0xFFFF_FFFF

    func hextile(_ s: BufferedSocket, _ fb: Framebuffer, _ rect: PixelRect) throws(SessionError) {
        var tile = [UInt32](repeating: 0, count: 256)
        var ty = rect.y
        while ty < rect.maxY {
            let th = min(16, rect.maxY - ty)
            var tx = rect.x
            while tx < rect.maxX {
                let tw = min(16, rect.maxX - tx)
                let tileRect = PixelRect(x: tx, y: ty, width: tw, height: th)
                let mask = try s.readU8()
                if mask & 1 != 0 {
                    try raw(s, fb, tileRect)
                } else {
                    if mask & 2 != 0 { hextileBackground = try readPixel(s) }
                    if mask & 4 != 0 { hextileForeground = try readPixel(s) }
                    for i in 0..<(tw * th) { tile[i] = hextileBackground }
                    if mask & 8 != 0 {
                        let n = Int(try s.readU8())
                        let coloured = mask & 16 != 0
                        for _ in 0..<n {
                            let color = coloured ? try readPixel(s) : hextileForeground
                            let xy = try s.readU8(), wh = try s.readU8()
                            let x = Int(xy >> 4), y = Int(xy & 15), w = Int(wh >> 4) + 1, h = Int(wh & 15) + 1
                            for yy in y..<min(y + h, th) {
                                for xx in x..<min(x + w, tw) { tile[yy * tw + xx] = color }
                            }
                        }
                    }
                    tile.withUnsafeBufferPointer { Pixel.put(fb, tileRect, UnsafeBufferPointer(rebasing: $0[0..<(tw * th)])) }
                }
                tx += 16
            }
            ty += 16
        }
    }

    // MARK: ZRLE

    func zrle(_ s: BufferedSocket, _ fb: Framebuffer, _ rect: PixelRect) throws(SessionError) {
        let length = Int(try s.readU32())
        let compressed = try s.readBytes(length)
        let data = try zrleStream.inflate(compressed)
        var c = ByteCursor(data)
        var tile = [UInt32](repeating: 0, count: 64 * 64)
        var ty = rect.y
        while ty < rect.maxY {
            let th = min(64, rect.maxY - ty)
            var tx = rect.x
            while tx < rect.maxX {
                let tw = min(64, rect.maxX - tx)
                let n = tw * th
                let sub = Int(try c.u8())
                func cpixel() throws(SessionError) -> UInt32 {
                    let p = try c.take(3)
                    return Pixel.bgr(p[p.startIndex], p[p.startIndex + 1], p[p.startIndex + 2])
                }
                switch sub {
                case 0:
                    for i in 0..<n { tile[i] = try cpixel() }
                case 1:
                    let color = try cpixel()
                    for i in 0..<n { tile[i] = color }
                case 2...16:
                    var palette: [UInt32] = []
                    for _ in 0..<sub { palette.append(try cpixel()) }
                    let bits = sub == 2 ? 1 : (sub <= 4 ? 2 : 4)
                    let rowBytes = (tw * bits + 7) / 8
                    for y in 0..<th {
                        let row = try c.take(rowBytes)
                        for x in 0..<tw {
                            let bitPos = x * bits
                            let byte = row[row.startIndex + bitPos / 8]
                            let shift = 8 - bits - (bitPos % 8)
                            let index = Int((byte >> UInt8(shift)) & UInt8((1 << bits) - 1))
                            tile[y * tw + x] = palette[min(index, palette.count - 1)]
                        }
                    }
                case 128:
                    var i = 0
                    while i < n {
                        let color = try cpixel()
                        var run = 1
                        var b: UInt8
                        repeat {
                            b = try c.u8()
                            run += Int(b)
                        } while b == 255
                        for _ in 0..<run where i < n {
                            tile[i] = color
                            i += 1
                        }
                    }
                case 130...255:
                    var palette: [UInt32] = []
                    for _ in 0..<(sub - 128) { palette.append(try cpixel()) }
                    var i = 0
                    while i < n {
                        let v = try c.u8()
                        let color = palette[min(Int(v & 0x7F), palette.count - 1)]
                        var run = 1
                        if v & 0x80 != 0 {
                            var b: UInt8
                            repeat {
                                b = try c.u8()
                                run += Int(b)
                            } while b == 255
                        }
                        for _ in 0..<run where i < n {
                            tile[i] = color
                            i += 1
                        }
                    }
                default:
                    throw .protocolError("ZRLE subencoding \(sub)")
                }
                tile.withUnsafeBufferPointer {
                    Pixel.put(fb, PixelRect(x: tx, y: ty, width: tw, height: th), UnsafeBufferPointer(rebasing: $0[0..<n]))
                }
                tx += 64
            }
            ty += 64
        }
    }

    // MARK: Tight

    private func compactLength(_ s: BufferedSocket) throws(SessionError) -> Int {
        var b = try s.readU8()
        var length = Int(b & 0x7F)
        if b & 0x80 != 0 {
            b = try s.readU8()
            length |= Int(b & 0x7F) << 7
            if b & 0x80 != 0 {
                b = try s.readU8()
                length |= Int(b) << 14
            }
        }
        return length
    }

    private func tightPixel(_ s: BufferedSocket) throws(SessionError) -> UInt32 {
        let p = try s.readBytes(3)
        return Pixel.bgr(p[2], p[1], p[0])
    }

    func tight(_ s: BufferedSocket, _ fb: Framebuffer, _ rect: PixelRect) throws(SessionError) {
        let control = try s.readU8()
        for i in 0..<4 where control & (1 << UInt8(i)) != 0 { tightStreams[i].reset() }
        let kind = control >> 4
        if kind == 0x08 {
            Pixel.fill(fb, rect, try tightPixel(s))
            return
        }
        if kind == 0x09 {
            let length = try compactLength(s)
            let jpeg = try s.readBytes(length)
            try drawJPEG(jpeg, fb, rect)
            return
        }
        guard kind & 0x08 == 0 else { throw .protocolError("Tight compression \(kind)") }
        let streamID = Int(kind & 0x03)
        var filter: UInt8 = 0
        if kind & 0x04 != 0 { filter = try s.readU8() }

        var palette: [UInt32] = []
        var bitsPerPixel = 24
        switch filter {
        case 0, 2:
            bitsPerPixel = 24
        case 1:
            let count = Int(try s.readU8()) + 1
            for _ in 0..<count { palette.append(try tightPixel(s)) }
            bitsPerPixel = count == 2 ? 1 : 8
        default:
            throw .protocolError("Tight filter \(filter)")
        }
        let rowBytes = bitsPerPixel == 24 ? rect.width * 3 : (bitsPerPixel == 1 ? (rect.width + 7) / 8 : rect.width)
        let size = rowBytes * rect.height
        let data: [UInt8]
        if size < 12 {
            data = try s.readBytes(size)
        } else {
            let length = try compactLength(s)
            data = try tightStreams[streamID].inflate(try s.readBytes(length), expected: size)
        }
        let n = rect.width * rect.height
        var out = [UInt32](repeating: 0, count: n)
        switch (filter, bitsPerPixel) {
        case (0, _):
            for i in 0..<n { out[i] = Pixel.bgr(data[i * 3 + 2], data[i * 3 + 1], data[i * 3]) }
        case (2, _):
            // Gradient filter: each component is predicted from the left, above and above-left neighbours.
            var prevRow = [Int](repeating: 0, count: rect.width * 3)
            var thisRow = [Int](repeating: 0, count: rect.width * 3)
            for y in 0..<rect.height {
                for x in 0..<rect.width {
                    for c in 0..<3 {
                        let left = x > 0 ? thisRow[(x - 1) * 3 + c] : 0
                        let up = prevRow[x * 3 + c]
                        let upLeft = x > 0 ? prevRow[(x - 1) * 3 + c] : 0
                        let predicted = max(0, min(255, left + up - upLeft))
                        thisRow[x * 3 + c] = (Int(data[(y * rect.width + x) * 3 + c]) + predicted) & 0xFF
                    }
                    out[y * rect.width + x] = Pixel.bgr(UInt8(thisRow[x * 3 + 2]), UInt8(thisRow[x * 3 + 1]), UInt8(thisRow[x * 3]))
                }
                swap(&prevRow, &thisRow)
            }
        case (1, 1):
            for y in 0..<rect.height {
                for x in 0..<rect.width {
                    let bit = (data[y * rowBytes + x / 8] >> UInt8(7 - x % 8)) & 1
                    out[y * rect.width + x] = palette[Int(bit)]
                }
            }
        default:
            for i in 0..<n { out[i] = palette[min(Int(data[i]), palette.count - 1)] }
        }
        out.withUnsafeBufferPointer { Pixel.put(fb, rect, $0) }
    }

    private func drawJPEG(_ jpeg: [UInt8], _ fb: Framebuffer, _ rect: PixelRect) throws(SessionError) {
        guard let source = CGImageSourceCreateWithData(Data(jpeg) as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw .protocolError("JPEG") }
        let w = rect.width, h = rect.height
        var out = [UInt32](repeating: 0, count: w * h)
        let drawn: Bool = out.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            else { return false }
            ctx.interpolationQuality = .none
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { throw .protocolError("JPEG") }
        out.withUnsafeBufferPointer { Pixel.put(fb, rect, $0) }
    }
}
