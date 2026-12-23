import CommonCrypto
import Darwin
@testable import FarscreenVNC
import Foundation

/// A scripted RFB server on 127.0.0.1 for testing the client: it runs a handshake, sends a prepared
/// framebuffer update and records what the client sends back.
final class FakeRFBServer: @unchecked Sendable {
    enum Security { case none, vnc(password: String), ard(user: String, password: String), only(UInt8) }

    let listenFD: Int32
    let port: Int
    let security: Security
    let version: String
    let width: Int, height: Int
    var updateBytes: [UInt8] = []
    var afterUpdate: [UInt8] = []
    let lock = NSLock()
    var received: [UInt8] = []
    var encodings: [Int32] = []
    var authenticatedUser: String?
    var authResult: Bool?
    private var clientFD: Int32 = -1
    let done = DispatchSemaphore(value: 0)

    init(security: Security, version: String = "RFB 003.008\n", width: Int = 64, height: Int = 48) {
        self.security = security
        self.version = version
        self.width = width
        self.height = height
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        listenFD = fd
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        addr.sin_port = 0
        _ = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        listen(fd, 1)
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) } }
        port = Int(UInt16(bigEndian: addr.sin_port))
    }

    func start() {
        Thread { self.serve() }.start()
    }

    func close() {
        if clientFD >= 0 { shutdown(clientFD, SHUT_RDWR); Darwin.close(clientFD) }
        Darwin.close(listenFD)
    }

    // MARK: I/O

    private func send(_ bytes: [UInt8]) {
        var sent = 0
        while sent < bytes.count {
            let n = bytes.withUnsafeBytes { write(clientFD, $0.baseAddress! + sent, bytes.count - sent) }
            if n <= 0 { return }
            sent += n
        }
    }

    private func recv(_ n: Int) -> [UInt8]? {
        var out = [UInt8](repeating: 0, count: n)
        var got = 0
        while got < n {
            let r = out.withUnsafeMutableBytes { read(clientFD, $0.baseAddress! + got, n - got) }
            if r <= 0 { return nil }
            got += r
        }
        return out
    }

    private func serve() {
        clientFD = accept(listenFD, nil, nil)
        defer { done.signal() }
        guard clientFD >= 0 else { return }
        send(Array(version.utf8))
        guard let clientVersion = recv(12), String(decoding: clientVersion, as: UTF8.self).hasPrefix("RFB 003.") else { return }
        let types: [UInt8] = switch security {
        case .none: [1]
        case .vnc: [2]
        case .ard: [30, 2]
        case let .only(t): [t]
        }
        send([UInt8(types.count)] + types)
        guard let chosen = recv(1)?.first else { return }
        var ok = true
        switch (security, chosen) {
        case (.none, 1): break
        case let (.vnc(password), 2):
            let challenge = Array("0123456789abcdef".utf8)
            send(challenge)
            ok = recv(16) == RFBCrypto.vncResponse(challenge: challenge, password: password)
        case let (.ard(user, password), 30):
            ok = ardServer(user: user, password: password)
        default:
            return
        }
        lock.withLock { authResult = ok }
        if !ok {
            let reason = Array("Authentication failed".utf8)
            send([0, 0, 0, 1] + be32(UInt32(reason.count)) + reason)
            return
        }
        send([0, 0, 0, 0])
        guard recv(1) != nil else { return } // ClientInit
        let name = Array("Test Desktop".utf8)
        var serverInit = be16(UInt16(width)) + be16(UInt16(height))
        serverInit += [32, 24, 0, 1, 0, 255, 0, 255, 0, 255, 16, 8, 0, 0, 0, 0]
        serverInit += be32(UInt32(name.count)) + name
        send(serverInit)
        // SetPixelFormat (20) + SetEncodings
        guard recv(20) != nil, let head = recv(4) else { return }
        let count = Int(head[2]) << 8 | Int(head[3])
        guard let list = recv(count * 4) else { return }
        lock.withLock {
            encodings = (0..<count).map { i in Int32(bitPattern: UInt32(list[i * 4]) << 24 | UInt32(list[i * 4 + 1]) << 16 | UInt32(list[i * 4 + 2]) << 8 | UInt32(list[i * 4 + 3])) }
        }
        guard recv(10) != nil else { return } // first FramebufferUpdateRequest
        send(updateBytes)
        send(afterUpdate)
        // Record everything else the client sends.
        while let b = recv(1) {
            lock.withLock { received += b }
        }
    }

    private func ardServer(user: String, password: String) -> Bool {
        let p = hexBytes("FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7EDEE386BFB5A899FA5AE9F24117C4B1FE649286651ECE65381FFFFFFFFFFFFFFFF")
        let priv = RFBCrypto.random(64)
        let pub = BigNumber.fixed(BigNumber.modPow(base: [2], exponent: priv, modulus: p)!, length: p.count)
        send([0, 2] + be16(UInt16(p.count)) + p + pub)
        guard let cipher = recv(128), let clientPub = recv(p.count) else { return false }
        let shared = BigNumber.fixed(BigNumber.modPow(base: clientPub, exponent: priv, modulus: p)!, length: p.count)
        let key = RFBCrypto.md5(shared)
        var plain = [UInt8](repeating: 0, count: 128 + 16)
        var moved = 0
        CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES128), CCOptions(kCCOptionECBMode), key, 16, nil, cipher, 128, &plain, plain.count, &moved)
        let u = String(decoding: plain[0..<64].prefix(while: { $0 != 0 }), as: UTF8.self)
        let pw = String(decoding: plain[64..<128].prefix(while: { $0 != 0 }), as: UTF8.self)
        lock.withLock { authenticatedUser = u }
        return u == user && pw == password
    }
}

func be16(_ v: UInt16) -> [UInt8] { [UInt8(v >> 8), UInt8(v & 0xFF)] }
func be32(_ v: UInt32) -> [UInt8] { [UInt8(v >> 24), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)] }
func bes32(_ v: Int32) -> [UInt8] { be32(UInt32(bitPattern: v)) }

/// Builds FramebufferUpdate messages.
struct UpdateBuilder {
    var rects: [[UInt8]] = []

    mutating func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ encoding: Int32, _ body: [UInt8]) {
        rects.append(be16(UInt16(x)) + be16(UInt16(y)) + be16(UInt16(w)) + be16(UInt16(h)) + bes32(encoding) + body)
    }

    var bytes: [UInt8] { [0, 0] + be16(UInt16(rects.count)) + rects.flatMap { $0 } }

    /// 32-bit little-endian pixel B, G, R, X.
    static func pixel(r: UInt8, g: UInt8, b: UInt8) -> [UInt8] { [b, g, r, 0] }
}
