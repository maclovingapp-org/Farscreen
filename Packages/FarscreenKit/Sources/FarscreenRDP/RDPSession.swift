import CFreeRDPBridge
import FarscreenCore
import Foundation
import Security
import os

/// An RDP session through FreeRDP: TLS with Network Level Authentication, the graphics pipeline, display
/// resizing, clipboard text and remote audio.
public final class RDPSession: RemoteSession, @unchecked Sendable {
    public let framebuffer = Framebuffer()
    private let config: SessionConfiguration
    private let identities: KnownIdentityStore
    private let lock = NSLock()
    private let inputQueue = DispatchQueue(label: "com.macloving.farscreen.rdp.input", qos: .userInteractive)
    private weak var delegate: RemoteSessionDelegate?
    private var handle: OpaquePointer?
    private var stopped = false
    private var scrollUnitsY = 0.0
    private var scrollUnitsX = 0.0
    private var capabilities = SessionCapabilities(isEncrypted: true)
    private static let log = Logger(subsystem: "com.macloving.farscreen", category: "rdp")

    public init(configuration: SessionConfiguration, identities: KnownIdentityStore) {
        config = configuration
        self.identities = identities
        capabilities.verifiesIdentity = true
    }

    public func start(delegate: RemoteSessionDelegate) {
        lock.withLock { self.delegate = delegate }
        let thread = Thread { [self] in run() }
        thread.name = "Farscreen RDP"
        thread.qualityOfService = .userInteractive
        thread.stackSize = 4 << 20
        thread.start()
    }

    public func stop() {
        let h: OpaquePointer? = lock.withLock {
            stopped = true
            return handle
        }
        if let h { frdp_abort(h) }
    }

    fileprivate var currentDelegate: RemoteSessionDelegate? { lock.withLock { delegate } }

    // MARK: Run

    private func run() {
        let owner = Unmanaged.passUnretained(self).toOpaque()
        var callbacks = FRDPCallbacks()
        callbacks.owner = owner
        callbacks.on_state = { owner, state in RDPSession.from(owner).handleState(state) }
        callbacks.on_resize = { owner, w, h in RDPSession.from(owner).handleResize(Int(w), Int(h)) }
        callbacks.on_frame = { owner, pixels, stride, w, h, rects, count in
            RDPSession.from(owner).handleFrame(pixels, Int(stride), Int(w), Int(h), rects, Int(count))
        }
        callbacks.on_pointer = { owner, rgba, w, h, hx, hy in
            RDPSession.from(owner).handlePointer(rgba, Int(w), Int(h), Int(hx), Int(hy))
        }
        callbacks.on_clipboard = { owner, text in
            guard let text else { return }
            RDPSession.from(owner).handleClipboard(String(cString: text))
        }
        callbacks.on_verify_certificate = { owner, host, port, pem, subject, issuer, flags in
            RDPSession.from(owner).verifyCertificate(
                host: host.map { String(cString: $0) } ?? "", port: Int(port), pem: pem.map { String(cString: $0) } ?? "",
                subject: subject.map { String(cString: $0) }, issuer: issuer.map { String(cString: $0) }) ? 1 : 0
        }
        callbacks.on_authenticate = { owner, user, userSize, pass, passSize, domain, domainSize in
            RDPSession.from(owner).authenticate(user: user, userSize: userSize, password: pass, passwordSize: passSize,
                                                domain: domain, domainSize: domainSize) ? 1 : 0
        }
        callbacks.on_capabilities = { owner, resize, audio, clipboard in
            RDPSession.from(owner).handleCapabilities(resize != 0, audio != 0, clipboard != 0)
        }

        let c = config
        let configDir = FileManager.default.temporaryDirectory.appendingPathComponent("rdp-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: configDir) }
        let h: OpaquePointer? = configDir.path.withCString { configPath in c.host.withCString { host in
            (c.credentials?.username ?? "").withCString { user in
                (c.credentials?.password ?? "").withCString { pass in
                    (c.credentials?.domain ?? "").withCString { domain in
                        var fc = FRDPConfig()
                        fc.host = host
                        fc.port = UInt16(clamping: c.port)
                        fc.username = user
                        fc.password = pass
                        fc.domain = domain
                        fc.width = UInt32(max(640, c.desiredSize.width))
                        fc.height = UInt32(max(480, c.desiredSize.height))
                        fc.scalePercent = c.options.retinaResolution && c.scale > 1 ? UInt32(c.scale * 100) : 100
                        fc.keyboardLayout = c.keyboardLayoutID
                        fc.audio = c.options.playRemoteAudio ? 1 : 0
                        fc.clipboard = c.options.shareClipboard ? 1 : 0
                        fc.quality = switch c.options.quality { case .best: 0; case .balanced: 1; case .fast: 2 }
                        fc.configPath = configPath
                        return frdp_new(&fc, callbacks)
                    }
                }
            }
        } }
        guard let h else {
            currentDelegate?.session(stateChanged: .disconnected(.protocolError("FreeRDP could not start")))
            return
        }
        let alreadyStopped = lock.withLock {
            handle = h
            return stopped
        }
        var result = Int32(FRDP_ERROR_CANCELLED)
        if !alreadyStopped { result = frdp_run(h) }
        let detail = String(cString: frdp_last_error_text(h))
        lock.withLock { handle = nil }
        frdp_free(h)
        let error = Self.error(for: result, detail: detail)
        if let error { Self.log.info("RDP session ended: \(String(describing: error), privacy: .public)") }
        currentDelegate?.session(stateChanged: .disconnected(lock.withLock { stopped } ? nil : error))
    }

    static func error(for code: Int32, detail: String) -> SessionError? {
        switch Int(code) {
        case Int(FRDP_ERROR_NONE), Int(FRDP_ERROR_CANCELLED): nil
        case Int(FRDP_ERROR_AUTHENTICATION): .authenticationFailed(nil)
        case Int(FRDP_ERROR_ACCOUNT): .authenticationFailed("Windows refused this account. Check that it may sign in remotely and that its password hasn’t expired.")
        case Int(FRDP_ERROR_HOST_NOT_FOUND): .hostNotFound
        case Int(FRDP_ERROR_REFUSED): .connectionRefused
        case Int(FRDP_ERROR_SECURITY): .unsupportedSecurity("TLS or Network Level Authentication failed")
        case Int(FRDP_ERROR_NETWORK): .networkLost
        case Int(FRDP_ERROR_SERVER_ENDED): .serverMessage("The computer ended the session.")
        case Int(FRDP_ERROR_CERTIFICATE_REJECTED): .identityRejected
        default: .protocolError(detail.isEmpty ? "RDP" : detail)
        }
    }

    fileprivate static func from(_ owner: UnsafeMutableRawPointer?) -> RDPSession {
        Unmanaged<RDPSession>.fromOpaque(owner!).takeUnretainedValue()
    }

    // MARK: Callbacks (FreeRDP's thread)

    fileprivate func handleState(_ state: Int32) {
        switch Int(state) {
        case Int(FRDP_STATE_CONNECTING): currentDelegate?.session(stateChanged: .connecting)
        case Int(FRDP_STATE_AUTHENTICATING): currentDelegate?.session(stateChanged: .authenticating)
        case Int(FRDP_STATE_CONNECTED):
            currentDelegate?.session(capabilitiesChanged: lock.withLock { capabilities })
            currentDelegate?.session(stateChanged: .connected)
        default: break
        }
    }

    fileprivate func handleResize(_ w: Int, _ h: Int) {
        framebuffer.resize(width: w, height: h)
        currentDelegate?.session(desktopResized: PixelSize(width: w, height: h),
                                 screens: [RemoteScreen(id: 0, rect: PixelRect(x: 0, y: 0, width: w, height: h))])
    }

    fileprivate func handleFrame(_ pixels: UnsafePointer<UInt8>?, _ stride: Int, _ w: Int, _ h: Int,
                                 _ rects: UnsafePointer<Int32>?, _ count: Int) {
        guard let pixels, let rects else { return }
        let size = framebuffer.size
        if size.width != w || size.height != h { handleResize(w, h) }
        framebuffer.write { dst, row, fw, fh in
            var changed: [PixelRect] = []
            let bounds = PixelRect(x: 0, y: 0, width: min(fw, w), height: min(fh, h))
            for i in 0..<count {
                let r = PixelRect(x: Int(rects[i * 4]), y: Int(rects[i * 4 + 1]), width: Int(rects[i * 4 + 2]), height: Int(rects[i * 4 + 3]))
                    .intersection(bounds)
                guard !r.isEmpty else { continue }
                for line in r.y..<r.maxY {
                    (dst + line * row + r.x * 4).copyMemory(from: pixels + line * stride + r.x * 4, byteCount: r.width * 4)
                }
                changed.append(r)
            }
            return changed
        }
        framebuffer.commit()
    }

    fileprivate func handlePointer(_ rgba: UnsafePointer<UInt8>?, _ w: Int, _ h: Int, _ hx: Int, _ hy: Int) {
        guard let rgba else {
            if w == 1 {
                // Hidden pointer: a fully transparent 1×1 image.
                currentDelegate?.session(cursorChanged: CursorImage(rgba: Data(count: 4), width: 1, height: 1, hotX: 0, hotY: 0))
            } else {
                currentDelegate?.session(cursorChanged: nil)
            }
            return
        }
        let data = Data(bytes: rgba, count: w * h * 4)
        currentDelegate?.session(cursorChanged: CursorImage(rgba: data, width: w, height: h, hotX: hx, hotY: hy))
    }

    fileprivate func handleClipboard(_ text: String) {
        guard config.options.shareClipboard else { return }
        currentDelegate?.session(clipboardText: text.replacingOccurrences(of: "\r\n", with: "\n"))
    }

    fileprivate func handleCapabilities(_ resize: Bool, _ audio: Bool, _ clipboard: Bool) {
        let caps: SessionCapabilities = lock.withLock {
            capabilities.canResizeDesktop = capabilities.canResizeDesktop || resize
            capabilities.hasAudio = audio
            capabilities.hasClipboard = clipboard
            return capabilities
        }
        currentDelegate?.session(capabilitiesChanged: caps)
    }

    fileprivate func verifyCertificate(host: String, port: Int, pem: String, subject: String?, issuer: String?) -> Bool {
        guard let der = Self.derFromPEM(pem) else { return false }
        let endpoint = PresentedIdentity.endpoint(.rdp, host: config.host, port: config.port)
        var summary = subject
        if let cert = SecCertificateCreateWithData(nil, der as CFData), let s = SecCertificateCopySubjectSummary(cert) as String? {
            summary = s
        }
        let presented = PresentedIdentity(endpoint: endpoint, kind: .tlsCertificate,
                                          fingerprint: PresentedIdentity.fingerprint(of: der), subject: summary, issuer: issuer)
        let check = identities.check(presented)
        let challenge: SessionChallenge
        switch check {
        case .trusted:
            identities.noteSeen(endpoint)
            return true
        case .unknown:
            challenge = .newIdentity(presented)
        case let .changed(previous):
            challenge = .changedIdentity(presented, previous: previous)
        }
        guard let delegate = currentDelegate else { return false }
        let answer = waitForAsync { await delegate.session(challenge: challenge) }
        guard case let .trust(remember) = answer, !lock.withLock({ stopped }) else { return false }
        if remember { identities.trust(presented) }
        return true
    }

    static func derFromPEM(_ pem: String) -> Data? {
        let body = pem.components(separatedBy: "\n")
            .filter { !$0.hasPrefix("-----") }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Data(base64Encoded: body, options: .ignoreUnknownCharacters)
    }

    fileprivate func authenticate(user: UnsafeMutablePointer<CChar>?, userSize: Int, password: UnsafeMutablePointer<CChar>?,
                                  passwordSize: Int, domain: UnsafeMutablePointer<CChar>?, domainSize: Int) -> Bool {
        guard let user, let password, let domain, let delegate = currentDelegate else { return false }
        let answer = waitForAsync { await delegate.session(challenge: .credentials(needsUsername: true, needsDomain: true, failedBefore: false)) }
        guard case let .credentials(c, _) = answer, !lock.withLock({ stopped }) else { return false }
        func fill(_ dst: UnsafeMutablePointer<CChar>, _ size: Int, _ value: String) {
            let bytes = Array(value.utf8.prefix(size - 1))
            for (i, b) in bytes.enumerated() { dst[i] = CChar(bitPattern: b) }
            dst[bytes.count] = 0
        }
        fill(user, userSize, c.username)
        fill(password, passwordSize, c.password)
        fill(domain, domainSize, c.domain)
        return true
    }

    // MARK: Input (any thread)

    private func withHandle(_ body: @escaping @Sendable (OpaquePointer) -> Void) {
        inputQueue.async { [self] in
            lock.lock()
            defer { lock.unlock() }
            if let h = handle, !stopped { body(h) }
        }
    }

    public func send(keys: [KeyAction]) {
        guard !config.options.viewOnly, !keys.isEmpty else { return }
        withHandle { h in
            for key in keys {
                switch key {
                case let .scancode(code, extended, down): frdp_send_scancode(h, code, extended ? 1 : 0, down ? 1 : 0)
                case let .unicode(unit, down): frdp_send_unicode(h, unit, down ? 1 : 0)
                case .keysym: break
                }
            }
        }
    }

    public func sendPointer(x: Int, y: Int, buttons: PointerButtons) {
        guard !config.options.viewOnly else { return }
        let mask = buttons.rawValue & 0x07
        withHandle { h in frdp_send_pointer(h, Int32(clamping: x), Int32(clamping: y), mask) }
    }

    public func sendScroll(x: Int, y: Int, deltaX: Double, deltaY: Double, buttons: PointerButtons) {
        guard !config.options.viewOnly else { return }
        let (vy, vx): (Int32, Int32) = lock.withLock {
            scrollUnitsY += deltaY * 120
            scrollUnitsX += deltaX * 120
            let sy = Int32(scrollUnitsY.rounded(.towardZero)), sx = Int32(scrollUnitsX.rounded(.towardZero))
            scrollUnitsY -= Double(sy)
            scrollUnitsX -= Double(sx)
            return (sy, sx)
        }
        guard vy != 0 || vx != 0 else { return }
        withHandle { h in frdp_send_wheel(h, Int32(clamping: x), Int32(clamping: y), vy, vx) }
    }

    public func sendClipboard(text: String) {
        guard config.options.shareClipboard, !config.options.viewOnly else { return }
        let windowsText = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
        withHandle { h in windowsText.withCString { frdp_set_clipboard_text(h, $0) } }
    }

    public func requestDesktopSize(_ size: PixelSize, scale: Double) {
        let percent = UInt32(config.options.retinaResolution && scale > 1 ? scale * 100 : 100)
        withHandle { h in frdp_resize(h, UInt32(max(200, size.width)), UInt32(max(200, size.height)), percent) }
    }

    public func refresh() {
        withHandle { h in frdp_refresh(h) }
    }

    /// Tells the server the state of Caps Lock (Physical Keys mode).
    public func synchronize(capsLock: Bool) {
        withHandle { h in frdp_send_synchronize(h, capsLock ? 1 : 0) }
    }
}
