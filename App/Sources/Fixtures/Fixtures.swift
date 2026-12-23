#if DEBUG
import AppKit
import FarscreenCore
import Foundation

/// Debug-only fixture mode (`-FarscreenFixtures YES`): a sample library with generated screenshots, sample
/// nearby computers and simulated sessions. It never reads or writes the real library, Keychain or identities.
enum FixtureMode {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "FarscreenFixtures") }
    /// Optional scenario for screenshots: reconnecting, newIdentity, changedIdentity, credentials, failed, empty.
    static var scenario: String? { UserDefaults.standard.string(forKey: "FarscreenScenario") }

    @MainActor
    static func makeModel() -> AppModel {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Farscreen-Fixtures", isDirectory: true)
        try? FileManager.default.removeItem(at: root)
        let paths = FarscreenPaths(root: root)
        let defaults = UserDefaults(suiteName: "com.macloving.farscreen.fixtures") ?? .standard
        defaults.removePersistentDomain(forName: "com.macloving.farscreen.fixtures")
        let prefs = Preferences(defaults: defaults)
        prefs.lookForNearby = true
        var doc = LibraryDocument(groups: ["Studio", "Office", "Lab"])
        let day: TimeInterval = 86400
        let now = Date()
        let samples: [(String, String, RemoteProtocol, RemoteSystem, String?, TimeInterval?, Int)] = [
            ("Studio Mac Studio", "studio.local", .vnc, .mac, "Studio", 3600, 0),
            ("Editing Bay", "edit-bay.local", .vnc, .mac, "Studio", 2 * day, 1),
            ("Accounts PC", "10.0.4.21", .rdp, .windows, "Office", 5 * day, 2),
            ("Front Desk", "frontdesk", .rdp, .windows, "Office", nil, -1),
            ("Build Server", "build-01.lab", .vnc, .linux, "Lab", 9 * day, 3),
            ("Render Node", "192.168.20.14:5901", .vnc, .linux, "Lab", nil, -1),
        ]
        if scenario != "empty" {
            for (i, s) in samples.enumerated() {
                var c = Computer(name: s.0, host: s.1, remoteProtocol: s.2, system: s.3, username: s.3 == .linux ? "" : "anna", group: s.4)
                c.lastConnectedAt = s.5.map { now.addingTimeInterval(-$0) }
                c.createdAt = now.addingTimeInterval(-Double(30 - i) * day)
                doc.computers.append(c)
                if s.6 >= 0 {
                    let art = FixtureArt.desktop(style: s.6, width: 1600, height: 1000)
                    let store = ScreenshotStore(directory: paths.screenshots)
                    try? FileManager.default.createDirectory(at: paths.screenshots, withIntermediateDirectories: true)
                    if let data = FixtureArt.jpeg(art) { try? data.write(to: store.url(for: c.id)) }
                }
            }
        }
        try? VersionedFile<LibraryDocument>(url: paths.library, currentVersion: 1).save(doc)
        return AppModel(paths: paths, credentials: MemoryCredentialStore(), preferences: prefs, isFixture: true)
    }
}

/// Generated sample desktops (no third-party imagery): a wallpaper of soft bands and a few windows with lines
/// of placeholder text blocks.
enum FixtureArt {
    static func desktop(style: Int, width: Int, height: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let palettes: [[UInt32]] = [
            [0x2B3A67, 0x496A81, 0x66999B, 0xF7F5F0, 0x1F2430],
            [0x3D2C4E, 0x7B4B6E, 0xC97B84, 0xF7F2EE, 0x221A2A],
            [0x0F4C81, 0x1C6EA4, 0xD6E4F0, 0xFFFFFF, 0x10243A],
            [0x183A37, 0x2F5D50, 0x7FA88B, 0xEFF3EE, 0x0E1F1D],
        ]
        let p = palettes[style % palettes.count]
        func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor { NSColor(hex: hex, alpha: a).cgColor }
        let w = CGFloat(width), h = CGFloat(height)
        // Wallpaper: three soft horizontal bands.
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [c(p[0]), c(p[1]), c(p[2])] as CFArray, locations: [0, 0.6, 1])!
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: h), end: CGPoint(x: w * 0.3, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        // Menu or task bar.
        ctx.setFillColor(c(p[4], 0.85))
        if style == 2 { ctx.fill(CGRect(x: 0, y: 0, width: w, height: h * 0.05)) } else { ctx.fill(CGRect(x: 0, y: h * 0.965, width: w, height: h * 0.035)) }
        // Windows.
        let windows: [CGRect] = [
            CGRect(x: w * 0.08, y: h * 0.22, width: w * 0.52, height: h * 0.62),
            CGRect(x: w * 0.46, y: h * 0.12, width: w * 0.44, height: h * 0.5),
        ]
        for (i, r) in windows.enumerated() {
            ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: c(0x000000, 0.35))
            ctx.setFillColor(c(p[3]))
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: 12, cornerHeight: 12, transform: nil))
            ctx.fillPath()
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.setFillColor(c(p[4], 0.08))
            ctx.fill(CGRect(x: r.minX, y: r.maxY - 44, width: r.width, height: 44))
            // Text lines
            let lines = i == 0 ? 11 : 7
            for l in 0..<lines {
                let lw = r.width * (0.5 + 0.4 * abs(sin(Double(l * 7 + style))))
                ctx.setFillColor(c(p[4], l == 0 ? 0.55 : 0.18))
                ctx.addPath(CGPath(roundedRect: CGRect(x: r.minX + 28, y: r.maxY - 84 - CGFloat(l) * 30, width: lw - 56, height: l == 0 ? 14 : 9),
                                   cornerWidth: 4, cornerHeight: 4, transform: nil))
                ctx.fillPath()
            }
            if i == 1 {
                ctx.setFillColor(c(p[1], 0.85))
                ctx.addPath(CGPath(roundedRect: CGRect(x: r.minX + 28, y: r.minY + 28, width: r.width - 56, height: r.height * 0.35),
                                   cornerWidth: 8, cornerHeight: 8, transform: nil))
                ctx.fillPath()
            }
        }
        return ctx.makeImage()!
    }

    static func jpeg(_ image: CGImage) -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.8])
    }

    /// BGRA pixels for a framebuffer.
    static func pixels(style: Int, width: Int, height: Int) -> Data {
        let image = desktop(style: style, width: width, height: height)
        var data = Data(count: width * height * 4)
        data.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return data
    }
}

/// A simulated session: shows a generated desktop, follows resize requests and plays out a scenario.
final class FixtureSession: RemoteSession, @unchecked Sendable {
    let framebuffer = Framebuffer()
    private let config: SessionConfiguration
    private weak var delegate: RemoteSessionDelegate?
    private let lock = NSLock()
    private var stopped = false

    init(configuration: SessionConfiguration) { config = configuration }

    func start(delegate: RemoteSessionDelegate) {
        self.delegate = delegate
        let style = (config.host.utf8.reduce(0) { $0 + Int($1) } % 4)
        DispatchQueue.global().async { [self] in
            delegate.session(stateChanged: .connecting)
            Thread.sleep(forTimeInterval: 0.4)
            switch FixtureMode.scenario {
            case "newIdentity", "changedIdentity":
                let presented = PresentedIdentity(endpoint: "rdp://\(config.host):\(config.port)", kind: .tlsCertificate,
                                                  fingerprint: "3F:A9:12:7C:55:0B:E4:91:2D:6A:C8:1E:77:B0:4F:93:0A:6C:D2:58:E1:3B:9F:44:72:C5:08:AE:61:1D:F7:2B",
                                                  subject: config.host.uppercased(), issuer: config.host.uppercased())
                let previous = KnownIdentity(endpoint: presented.endpoint, kind: .tlsCertificate,
                                             fingerprint: "9C:04:E7:3A:B2:61:58:DF:10:C3:7E:25:A8:4B:F9:66:D1:0E:83:57:2C:BA:49:F0:7D:16:E2:93:5B:C8:04:AF",
                                             subject: config.host.uppercased(), firstAccepted: Date().addingTimeInterval(-86400 * 40))
                let challenge: SessionChallenge = FixtureMode.scenario == "newIdentity" ? .newIdentity(presented) : .changedIdentity(presented, previous: previous)
                let answer = waitForAsync { await delegate.session(challenge: challenge) }
                guard case .trust = answer else { return delegate.session(stateChanged: .disconnected(.identityRejected)) }
            case "credentials":
                let answer = waitForAsync { await delegate.session(challenge: .credentials(needsUsername: true, needsDomain: self.config.port == 3389, failedBefore: false)) }
                guard case .credentials = answer else { return delegate.session(stateChanged: .disconnected(.credentialsRequired)) }
            case "failed":
                return delegate.session(stateChanged: .disconnected(.connectionRefused))
            default:
                break
            }
            let w = config.port == 3389 ? max(1280, config.desiredSize.width) : 2560, h = config.port == 3389 ? max(800, config.desiredSize.height) : 1600
            draw(style: style, width: w, height: h)
            delegate.session(capabilitiesChanged: SessionCapabilities(canResizeDesktop: true, hasAudio: config.port == 3389, hasClipboard: true,
                                                                      verifiesIdentity: config.port == 3389, isEncrypted: config.port == 3389))
            delegate.session(stateChanged: .connected)
            if FixtureMode.scenario == "reconnecting" {
                Thread.sleep(forTimeInterval: 1.2)
                delegate.session(stateChanged: .disconnected(.networkLost))
            }
        }
    }

    private func draw(style: Int, width: Int, height: Int) {
        framebuffer.resize(width: width, height: height)
        let data = FixtureArt.pixels(style: style, width: width, height: height)
        data.withUnsafeBytes { framebuffer.blit(from: $0.baseAddress!, sourceBytesPerRow: width * 4, to: PixelRect(x: 0, y: 0, width: width, height: height)) }
        framebuffer.commit()
        delegate?.session(desktopResized: PixelSize(width: width, height: height),
                          screens: [RemoteScreen(id: 0, rect: PixelRect(x: 0, y: 0, width: width, height: height))])
    }

    func stop() {
        lock.withLock { stopped = true }
        delegate?.session(stateChanged: .disconnected(nil))
    }

    func send(keys: [KeyAction]) {}
    func sendPointer(x: Int, y: Int, buttons: PointerButtons) {}
    func sendScroll(x: Int, y: Int, deltaX: Double, deltaY: Double, buttons: PointerButtons) {}
    func sendClipboard(text: String) {}
    func requestDesktopSize(_ size: PixelSize, scale: Double) {
        DispatchQueue.global().async { [self] in draw(style: (config.host.utf8.reduce(0) { $0 + Int($1) } % 4), width: size.width, height: size.height) }
    }
    func refresh() {}
}
#endif
