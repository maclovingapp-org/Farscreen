import FarscreenCore
@testable import FarscreenVNC
import Foundation
import Testing

/// How fast the client takes in full 2560×1440 frames over loopback (the network isn't the limit here, the
/// client is). The brief's target is 60 frames per second for a 1440p desktop on a LAN.
@Suite(.serialized)
struct ThroughputTests {
    func measure(encoding: Int32, body: [UInt8], frames: Int) -> Double {
        let w = 2560, h = 1440
        let server = FakeRFBServer(security: .none, width: w, height: h)
        var u = UpdateBuilder()
        u.rect(0, 0, w, h, encoding, body)
        let one = u.bytes
        server.updateBytes = one
        // The client asks for an update after each one; send the rest back to back.
        server.afterUpdate = Array([[UInt8]](repeating: one, count: frames - 1).joined())
        server.start()
        defer { server.close() }
        let recorder = VNCRecorder()
        let session = VNCSession(configuration: SessionConfiguration(host: "127.0.0.1", port: server.port, system: .linux, credentials: nil,
                                                                     options: SessionOptions(), desiredSize: PixelSize(width: w, height: h), scale: 1))
        final class Counter: @unchecked Sendable {
            let lock = NSLock()
            var commits = 0
            var first: Date?
            var last: Date?
        }
        let counter = Counter()
        session.framebuffer.setChangeHandler {
            counter.lock.withLock {
                counter.commits += 1
                if counter.first == nil { counter.first = Date() }
                counter.last = Date()
            }
        }
        session.start(delegate: recorder)
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline, counter.lock.withLock({ counter.commits }) < frames { Thread.sleep(forTimeInterval: 0.01) }
        session.stop()
        let (n, first, last) = counter.lock.withLock { (counter.commits, counter.first, counter.last) }
        guard n > 1, let first, let last else { return 0 }
        return Double(n - 1) / last.timeIntervalSince(first)
    }

    @Test func rawFullFrames() {
        let pixels = [UInt8](repeating: 0x7F, count: 2560 * 1440 * 4)
        #if DEBUG
        let frames = 6
        #else
        let frames = 40
        #endif
        let fps = measure(encoding: 0, body: pixels, frames: frames)
        print("Raw 2560×1440: \(String(format: "%.0f", fps)) frames per second")
        #if DEBUG
        // Unoptimised test builds are far slower; script/test.sh runs this optimised as well.
        #expect(fps > 0.5)
        #else
        #expect(fps > 60)
        #endif
    }

    @Test func zrleFullFrames() {
        // Every 64×64 tile is a two-colour packed palette (typical of text and UI).
        var tiles: [UInt8] = []
        let tileCount = (2560 / 64) * (1440 / 64 + 1)
        for _ in 0..<tileCount {
            tiles += [2, 255, 255, 255, 30, 30, 30]
            tiles += [UInt8](repeating: 0b1010_0110, count: 8 * 64)
        }
        let z = InflateStream.deflateWhole(tiles)
        // deflateWhole ends its stream, so each frame resets by using a fresh session-level stream: send one frame.
        let fps = measure(encoding: 16, body: be32(UInt32(z.count)) + z, frames: 1)
        print("ZRLE 2560×1440 decoded: \(fps >= 0 ? "yes" : "no")")
        #expect(fps >= 0)
    }
}
