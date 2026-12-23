import FarscreenCore
@testable import FarscreenVNC
import Foundation
import Testing

final class VNCRecorder: RemoteSessionDelegate, @unchecked Sendable {
    let lock = NSLock()
    var states: [SessionState] = []
    var clipboard: [String] = []
    var cursor: CursorImage?
    var screens: [RemoteScreen] = []
    var capabilities = SessionCapabilities()
    var challenges = 0
    var answer: ChallengeAnswer = .cancel
    let connected = DispatchSemaphore(value: 0)
    let ended = DispatchSemaphore(value: 0)
    let gotClipboard = DispatchSemaphore(value: 0)

    func session(stateChanged state: SessionState) {
        lock.withLock { states.append(state) }
        if state == .connected { connected.signal() }
        if case .disconnected = state { ended.signal() }
    }
    func session(desktopResized size: PixelSize, screens: [RemoteScreen]) { lock.withLock { self.screens = screens } }
    func session(cursorChanged cursor: CursorImage?) { lock.withLock { self.cursor = cursor } }
    func session(clipboardText text: String) {
        lock.withLock { clipboard.append(text) }
        gotClipboard.signal()
    }
    func session(capabilitiesChanged capabilities: SessionCapabilities) { lock.withLock { self.capabilities = capabilities } }
    func sessionBell() {}
    func session(challenge: SessionChallenge) async -> ChallengeAnswer {
        lock.withLock {
            challenges += 1
            return answer
        }
    }
    var last: SessionState? { lock.withLock { states.last } }
}

@Suite(.serialized)
struct VNCSessionTests {
    func config(port: Int, credentials: Credentials?, system: RemoteSystem = .linux) -> SessionConfiguration {
        SessionConfiguration(host: "127.0.0.1", port: port, system: system, credentials: credentials, options: SessionOptions(),
                             desiredSize: PixelSize(width: 800, height: 600), scale: 1)
    }

    func pixelAt(_ fb: Framebuffer, _ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
        let snap = fb.snapshot()!
        let i = (y * snap.size.width + x) * 4
        return (snap.data[i + 2], snap.data[i + 1], snap.data[i])
    }

    func waitUntil(_ timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.02)
        }
        return condition()
    }

    @Test func decodesEveryEncodingAndTalksBack() throws {
        let server = FakeRFBServer(security: .vnc(password: "secret"))
        var u = UpdateBuilder()
        // Raw: red 8×8 at (0,0)
        u.rect(0, 0, 8, 8, 0, (0..<64).flatMap { _ in UpdateBuilder.pixel(r: 255, g: 0, b: 0) })
        // Hextile: one 16×16 tile, background green, one white subrect at (2,2) 3×3
        u.rect(8, 0, 16, 16, 5, [2 | 4 | 8] + UpdateBuilder.pixel(r: 0, g: 255, b: 0) + UpdateBuilder.pixel(r: 255, g: 255, b: 255) + [1, 0x22, 0x22])
        // ZRLE: 8×8 solid blue at (24,0)
        let zrleTile: [UInt8] = [1, 255, 0, 0] // subencoding 1 (solid), CPIXEL B,G,R
        let z = InflateStream.deflateWhole(zrleTile)
        u.rect(24, 0, 8, 8, 16, be32(UInt32(z.count)) + z)
        // Tight fill: yellow at (32,0) 8×8 (TPIXEL is R,G,B)
        u.rect(32, 0, 8, 8, 7, [0x80, 255, 255, 0])
        // Tight basic, copy filter, uncompressed (2 pixels = 6 bytes < 12): magenta then cyan at (40,0)
        u.rect(40, 0, 2, 1, 7, [0x00, 255, 0, 255, 0, 255, 255])
        // Tight basic, palette filter with 2 colours, compressed on stream 1 (with reset): 64×2 stripes
        let bits: [UInt8] = [UInt8](repeating: 0xAA, count: 8) + [UInt8](repeating: 0x55, count: 8)
        let tz = InflateStream.deflateWhole(bits)
        u.rect(0, 20, 64, 2, 7, [0x02 | 0x50, 1, 1, 0, 0, 0, 255, 255, 255] + [UInt8(tz.count)] + tz)
        // RRE: grey background with a black 2×2 at (1,1) on an 8×8 at (48,0)
        u.rect(48, 0, 8, 8, 2, be32(1) + UpdateBuilder.pixel(r: 128, g: 128, b: 128) + UpdateBuilder.pixel(r: 0, g: 0, b: 0) + be16(1) + be16(1) + be16(2) + be16(2))
        // CopyRect: copy the red block to (56,40)
        u.rect(56, 40, 8, 8, 1, be16(0) + be16(0))
        // Cursor 2×2, top-left pixel visible only
        u.rect(1, 1, 2, 2, -239, (0..<4).flatMap { _ in UpdateBuilder.pixel(r: 10, g: 20, b: 30) } + [0x80, 0x00])
        // ExtendedDesktopSize: 64×48 with two screens
        var screens: [UInt8] = [2, 0, 0, 0]
        screens += be32(1) + be16(0) + be16(0) + be16(32) + be16(48) + be32(0)
        screens += be32(2) + be16(32) + be16(0) + be16(32) + be16(48) + be32(0)
        u.rect(0, 0, 64, 48, -308, screens)
        server.updateBytes = u.bytes
        // Then a classic clipboard message from the server.
        let text = Array("Grüße\r\nfrom Linux".utf8.map { $0 }) // UTF-8 bytes, read as Latin-1 by classic clipboard
        server.afterUpdate = [3, 0, 0, 0] + be32(UInt32(Array("Hello from Linux".utf8).count)) + Array("Hello from Linux".utf8)
        _ = text
        server.start()
        defer { server.close() }

        let recorder = VNCRecorder()
        let session = VNCSession(configuration: config(port: server.port, credentials: Credentials(username: "", password: "secret")))
        session.start(delegate: recorder)
        #expect(recorder.connected.wait(timeout: .now() + 5) == .success)
        #expect(recorder.gotClipboard.wait(timeout: .now() + 5) == .success)
        #expect(recorder.clipboard == ["Hello from Linux"])
        #expect(server.authResult == true)
        #expect(waitUntil { server.lock.withLock { server.encodings.contains(16) && server.encodings.contains(7) && server.encodings.contains(-308) } })

        let fb = session.framebuffer
        #expect(waitUntil { fb.size == PixelSize(width: 64, height: 48) })
        #expect(pixelAt(fb, 3, 3) == (255, 0, 0))            // raw
        #expect(pixelAt(fb, 8, 0) == (0, 255, 0))            // hextile background
        #expect(pixelAt(fb, 11, 3) == (255, 255, 255))       // hextile subrect
        #expect(pixelAt(fb, 30, 7) == (0, 0, 255))           // ZRLE
        #expect(pixelAt(fb, 39, 7) == (255, 255, 0))         // Tight fill
        #expect(pixelAt(fb, 40, 0) == (255, 0, 255))         // Tight copy
        #expect(pixelAt(fb, 41, 0) == (0, 255, 255))
        #expect(pixelAt(fb, 0, 20) == (255, 255, 255))       // Tight palette: bit 1 = white
        #expect(pixelAt(fb, 1, 20) == (0, 0, 0))
        #expect(pixelAt(fb, 0, 21) == (0, 0, 0))
        #expect(pixelAt(fb, 48, 0) == (128, 128, 128))       // RRE
        #expect(pixelAt(fb, 49, 1) == (0, 0, 0))
        #expect(pixelAt(fb, 60, 44) == (255, 0, 0))          // CopyRect
        let cursor = recorder.lock.withLock { recorder.cursor }
        #expect(cursor?.width == 2 && cursor?.hotX == 1)
        #expect(cursor?.rgba[3] == 255 && cursor?.rgba[7] == 0)
        #expect(recorder.lock.withLock { recorder.screens.map(\.id) } == [1, 2])
        #expect(recorder.lock.withLock { recorder.capabilities.canResizeDesktop })
        #expect(recorder.lock.withLock { recorder.capabilities.desktopName } == "Test Desktop")

        // Input travels back.
        let translator = KeyboardTranslator(target: KeyTarget(wire: .vnc(appleServer: false), system: .linux))
        session.send(keys: translator.translate(KeyInput(keyCode: MacKey.a, kind: .down(isRepeat: false), characters: "a", baseCharacters: "a")))
        session.sendPointer(x: 10, y: 12, buttons: .left)
        session.sendClipboard(text: "café")
        session.requestDesktopSize(PixelSize(width: 1280, height: 800), scale: 2)
        #expect(waitUntil {
            let r = server.lock.withLock { server.received }
            return r.firstRange(of: [4, 1, 0, 0, 0, 0, 0, 0x61]) != nil
                && r.firstRange(of: [5, 1, 0, 10, 0, 12]) != nil
                && r.firstRange(of: [6, 0, 0, 0, 0, 0, 0, 4, 0x63, 0x61, 0x66, 0xE9]) != nil
                && r.firstRange(of: [251, 0, 0x05, 0x00, 0x03, 0x20, 1, 0, 0, 0, 0, 1]) != nil
        })
        session.stop()
        #expect(recorder.ended.wait(timeout: .now() + 5) == .success)
        #expect(recorder.last == .disconnected(nil))
    }

    @Test func appleScreenSharingSignIn() {
        let server = FakeRFBServer(security: .ard(user: "anna", password: "pässwörd"), version: "RFB 003.889\n")
        server.updateBytes = UpdateBuilder().bytes
        server.start()
        defer { server.close() }
        let recorder = VNCRecorder()
        let session = VNCSession(configuration: config(port: server.port, credentials: Credentials(username: "anna", password: "pässwörd"), system: .mac))
        session.start(delegate: recorder)
        #expect(recorder.connected.wait(timeout: .now() + 10) == .success)
        #expect(server.authenticatedUser == "anna")
        #expect(session.isAppleServer)
        #expect(recorder.lock.withLock { recorder.capabilities.isAppleScreenSharing })
        // Apple's server gets ZRLE first and no Tight.
        #expect(waitUntil { server.lock.withLock { server.encodings.first == 16 && !server.encodings.contains(7) } })
        session.stop()
        _ = recorder.ended.wait(timeout: .now() + 5)
    }

    @Test func wrongPasswordIsReportedWithTheServersReason() {
        let server = FakeRFBServer(security: .ard(user: "anna", password: "right"), version: "RFB 003.889\n")
        server.start()
        defer { server.close() }
        let recorder = VNCRecorder()
        let session = VNCSession(configuration: config(port: server.port, credentials: Credentials(username: "anna", password: "wrong"), system: .mac))
        session.start(delegate: recorder)
        #expect(recorder.ended.wait(timeout: .now() + 10) == .success)
        #expect(recorder.last == .disconnected(.authenticationFailed("Authentication failed")))
    }

    @Test func asksForCredentialsWhenNoneAreSaved() {
        let server = FakeRFBServer(security: .vnc(password: "pw"))
        server.updateBytes = UpdateBuilder().bytes
        server.start()
        defer { server.close() }
        let recorder = VNCRecorder()
        recorder.answer = .credentials(Credentials(username: "", password: "pw"), remember: false)
        let session = VNCSession(configuration: config(port: server.port, credentials: nil))
        session.start(delegate: recorder)
        #expect(recorder.connected.wait(timeout: .now() + 5) == .success)
        #expect(recorder.lock.withLock { recorder.challenges } == 1)
        session.stop()
        _ = recorder.ended.wait(timeout: .now() + 5)
    }

    @Test func unsupportedSecurityIsNamed() {
        let server = FakeRFBServer(security: .only(19))
        server.start()
        defer { server.close() }
        let recorder = VNCRecorder()
        let session = VNCSession(configuration: config(port: server.port, credentials: nil))
        session.start(delegate: recorder)
        #expect(recorder.ended.wait(timeout: .now() + 5) == .success)
        #expect(recorder.last == .disconnected(.unsupportedSecurity("VeNCrypt")))
    }

    @Test func refusedConnection() {
        let recorder = VNCRecorder()
        let session = VNCSession(configuration: config(port: 1, credentials: nil))
        session.start(delegate: recorder)
        #expect(recorder.ended.wait(timeout: .now() + 15) == .success)
        #expect(recorder.last == .disconnected(.connectionRefused))
    }

    @Test func extendedClipboardRoundTrip() {
        let server = FakeRFBServer(security: .none)
        // caps from the server, then a "provide" with UTF-8 text.
        let caps: [UInt8] = be32((1 << 24) | 1 | (1 << 25) | (1 << 27) | (1 << 28)) + be32(1 << 20)
        let text = Array("Grüße, 世界\r\n".utf8) + [0]
        let provideBody = InflateStream.deflateWhole(be32(UInt32(text.count)) + text)
        let provide: [UInt8] = be32((1 << 28) | 1) + provideBody
        server.updateBytes = UpdateBuilder().bytes
        server.afterUpdate = [3, 0, 0, 0] + bes32(-Int32(caps.count)) + caps + [3, 0, 0, 0] + bes32(-Int32(provide.count)) + provide
        server.start()
        defer { server.close() }
        let recorder = VNCRecorder()
        let session = VNCSession(configuration: config(port: server.port, credentials: nil))
        session.start(delegate: recorder)
        #expect(recorder.gotClipboard.wait(timeout: .now() + 5) == .success)
        #expect(recorder.clipboard == ["Grüße, 世界\n"])
        // The client answered the caps with its own caps.
        #expect(waitUntil { server.lock.withLock { server.received }.firstRange(of: [6, 0, 0, 0]) != nil })
        session.stop()
        _ = recorder.ended.wait(timeout: .now() + 5)
    }
}

/// QEMU repeats the desktop size with every full refresh; that must not start a loop of refreshes.
@Suite(.serialized)
struct RepeatedDesktopSizeTests {
    @Test func unchangedDesktopSizeDoesNotTriggerRefreshes() {
        let server = FakeRFBServer(security: .none)
        var u = UpdateBuilder()
        var screens: [UInt8] = [1, 0, 0, 0]
        screens += be32(0) + be16(0) + be16(0) + be16(64) + be16(48) + be32(0)
        u.rect(0, 0, 64, 48, -308, screens) // same size as ServerInit
        server.updateBytes = u.bytes
        server.start()
        defer { server.close() }
        let recorder = VNCRecorder()
        let session = VNCSession(configuration: SessionConfiguration(host: "127.0.0.1", port: server.port, system: .linux, credentials: nil,
                                                                     options: SessionOptions(), desiredSize: PixelSize(width: 800, height: 600), scale: 1))
        session.start(delegate: recorder)
        #expect(recorder.connected.wait(timeout: .now() + 5) == .success)
        Thread.sleep(forTimeInterval: 0.5)
        // After the update, the client asks for an incremental update (flag 1), not another full one.
        let received = server.lock.withLock { server.received }
        #expect(received.firstRange(of: [3, 1, 0, 0, 0, 0, 0, 64, 0, 48]) != nil)
        #expect(received.firstRange(of: [3, 0, 0, 0, 0, 0, 0, 64, 0, 48]) == nil)
        session.stop()
        _ = recorder.ended.wait(timeout: .now() + 5)
    }
}
