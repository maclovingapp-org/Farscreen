import AppKit
import CoreGraphics
import FarscreenCore
import ImageIO
import UniformTypeIdentifiers

/// The last-seen screenshot of each computer: a small JPEG in Application Support. Can be turned off and
/// cleared in Settings › Privacy.
final class ScreenshotStore: @unchecked Sendable {
    let directory: URL
    private let cache = NSCache<NSString, NSImage>()
    private let queue = DispatchQueue(label: "com.macloving.farscreen.screenshots", qos: .utility)

    init(directory: URL) {
        self.directory = directory
    }

    func url(for id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).jpg") }

    func image(for id: UUID, revision: Int) -> NSImage? {
        let key = "\(id.uuidString)-\(revision)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let image = NSImage(contentsOf: url(for: id)) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    /// Saves a BGRA snapshot (scaled down to at most 960 pixels wide) and calls `done` on the main queue.
    func save(_ pixels: Data, size: PixelSize, for id: UUID, done: @escaping @Sendable () -> Void) {
        let url = url(for: id)
        let directory = self.directory
        queue.async {
            guard let image = Self.makeImage(pixels, size: size) else { return }
            let scale = min(1, 960 / CGFloat(size.width))
            let w = max(1, Int(CGFloat(size.width) * scale)), h = max(1, Int(CGFloat(size.height) * scale))
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let small = ctx.makeImage() else { return }
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let temp = directory.appendingPathComponent(".\(UUID().uuidString).jpg")
            guard let dest = CGImageDestinationCreateWithURL(temp as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(dest, small, [kCGImageDestinationLossyCompressionQuality: 0.72] as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { return }
            _ = try? FileManager.default.replaceItemAt(url, withItemAt: temp)
            if !FileManager.default.fileExists(atPath: url.path) { try? FileManager.default.moveItem(at: temp, to: url) }
            DispatchQueue.main.async(execute: done)
        }
    }

    static func makeImage(_ pixels: Data, size: PixelSize) -> CGImage? {
        guard let provider = CGDataProvider(data: pixels as CFData) else { return nil }
        return CGImage(width: size.width, height: size.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size.width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: url(for: id))
        cache.removeAllObjects()
    }

    func removeAll() {
        if let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            for f in files where f.pathExtension == "jpg" { try? FileManager.default.removeItem(at: f) }
        }
        cache.removeAllObjects()
    }

    var count: Int {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).filter { $0.hasSuffix(".jpg") && !$0.hasPrefix(".") }.count
    }
}
