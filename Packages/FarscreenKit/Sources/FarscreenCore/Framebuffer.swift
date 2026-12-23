import Foundation

/// A rectangle in remote pixels.
public struct PixelRect: Hashable, Sendable, CustomStringConvertible {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxX: Int { x + width }
    public var maxY: Int { y + height }
    public var isEmpty: Bool { width <= 0 || height <= 0 }
    public var area: Int { max(0, width) * max(0, height) }
    public var description: String { "(\(x),\(y) \(width)×\(height))" }

    public func union(_ o: PixelRect) -> PixelRect {
        if isEmpty { return o }
        if o.isEmpty { return self }
        let nx = min(x, o.x), ny = min(y, o.y)
        return PixelRect(x: nx, y: ny, width: max(maxX, o.maxX) - nx, height: max(maxY, o.maxY) - ny)
    }

    public func intersection(_ o: PixelRect) -> PixelRect {
        let nx = max(x, o.x), ny = max(y, o.y)
        let w = min(maxX, o.maxX) - nx, h = min(maxY, o.maxY) - ny
        return w > 0 && h > 0 ? PixelRect(x: nx, y: ny, width: w, height: h) : PixelRect(x: 0, y: 0, width: 0, height: 0)
    }

    public func intersects(_ o: PixelRect) -> Bool { !intersection(o).isEmpty }
}

/// A size in remote pixels.
public struct PixelSize: Hashable, Sendable, CustomStringConvertible {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public var description: String { "\(width)×\(height)" }
}

/// The remote screen as BGRA pixels (8 bits per channel, alpha ignored), shared between the protocol
/// decoder that writes it and the renderer that uploads changed regions to the GPU.
///
/// Writers call `write(_:)`; the renderer calls `drain(_:)`, which hands over the changed regions since the last
/// call. Both run under one lock, held only while copying.
public final class Framebuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer: UnsafeMutableRawPointer?
    public private(set) var width = 0
    public private(set) var height = 0
    public private(set) var bytesPerRow = 0
    private var dirty: [PixelRect] = []
    /// Increases whenever the size changes, so the renderer can make a new texture.
    public private(set) var sizeGeneration = 0
    private var changeHandler: (@Sendable () -> Void)?

    public init() {}

    deinit { buffer?.deallocate() }

    public var size: PixelSize { lock.withLock { PixelSize(width: width, height: height) } }

    /// Called (on the writer's thread) after a batch of changes, so the renderer can wake up.
    public func setChangeHandler(_ handler: (@Sendable () -> Void)?) {
        lock.withLock { changeHandler = handler }
    }

    /// Resizes the framebuffer, keeping the overlapping pixels, and marks everything dirty.
    public func resize(width: Int, height: Int) {
        guard width > 0, height > 0, width <= 16384, height <= 16384 else { return }
        lock.withLock {
            guard width != self.width || height != self.height else { return }
            let newRow = width * 4
            let newBuffer = UnsafeMutableRawPointer.allocate(byteCount: newRow * height, alignment: 64)
            // Start black (opaque).
            newBuffer.initializeMemory(as: UInt32.self, repeating: 0xFF00_0000, count: width * height)
            if let old = buffer {
                let copyRows = min(height, self.height), copyBytes = min(newRow, bytesPerRow)
                for row in 0..<copyRows {
                    (newBuffer + row * newRow).copyMemory(from: old + row * bytesPerRow, byteCount: copyBytes)
                }
                old.deallocate()
            }
            buffer = newBuffer
            self.width = width
            self.height = height
            bytesPerRow = newRow
            dirty = [PixelRect(x: 0, y: 0, width: width, height: height)]
            sizeGeneration += 1
        }
    }

    /// Gives `body` the pixel memory to change. Return the regions changed; they're recorded as dirty.
    public func write(_ body: (_ pixels: UnsafeMutableRawPointer, _ bytesPerRow: Int, _ width: Int, _ height: Int) -> [PixelRect]) {
        lock.withLock {
            guard let buffer else { return }
            let changed = body(buffer, bytesPerRow, width, height)
            let bounds = PixelRect(x: 0, y: 0, width: width, height: height)
            for rect in changed {
                let r = rect.intersection(bounds)
                if !r.isEmpty { addDirty(r) }
            }
        }
    }

    /// Notifies the renderer that a batch of writes is complete.
    public func commit() {
        let handler = lock.withLock { dirty.isEmpty ? nil : changeHandler }
        handler?()
    }

    /// Copies a block of BGRA pixels into the framebuffer and marks it dirty.
    public func blit(from source: UnsafeRawPointer, sourceBytesPerRow: Int, to rect: PixelRect) {
        write { pixels, row, w, h in
            let r = rect.intersection(PixelRect(x: 0, y: 0, width: w, height: h))
            guard !r.isEmpty else { return [] }
            let dx = r.x - rect.x, dy = r.y - rect.y
            for line in 0..<r.height {
                let src = source + (dy + line) * sourceBytesPerRow + dx * 4
                let dst = pixels + (r.y + line) * row + r.x * 4
                dst.copyMemory(from: src, byteCount: r.width * 4)
            }
            return [r]
        }
    }

    /// Hands the changed regions to `body` with the pixel memory, then clears them. Returns false when nothing changed.
    @discardableResult
    public func drain(_ body: (_ pixels: UnsafeRawPointer, _ bytesPerRow: Int, _ size: PixelSize, _ generation: Int, _ dirty: [PixelRect]) -> Void) -> Bool {
        lock.withLock {
            guard let buffer, !dirty.isEmpty else { return false }
            body(UnsafeRawPointer(buffer), bytesPerRow, PixelSize(width: width, height: height), sizeGeneration, dirty)
            dirty.removeAll(keepingCapacity: true)
            return true
        }
    }

    /// Makes a copy of a region as tightly packed BGRA (for the library screenshot).
    public func snapshot(of region: PixelRect? = nil) -> (data: Data, size: PixelSize)? {
        lock.withLock {
            guard let buffer, width > 0 else { return nil }
            let r = (region ?? PixelRect(x: 0, y: 0, width: width, height: height)).intersection(PixelRect(x: 0, y: 0, width: width, height: height))
            guard !r.isEmpty else { return nil }
            var data = Data(count: r.width * r.height * 4)
            data.withUnsafeMutableBytes { out in
                for line in 0..<r.height {
                    (out.baseAddress! + line * r.width * 4).copyMemory(from: buffer + (r.y + line) * bytesPerRow + r.x * 4, byteCount: r.width * 4)
                }
            }
            return (data, PixelSize(width: r.width, height: r.height))
        }
    }

    public var hasPendingChanges: Bool { lock.withLock { !dirty.isEmpty } }

    /// Keeps the dirty list short: many small rectangles are merged into their bounding box once there are too many.
    private func addDirty(_ r: PixelRect) {
        for i in dirty.indices where dirty[i].intersects(r) || dirty[i].maxX == r.x || dirty[i].x == r.maxX {
            let merged = dirty[i].union(r)
            if merged.area <= dirty[i].area + r.area + (merged.area / 4) {
                dirty[i] = merged
                return
            }
        }
        dirty.append(r)
        if dirty.count > 64 {
            let all = dirty.reduce(PixelRect(x: 0, y: 0, width: 0, height: 0)) { $0.union($1) }
            dirty = [all]
        }
    }
}
