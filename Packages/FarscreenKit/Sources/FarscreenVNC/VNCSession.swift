import FarscreenCore
import Foundation
import os

/// A VNC (RFB 3.3 to 3.8) session: Apple's Screen Sharing sign-in, VNC passwords, and the common encodings.
///
/// One reader thread runs the handshake and decodes updates into the framebuffer. Input is written on its own
/// serial queue, so neither drawing nor typing ever waits for the network.
public final class VNCSession: RemoteSession, @unchecked Sendable {
    public let framebuffer = Framebuffer()
    private let config: SessionConfiguration
    private let lock = NSLock()
    private let writeQueue = DispatchQueue(label: "com.macloving.farscreen.vnc.write", qos: .userInteractive)
    private weak var delegate: RemoteSessionDelegate?
    private var socket: BufferedSocket?
    private var stopped = false
    private var ready = false
    private var pointerButtons: PointerButtons = []
    private var scrollX = 0.0
    private var scrollY = 0.0
    private var pendingFullUpdate = false
    private let decoders = FrameDecoders()
    private static let log = Logger(subsystem: "com.macloving.farscreen", category: "vnc")

    // What the server turned out to support.
    private var supportsDesktopResize = false
    private var supportsQEMUKeys = false
    private var extendedClipboard = false
    private var pendingClipboardText: String?
    private var screens: [RemoteScreen] = []
    private(set) public var isAppleServer = false
    private var capabilities = SessionCapabilities(hasClipboard: true)

    public init(configuration: SessionConfiguration) {
        config = configuration
    }

    public func start(delegate: RemoteSessionDelegate) {
        lock.withLock { self.delegate = delegate }
        let thread = Thread { [self] in run() }
        thread.name = "Farscreen VNC"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    public func stop() {
        let s: BufferedSocket? = lock.withLock {
            stopped = true
            ready = false
            return socket
        }
        s?.close()
    }

    private var currentDelegate: RemoteSessionDelegate? { lock.withLock { delegate } }
    private var isStopped: Bool { lock.withLock { stopped } }

    // MARK: Lifecycle

    private func run() {
        currentDelegate?.session(stateChanged: .connecting)
        do throws(SessionError) {
            let s = try BufferedSocket.connect(host: config.host, port: config.port, timeout: 12)
            let alreadyStopped = lock.withLock {
                socket = s
                return stopped
            }
            if alreadyStopped {
                s.close()
                throw .cancelled
            }
            try handshake(s)
            lock.withLock { ready = true }
            currentDelegate?.session(stateChanged: .connected)
            try messageLoop(s)
        } catch {
            finish(isStopped ? nil : error)
        }
    }

    private func finish(_ error: SessionError?) {
        let s = lock.withLock {
            ready = false
            return socket
        }
        s?.close()
        if let error { Self.log.info("VNC session ended: \(String(describing: error), privacy: .public)") }
        currentDelegate?.session(stateChanged: .disconnected(error == .cancelled ? nil : error))
    }

    // MARK: Handshake

    private func handshake(_ s: BufferedSocket) throws(SessionError) {
        let version = String(decoding: try s.readBytes(12), as: UTF8.self)
        guard version.hasPrefix("RFB "), version.count == 12,
              let major = Int(version.dropFirst(4).prefix(3)), let minor = Int(version.dropFirst(8).prefix(3)), major == 3
        else { throw .protocolError("not a VNC server") }
        isAppleServer = minor == 889
        let clientMinor = minor >= 8 ? 8 : (minor == 7 ? 7 : 3)
        try s.write(Array(String(format: "RFB 003.%03d\n", clientMinor).utf8))

        var offered: [UInt8]
        if clientMinor == 3 {
            let type = try s.readU32()
            if type == 0 { throw .serverMessage(try s.readString(Int(try s.readU32()))) }
            offered = [UInt8(truncatingIfNeeded: type)]
        } else {
            let count = Int(try s.readU8())
            if count == 0 { throw .serverMessage(try s.readString(Int(try s.readU32()))) }
            offered = try s.readBytes(count)
        }
        if offered.contains(30) { isAppleServer = true }

        let hasUsername = !(config.credentials?.username ?? "").isEmpty
        let chosen: UInt8
        if offered.contains(30) && (hasUsername || !offered.contains(2)) {
            chosen = 30
        } else if offered.contains(2) {
            chosen = 2
        } else if offered.contains(1) {
            chosen = 1
        } else {
            let names = offered.map(Self.securityName).joined(separator: ", ")
            throw .unsupportedSecurity(names)
        }
        if clientMinor >= 7 { try s.write([chosen]) }
        currentDelegate?.session(stateChanged: .authenticating)

        switch chosen {
        case 2:
            let credentials = try requireCredentials(needsUsername: false)
            let challenge = try s.readBytes(16)
            try s.write(RFBCrypto.vncResponse(challenge: challenge, password: credentials.password))
        case 30:
            let credentials = try requireCredentials(needsUsername: true)
            let generator = try s.readBytes(2)
            let keyLength = Int(try s.readU16())
            guard keyLength > 0, keyLength <= 1024 else { throw .protocolError("key length") }
            let prime = try s.readBytes(keyLength)
            let serverKey = try s.readBytes(keyLength)
            guard let response = RFBCrypto.ardResponse(generator: generator, prime: prime, serverPublicKey: serverKey,
                                                       username: credentials.username, password: credentials.password)
            else { throw .protocolError("Apple sign-in") }
            try s.write(response.cipher + response.publicKey)
        default:
            break
        }

        if clientMinor >= 8 || chosen != 1 {
            let result = try s.readU32()
            if result != 0 {
                var reason: String?
                if clientMinor >= 8 { reason = try? s.readString(Int(try s.readU32())) }
                throw .authenticationFailed(reason)
            }
        }

        try s.write([1]) // ClientInit: share the desktop with anyone else watching
        let width = Int(try s.readU16()), height = Int(try s.readU16())
        _ = try s.readBytes(16) // the server's pixel format; we ask for ours below
        let name = try s.readString(Int(try s.readU32()))
        framebuffer.resize(width: width, height: height)
        screens = [RemoteScreen(id: 0, rect: PixelRect(x: 0, y: 0, width: width, height: height))]
        capabilities = SessionCapabilities(hasClipboard: true, verifiesIdentity: false, isEncrypted: false,
                                           isAppleScreenSharing: isAppleServer, desktopName: name)
        currentDelegate?.session(capabilitiesChanged: capabilities)
        currentDelegate?.session(desktopResized: PixelSize(width: width, height: height), screens: screens)

        var w = MessageWriter()
        // SetPixelFormat: 32 bits, depth 24, little endian, true colour, B,G,R,X in memory.
        w.u8(0); w.pad(3)
        w.u8(32); w.u8(24); w.u8(0); w.u8(1)
        w.u16(255); w.u16(255); w.u16(255)
        w.u8(16); w.u8(8); w.u8(0); w.pad(3)
        // SetEncodings, most preferred first.
        let encodings = encodingList()
        w.u8(2); w.pad(1); w.u16(UInt16(encodings.count))
        for e in encodings { w.s32(e) }
        try s.write(w.bytes)
        try requestUpdate(incremental: false)
    }

    private func encodingList() -> [Int32] {
        let (jpeg, compress): (Int, Int) = switch config.options.quality {
        case .best: (9, 1)
        case .balanced: (7, 2)
        case .fast: (4, 6)
        }
        var list: [Int32]
        if isAppleServer {
            list = [Encoding.zrle, Encoding.hextile, Encoding.copyRect, Encoding.rre, Encoding.raw]
        } else {
            list = [Encoding.tight, Encoding.zrle, Encoding.hextile, Encoding.copyRect, Encoding.rre, Encoding.raw]
            if config.options.quality != .best { list.append(Encoding.jpegQuality(jpeg)) }
            list.append(Encoding.compressLevel(compress))
        }
        list += [Encoding.cursor, Encoding.desktopSize, Encoding.extendedDesktopSize, Encoding.lastRect,
                 Encoding.desktopName, Encoding.qemuExtendedKey]
        if config.options.shareClipboard { list.append(Encoding.extendedClipboard) }
        return list
    }

    static func securityName(_ type: UInt8) -> String {
        switch type {
        case 5, 6, 129, 130, 133, 134: "RSA-AES"
        case 16: "Tight"
        case 18: "TLS"
        case 19: "VeNCrypt"
        case 33, 35, 36: "Apple encrypted"
        default: "type \(type)"
        }
    }

    private func requireCredentials(needsUsername: Bool) throws(SessionError) -> Credentials {
        if let c = config.credentials, !c.password.isEmpty, !needsUsername || !c.username.isEmpty { return c }
        guard let delegate = currentDelegate else { throw .cancelled }
        let answer = waitForAsync { await delegate.session(challenge: .credentials(needsUsername: needsUsername, needsDomain: false, failedBefore: false)) }
        if case let .credentials(c, _) = answer, !isStopped { return c }
        throw .cancelled
    }

    // MARK: Messages from the server

    private func messageLoop(_ s: BufferedSocket) throws(SessionError) {
        while true {
            let type = try s.readU8()
            switch type {
            case 0: try framebufferUpdate(s)
            case 1:
                try s.skip(3)
                let count = Int(try s.readU16())
                try s.skip(count * 6)
            case 2: currentDelegate?.sessionBell()
            case 3: try serverCutText(s)
            case 150: break // end of continuous updates
            case 248:
                try s.skip(3)
                _ = try s.readU32()
                try s.skip(Int(try s.readU8()))
            default:
                throw .protocolError("message \(type)")
            }
        }
    }

    private func framebufferUpdate(_ s: BufferedSocket) throws(SessionError) {
        try s.skip(1)
        let count = Int(try s.readU16())
        var index = 0
        while count == 0xFFFF || index < count {
            index += 1
            let x = Int(try s.readU16()), y = Int(try s.readU16()), w = Int(try s.readU16()), h = Int(try s.readU16())
            let encoding = try s.readS32()
            let rect = PixelRect(x: x, y: y, width: w, height: h)
            switch encoding {
            case Encoding.raw: try decoders.raw(s, framebuffer, rect)
            case Encoding.copyRect: try decoders.copyRect(s, framebuffer, rect)
            case Encoding.rre: try decoders.rre(s, framebuffer, rect)
            case Encoding.hextile: try decoders.hextile(s, framebuffer, rect)
            case Encoding.zrle: try decoders.zrle(s, framebuffer, rect)
            case Encoding.tight: try decoders.tight(s, framebuffer, rect)
            case Encoding.cursor: try readCursor(s, rect)
            case Encoding.desktopSize: resizeDesktop(PixelSize(width: w, height: h), screens: nil)
            case Encoding.extendedDesktopSize: try readExtendedDesktopSize(s, rect)
            case Encoding.lastRect: index = Int.max - 1; framebuffer.commit(); try requestUpdate(incremental: true); return
            case Encoding.desktopName:
                let name = try s.readString(Int(try s.readU32()))
                capabilities.desktopName = name
                currentDelegate?.session(capabilitiesChanged: capabilities)
            case Encoding.qemuExtendedKey:
                supportsQEMUKeys = true
            default:
                throw .protocolError("encoding \(encoding)")
            }
        }
        framebuffer.commit()
        try requestUpdate(incremental: true)
    }

    private func readCursor(_ s: BufferedSocket, _ rect: PixelRect) throws(SessionError) {
        let w = rect.width, h = rect.height
        guard w > 0, h > 0 else {
            currentDelegate?.session(cursorChanged: nil)
            return
        }
        let pixels = try s.readBytes(w * h * 4)
        let maskRow = (w + 7) / 8
        let mask = try s.readBytes(maskRow * h)
        var rgba = Data(count: w * h * 4)
        rgba.withUnsafeMutableBytes { out in
            for y in 0..<h {
                for x in 0..<w {
                    let visible = (mask[y * maskRow + x / 8] >> UInt8(7 - x % 8)) & 1 == 1
                    let i = (y * w + x) * 4
                    if visible {
                        out[i] = pixels[i + 2]; out[i + 1] = pixels[i + 1]; out[i + 2] = pixels[i]; out[i + 3] = 255
                    }
                }
            }
        }
        currentDelegate?.session(cursorChanged: CursorImage(rgba: rgba, width: w, height: h, hotX: rect.x, hotY: rect.y))
    }

    private func readExtendedDesktopSize(_ s: BufferedSocket, _ rect: PixelRect) throws(SessionError) {
        let count = Int(try s.readU8())
        try s.skip(3)
        var list: [RemoteScreen] = []
        for _ in 0..<count {
            let id = try s.readU32()
            let x = Int(try s.readU16()), y = Int(try s.readU16()), w = Int(try s.readU16()), h = Int(try s.readU16())
            _ = try s.readU32()
            list.append(RemoteScreen(id: id, rect: PixelRect(x: x, y: y, width: w, height: h)))
        }
        if !supportsDesktopResize {
            supportsDesktopResize = true
            capabilities.canResizeDesktop = true
            currentDelegate?.session(capabilitiesChanged: capabilities)
        }
        // rect.x is the reason (1: our own request), rect.y the status (non-zero: refused).
        if rect.x == 1 && rect.y != 0 {
            Self.log.info("Server refused the desktop size (status \(rect.y, privacy: .public))")
            return
        }
        resizeDesktop(PixelSize(width: rect.width, height: rect.height), screens: list)
    }

    /// Applies a new desktop size or screen layout. Servers such as QEMU repeat the current size with every full
    /// refresh; an unchanged size and layout is ignored, so it never triggers another refresh.
    private func resizeDesktop(_ size: PixelSize, screens list: [RemoteScreen]?) {
        guard size.width > 0, size.height > 0 else { return }
        let newScreens = list?.isEmpty == false ? list! : [RemoteScreen(id: 0, rect: PixelRect(x: 0, y: 0, width: size.width, height: size.height))]
        let sizeChanged = framebuffer.size != size
        guard sizeChanged || newScreens != screens else { return }
        if sizeChanged {
            framebuffer.resize(width: size.width, height: size.height)
            lock.withLock { pendingFullUpdate = true }
        }
        screens = newScreens
        currentDelegate?.session(desktopResized: size, screens: screens)
    }

    // MARK: Clipboard

    private struct ClipFlags {
        static let text: UInt32 = 1
        static let caps: UInt32 = 1 << 24, request: UInt32 = 1 << 25, peek: UInt32 = 1 << 26
        static let notify: UInt32 = 1 << 27, provide: UInt32 = 1 << 28
    }

    private func serverCutText(_ s: BufferedSocket) throws(SessionError) {
        try s.skip(3)
        let length = try s.readS32()
        if length >= 0 {
            let bytes = try s.readBytes(min(Int(length), 10 << 20))
            if Int(length) > 10 << 20 { try s.skip(Int(length) - (10 << 20)) }
            if config.options.shareClipboard, let text = String(bytes: bytes, encoding: .isoLatin1) {
                currentDelegate?.session(clipboardText: Self.normalizeNewlines(text))
            }
            return
        }
        let size = Int(-Int64(length))
        guard size >= 4, size < 32 << 20 else { throw .protocolError("clipboard size") }
        let payload = try s.readBytes(size)
        let flags = UInt32(payload[0]) << 24 | UInt32(payload[1]) << 16 | UInt32(payload[2]) << 8 | UInt32(payload[3])
        guard config.options.shareClipboard else { return }
        if flags & ClipFlags.caps != 0 {
            extendedClipboard = true
            var w = MessageWriter()
            w.u32(ClipFlags.caps | ClipFlags.text | ClipFlags.request | ClipFlags.peek | ClipFlags.notify | ClipFlags.provide)
            w.u32(20 << 20)
            sendExtendedClipboard(w.bytes)
            if let pending = lock.withLock({ pendingClipboardText }) { sendClipboard(text: pending) }
        } else if flags & ClipFlags.request != 0, flags & ClipFlags.text != 0 {
            let text = lock.withLock { pendingClipboardText } ?? ""
            var body = MessageWriter()
            let utf8 = Array(text.replacingOccurrences(of: "\n", with: "\r\n").utf8) + [0]
            body.u32(UInt32(utf8.count))
            body.append(utf8)
            var w = MessageWriter()
            w.u32(ClipFlags.provide | ClipFlags.text)
            w.append(InflateStream.deflateWhole(body.bytes))
            sendExtendedClipboard(w.bytes)
        } else if flags & ClipFlags.peek != 0 {
            var w = MessageWriter()
            w.u32(ClipFlags.notify | (lock.withLock { pendingClipboardText } == nil ? 0 : ClipFlags.text))
            sendExtendedClipboard(w.bytes)
        } else if flags & ClipFlags.notify != 0, flags & ClipFlags.text != 0 {
            var w = MessageWriter()
            w.u32(ClipFlags.request | ClipFlags.text)
            sendExtendedClipboard(w.bytes)
        } else if flags & ClipFlags.provide != 0, flags & ClipFlags.text != 0 {
            guard let data = InflateStream.inflateWhole(Array(payload.dropFirst(4))), data.count >= 4 else { return }
            let len = Int(UInt32(data[0]) << 24 | UInt32(data[1]) << 16 | UInt32(data[2]) << 8 | UInt32(data[3]))
            let textBytes = data.dropFirst(4).prefix(len)
            let text = String(decoding: textBytes.prefix(while: { $0 != 0 }), as: UTF8.self)
            currentDelegate?.session(clipboardText: Self.normalizeNewlines(text))
        }
    }

    static func normalizeNewlines(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    private func sendExtendedClipboard(_ payload: [UInt8]) {
        var w = MessageWriter()
        w.u8(6); w.pad(3); w.s32(-Int32(payload.count)); w.append(payload)
        enqueue(w.bytes)
    }

    // MARK: Messages to the server

    private func enqueue(_ bytes: [UInt8]) {
        guard let s = lock.withLock({ ready ? socket : nil }) else { return }
        writeQueue.async {
            do { try s.write(bytes) } catch { s.close() }
        }
    }

    private func requestUpdate(incremental: Bool) throws(SessionError) {
        guard let s = lock.withLock({ socket }) else { return }
        let full = lock.withLock {
            let f = pendingFullUpdate
            pendingFullUpdate = false
            return f
        }
        let size = framebuffer.size
        var w = MessageWriter()
        w.u8(3); w.u8(incremental && !full ? 1 : 0); w.u16(0); w.u16(0)
        w.u16(UInt16(clamping: size.width)); w.u16(UInt16(clamping: size.height))
        let bytes = w.bytes
        writeQueue.async {
            do { try s.write(bytes) } catch { s.close() }
        }
    }

    public func send(keys: [KeyAction]) {
        guard !config.options.viewOnly, !keys.isEmpty else { return }
        let qemu = supportsQEMUKeys && config.options.keyboardMode == .keys
        var w = MessageWriter()
        for action in keys {
            guard case let .keysym(sym, down, scancode) = action else { continue }
            if qemu, let scancode {
                // QEMU extended key event: the physical key travels with the keysym.
                w.u8(255); w.u8(0); w.u16(down ? 1 : 0); w.u32(sym)
                w.u32(UInt32(scancode & 0x7F) | (scancode > 0x7F ? 0x80 : 0))
            } else {
                w.u8(4); w.u8(down ? 1 : 0); w.pad(2); w.u32(sym)
            }
        }
        enqueue(w.bytes)
    }

    public func sendPointer(x: Int, y: Int, buttons: PointerButtons) {
        guard !config.options.viewOnly else { return }
        lock.withLock { pointerButtons = buttons }
        let size = framebuffer.size
        var w = MessageWriter()
        w.u8(5); w.u8(buttons.rawValue)
        w.u16(UInt16(clamping: max(0, min(x, size.width - 1)))); w.u16(UInt16(clamping: max(0, min(y, size.height - 1))))
        enqueue(w.bytes)
    }

    public func sendScroll(x: Int, y: Int, deltaX: Double, deltaY: Double, buttons: PointerButtons) {
        guard !config.options.viewOnly else { return }
        let (stepsY, stepsX): (Int, Int) = lock.withLock {
            scrollY += deltaY
            scrollX += deltaX
            let sy = Int(scrollY.rounded(.towardZero)), sx = Int(scrollX.rounded(.towardZero))
            scrollY -= Double(sy)
            scrollX -= Double(sx)
            return (sy, sx)
        }
        guard stepsY != 0 || stepsX != 0 else { return }
        let size = framebuffer.size
        let px = UInt16(clamping: max(0, min(x, size.width - 1))), py = UInt16(clamping: max(0, min(y, size.height - 1)))
        var w = MessageWriter()
        func click(_ bit: UInt8, _ times: Int) {
            for _ in 0..<min(times, 20) {
                w.u8(5); w.u8(buttons.rawValue | bit); w.u16(px); w.u16(py)
                w.u8(5); w.u8(buttons.rawValue); w.u16(px); w.u16(py)
            }
        }
        if stepsY > 0 { click(1 << 4, stepsY) } else if stepsY < 0 { click(1 << 3, -stepsY) }
        if stepsX > 0 { click(1 << 6, stepsX) } else if stepsX < 0 { click(1 << 5, -stepsX) }
        enqueue(w.bytes)
    }

    public func sendClipboard(text: String) {
        guard config.options.shareClipboard, !config.options.viewOnly else { return }
        let extended = lock.withLock {
            pendingClipboardText = text
            return extendedClipboard
        }
        if extended {
            var w = MessageWriter()
            w.u32(ClipFlags.notify | ClipFlags.text)
            sendExtendedClipboard(w.bytes)
        } else {
            // Classic clipboard: Latin-1 only.
            let latin1 = text.replacingOccurrences(of: "\n", with: "\n").unicodeScalars.map { $0.value < 256 ? UInt8($0.value) : UInt8(ascii: "?") }
            var w = MessageWriter()
            w.u8(6); w.pad(3); w.u32(UInt32(latin1.count)); w.append(latin1)
            enqueue(w.bytes)
        }
    }

    public func requestDesktopSize(_ size: PixelSize, scale: Double) {
        guard lock.withLock({ supportsDesktopResize }), size.width >= 320, size.height >= 200 else { return }
        let id = screens.first?.id ?? 0
        var w = MessageWriter()
        w.u8(251); w.pad(1)
        w.u16(UInt16(clamping: size.width)); w.u16(UInt16(clamping: size.height))
        w.u8(1); w.pad(1)
        w.u32(id); w.u16(0); w.u16(0)
        w.u16(UInt16(clamping: size.width)); w.u16(UInt16(clamping: size.height)); w.u32(0)
        enqueue(w.bytes)
    }

    public func refresh() {
        lock.withLock { pendingFullUpdate = true }
        guard lock.withLock({ ready }) else { return }
        try? requestUpdate(incremental: false)
    }

    /// Bytes received so far (for the connection info panel).
    public var bytesReceived: Int { lock.withLock { socket?.bytesRead ?? 0 } }
}
