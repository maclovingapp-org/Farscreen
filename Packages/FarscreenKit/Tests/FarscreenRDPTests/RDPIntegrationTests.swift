import FarscreenCore
@testable import FarscreenRDP
import Foundation
import Testing

/// Runs FreeRDP's sample server (built by script/build-freerdp.sh, patched to offer NLA) on localhost and
/// connects to it with a real RDPSession. Skipped when the test server hasn't been built.
final class RecordingDelegate: RemoteSessionDelegate, @unchecked Sendable {
    let lock = NSLock()
    var states: [SessionState] = []
    var challenges: [SessionChallenge] = []
    var sizes: [PixelSize] = []
    var answer: @Sendable (SessionChallenge) -> ChallengeAnswer
    let finished = DispatchSemaphore(value: 0)
    let connected = DispatchSemaphore(value: 0)

    init(answer: @escaping @Sendable (SessionChallenge) -> ChallengeAnswer) { self.answer = answer }

    func session(stateChanged state: SessionState) {
        lock.withLock { states.append(state) }
        if state == .connected { connected.signal() }
        if case .disconnected = state { finished.signal() }
    }
    func session(desktopResized size: PixelSize, screens: [RemoteScreen]) { lock.withLock { sizes.append(size) } }
    func session(cursorChanged cursor: CursorImage?) {}
    func session(clipboardText text: String) {}
    func session(capabilitiesChanged capabilities: SessionCapabilities) {}
    func sessionBell() {}
    func session(challenge: SessionChallenge) async -> ChallengeAnswer {
        lock.withLock { challenges.append(challenge) }
        return answer(challenge)
    }
    var lastState: SessionState? { lock.withLock { states.last } }
}

struct TestServer {
    let process: Process
    let port: Int

    static var toolsDirectory: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../Tools/rdp-test-server").standardized
    }

    static var isAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: toolsDirectory.appendingPathComponent("sfreerdp-server").path)
    }

    static func makeCertificate(in dir: URL, name: String) throws -> (cert: URL, key: URL) {
        let cert = dir.appendingPathComponent("\(name).crt"), key = dir.appendingPathComponent("\(name).key")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        p.arguments = ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2", "-subj", "/CN=farscreen-test-\(name)",
                       "-keyout", key.path, "-out", cert.path]
        p.standardError = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        return (cert, key)
    }

    static func start(port: Int, cert: URL, key: URL, sam: URL?) throws -> TestServer {
        let p = Process()
        p.executableURL = toolsDirectory.appendingPathComponent("sfreerdp-server")
        p.arguments = ["--cert=\(cert.path)", "--key=\(key.path)", "--port=\(port)"]
        var env = ProcessInfo.processInfo.environment
        if let sam { env["SFREERDP_SAM_FILE"] = sam.path }
        env["SFREERDP_BIND"] = "127.0.0.1"
        p.environment = env
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        Thread.sleep(forTimeInterval: 0.8)
        return TestServer(process: p, port: port)
    }

    func stop() {
        process.terminate()
        process.waitUntilExit()
    }
}

@Suite(.serialized, .enabled(if: TestServer.isAvailable, "Build the RDP test server with script/build-freerdp.sh"))
struct RDPIntegrationTests {
    let user = "tester"
    let password = "Fars3creen!"

    func samFile(in dir: URL) throws -> URL {
        let p = Process()
        p.executableURL = TestServer.toolsDirectory.appendingPathComponent("winpr-hash")
        p.arguments = ["-u", user, "-p", password]
        let pipe = Pipe()
        p.standardOutput = pipe
        try p.run()
        p.waitUntilExit()
        let hash = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let url = dir.appendingPathComponent("test.sam")
        try "\(user)::aad3b435b51404eeaad3b435b51404ee:\(hash):::\n".write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("farscreen-rdp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func config(port: Int, password: String?) -> SessionConfiguration {
        var options = SessionOptions()
        options.playRemoteAudio = false
        return SessionConfiguration(host: "127.0.0.1", port: port, system: .windows,
                                    credentials: password.map { Credentials(username: user, password: $0) },
                                    options: options, desiredSize: PixelSize(width: 1024, height: 768), scale: 1)
    }

    @Test func connectsWithNLATrustsCertificateAndWarnsWhenItChanges() throws {
        let dir = try tempDir()
        let sam = try samFile(in: dir)
        let first = try TestServer.makeCertificate(in: dir, name: "first")
        let port = 33891
        let identities = KnownIdentityStore(url: nil)

        // 1. First connection: the certificate is new, so Farscreen asks; trust and remember it.
        var server = try TestServer.start(port: port, cert: first.cert, key: first.key, sam: sam)
        let d1 = RecordingDelegate { _ in .trust(remember: true) }
        let s1 = RDPSession(configuration: config(port: port, password: password), identities: identities)
        s1.start(delegate: d1)
        #expect(d1.connected.wait(timeout: .now() + 20) == .success)
        Thread.sleep(forTimeInterval: 1.5)
        #expect(d1.challenges.count == 1)
        if case .newIdentity = d1.challenges.first {} else { Issue.record("expected a new-identity challenge") }
        #expect(identities.all.count == 1)
        let size = s1.framebuffer.size
        #expect(size.width > 0 && size.height > 0)
        s1.stop()
        _ = d1.finished.wait(timeout: .now() + 10)

        // 2. Same certificate: no question.
        let d2 = RecordingDelegate { _ in .cancel }
        let s2 = RDPSession(configuration: config(port: port, password: password), identities: identities)
        s2.start(delegate: d2)
        #expect(d2.connected.wait(timeout: .now() + 20) == .success)
        #expect(d2.challenges.isEmpty)
        s2.stop()
        _ = d2.finished.wait(timeout: .now() + 10)
        server.stop()

        // 3. New certificate on the same server: a changed-identity warning; declining stops the connection.
        let second = try TestServer.makeCertificate(in: dir, name: "second")
        server = try TestServer.start(port: port, cert: second.cert, key: second.key, sam: sam)
        defer { server.stop() }
        let d3 = RecordingDelegate { _ in .cancel }
        let s3 = RDPSession(configuration: config(port: port, password: password), identities: identities)
        s3.start(delegate: d3)
        #expect(d3.finished.wait(timeout: .now() + 20) == .success)
        if case .changedIdentity = d3.challenges.first {} else { Issue.record("expected a changed-identity warning") }
        #expect(d3.lastState == .disconnected(.identityRejected))

        // 4. Wrong password: NLA refuses it.
        let d4 = RecordingDelegate { _ in .trust(remember: true) }
        let s4 = RDPSession(configuration: config(port: port, password: "wrong"), identities: identities)
        s4.start(delegate: d4)
        #expect(d4.finished.wait(timeout: .now() + 20) == .success)
        if case .disconnected(.authenticationFailed) = d4.lastState {} else { Issue.record("expected an authentication failure, got \(String(describing: d4.lastState))") }

        // 5. No saved password: Farscreen asks for credentials, then connects.
        let d5 = RecordingDelegate { [user, password] challenge in
            if case .credentials = challenge { return .credentials(Credentials(username: user, password: password), remember: false) }
            return .trust(remember: true)
        }
        let s5 = RDPSession(configuration: config(port: port, password: nil), identities: identities)
        s5.start(delegate: d5)
        #expect(d5.connected.wait(timeout: .now() + 20) == .success)
        s5.stop()
        _ = d5.finished.wait(timeout: .now() + 10)
    }
}
