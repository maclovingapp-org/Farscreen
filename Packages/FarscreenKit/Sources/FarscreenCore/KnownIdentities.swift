import CryptoKit
import Foundation

/// What a server proved about itself.
public enum IdentityKind: String, Codable, Sendable {
    /// An RDP server's TLS certificate.
    case tlsCertificate
    /// A VNC server's public key (RSA-AES security).
    case publicKey
}

/// A server identity the person has accepted.
public struct KnownIdentity: Codable, Hashable, Sendable, Identifiable {
    public var id: String { endpoint }
    /// "rdp://host:port" or "vnc://host:port".
    public var endpoint: String
    public var kind: IdentityKind
    /// SHA-256 of the DER certificate or public key, as hex pairs separated by colons.
    public var fingerprint: String
    public var subject: String?
    public var issuer: String?
    public var firstAccepted: Date
    public var lastSeen: Date

    public init(endpoint: String, kind: IdentityKind, fingerprint: String, subject: String? = nil, issuer: String? = nil,
                firstAccepted: Date = Date(), lastSeen: Date = Date()) {
        self.endpoint = endpoint
        self.kind = kind
        self.fingerprint = fingerprint
        self.subject = subject
        self.issuer = issuer
        self.firstAccepted = firstAccepted
        self.lastSeen = lastSeen
    }
}

/// An identity presented by a server during a connection.
public struct PresentedIdentity: Hashable, Sendable {
    public var endpoint: String
    public var kind: IdentityKind
    public var fingerprint: String
    public var subject: String?
    public var issuer: String?
    /// True when the operating system's trust store already trusts the certificate (a CA-issued certificate).
    public var isSystemTrusted: Bool

    public init(endpoint: String, kind: IdentityKind, fingerprint: String, subject: String? = nil, issuer: String? = nil,
                isSystemTrusted: Bool = false) {
        self.endpoint = endpoint
        self.kind = kind
        self.fingerprint = fingerprint
        self.subject = subject
        self.issuer = issuer
        self.isSystemTrusted = isSystemTrusted
    }

    public static func endpoint(_ proto: RemoteProtocol, host: String, port: Int) -> String {
        "\(proto.rawValue)://\(host.lowercased()):\(port)"
    }

    public static func fingerprint(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02X", $0) }.joined(separator: ":")
    }
}

/// The result of checking a presented identity against the remembered ones.
public enum IdentityCheck: Equatable, Sendable {
    /// Seen and accepted before: connect without asking.
    case trusted
    /// First connection to this server: ask before trusting it.
    case unknown
    /// The server's identity changed since it was accepted: warn, and never accept silently.
    case changed(previous: KnownIdentity)
}

/// Remembers accepted server identities, like SSH's known_hosts. Thread-safe.
public final class KnownIdentityStore: @unchecked Sendable {
    private let lock = NSLock()
    private var identities: [String: KnownIdentity] = [:]
    private let file: VersionedFile<[KnownIdentity]>?
    public private(set) var loadProblem: String?

    /// `url == nil` keeps everything in memory (tests and previews).
    public init(url: URL?) {
        if let url {
            let file = VersionedFile<[KnownIdentity]>(url: url, currentVersion: 1)
            self.file = file
            switch file.load() {
            case let .loaded(list):
                identities = Dictionary(list.map { ($0.endpoint, $0) }, uniquingKeysWith: { a, _ in a })
            case .missing:
                break
            case let .damaged(aside):
                loadProblem = "The list of server identities was damaged and was set aside"
                    + (aside.map { " as “\($0.lastPathComponent)”." } ?? ".")
            case .newerFormat:
                loadProblem = "The list of server identities was saved by a newer version of Farscreen."
            }
        } else {
            file = nil
        }
    }

    public var all: [KnownIdentity] {
        lock.withLock { identities.values.sorted { $0.endpoint < $1.endpoint } }
    }

    public func check(_ presented: PresentedIdentity) -> IdentityCheck {
        lock.withLock {
            guard let known = identities[presented.endpoint] else { return .unknown }
            return known.fingerprint == presented.fingerprint && known.kind == presented.kind ? .trusted : .changed(previous: known)
        }
    }

    /// Accepts and remembers `presented`, replacing any earlier identity for the same server.
    public func trust(_ presented: PresentedIdentity, at date: Date = Date()) {
        lock.withLock {
            let first = identities[presented.endpoint].flatMap { $0.fingerprint == presented.fingerprint ? $0.firstAccepted : nil }
            identities[presented.endpoint] = KnownIdentity(
                endpoint: presented.endpoint, kind: presented.kind, fingerprint: presented.fingerprint,
                subject: presented.subject, issuer: presented.issuer, firstAccepted: first ?? date, lastSeen: date
            )
        }
        persist()
    }

    public func noteSeen(_ endpoint: String, at date: Date = Date()) {
        lock.withLock { identities[endpoint]?.lastSeen = date }
        persist()
    }

    public func forget(_ endpoint: String) {
        lock.withLock { _ = identities.removeValue(forKey: endpoint) }
        persist()
    }

    public func forgetAll() {
        lock.withLock { identities.removeAll() }
        persist()
    }

    private func persist() {
        guard let file, loadProblem?.contains("newer") != true else { return }
        let snapshot = all
        try? file.save(snapshot)
    }
}
