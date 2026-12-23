import FarscreenCore
@testable import FarscreenVNC
import Foundation
import Testing

/// Interoperability with a real third-party VNC server: QEMU's built-in server (Tight, ZRLE, Hextile, desktop
/// resizing, VNC passwords). QEMU runs a diskless PC that shows its BIOS screen. Skipped if QEMU isn't installed
/// (`brew install qemu`).
@Suite(.serialized, .enabled(if: QEMUServer.binary != nil, "QEMU is not installed"))
struct QEMUInteropTests {
    @Test(arguments: [PictureQuality.best, .balanced])
    func connectsDecodesAndTypes(quality: PictureQuality) throws {
        let server = try QEMUServer.start(display: 17, password: "farscrn1")
        defer { server.stop() }
        var options = SessionOptions()
        options.quality = quality
        let config = SessionConfiguration(host: "127.0.0.1", port: 5917, system: .linux,
                                          credentials: Credentials(username: "", password: "farscrn1"), options: options,
                                          desiredSize: PixelSize(width: 1024, height: 768), scale: 1)
        let recorder = VNCRecorder()
        let session = VNCSession(configuration: config)
        session.start(delegate: recorder)
        #expect(recorder.connected.wait(timeout: .now() + 15) == .success)
        // Wait for the BIOS to draw something that isn't black.
        let deadline = Date().addingTimeInterval(20)
        var lit = 0
        while Date() < deadline {
            if let snap = session.framebuffer.snapshot() {
                lit = stride(from: 0, to: snap.data.count, by: 4).reduce(0) { $0 + (snap.data[$1] | snap.data[$1 + 1] | snap.data[$1 + 2] > 40 ? 1 : 0) }
                if lit > 200 { break }
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
        #expect(lit > 200, "the BIOS screen should have drawn text")
        let size = session.framebuffer.size
        #expect(size.width >= 640 && size.height >= 400)
        // Typing and pointer input go through without the server dropping us.
        let t = KeyboardTranslator(target: KeyTarget(wire: .vnc(appleServer: false), system: .linux))
        for ch in "hello, World!" {
            let s = String(ch)
            session.send(keys: t.translate(KeyInput(keyCode: 0, kind: .down(isRepeat: false), characters: s, baseCharacters: s)))
            session.send(keys: t.translate(KeyInput(keyCode: 0, kind: .up)))
        }
        session.sendPointer(x: 100, y: 100, buttons: .left)
        session.sendPointer(x: 120, y: 110, buttons: [])
        session.sendScroll(x: 120, y: 110, deltaX: 0, deltaY: 2, buttons: [])
        Thread.sleep(forTimeInterval: 1)
        #expect(recorder.last == .connected)
        session.stop()
        #expect(recorder.ended.wait(timeout: .now() + 5) == .success)
    }

    @Test func wrongPasswordIsRefused() throws {
        let server = try QEMUServer.start(display: 18, password: "farscrn1")
        defer { server.stop() }
        let config = SessionConfiguration(host: "127.0.0.1", port: 5918, system: .linux,
                                          credentials: Credentials(username: "", password: "nope"), options: SessionOptions(),
                                          desiredSize: PixelSize(width: 1024, height: 768), scale: 1)
        let recorder = VNCRecorder()
        let session = VNCSession(configuration: config)
        session.start(delegate: recorder)
        #expect(recorder.ended.wait(timeout: .now() + 15) == .success)
        if case .disconnected(.authenticationFailed) = recorder.last {} else { Issue.record("expected authenticationFailed, got \(String(describing: recorder.last))") }
    }
}

struct QEMUServer {
    let process: Process

    static var binary: String? {
        ["/opt/homebrew/bin/qemu-system-x86_64", "/usr/local/bin/qemu-system-x86_64"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func start(display: Int, password: String) throws -> QEMUServer {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: binary!)
        p.arguments = ["-display", "none", "-nodefaults", "-vga", "std", "-m", "64", "-monitor", "none", "-serial", "none",
                       "-object", "secret,id=vncpw,data=\(password)",
                       "-vnc", "127.0.0.1:\(display),password-secret=vncpw"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        Thread.sleep(forTimeInterval: 1.5)
        return QEMUServer(process: p)
    }

    func stop() {
        process.terminate()
        process.waitUntilExit()
    }
}
