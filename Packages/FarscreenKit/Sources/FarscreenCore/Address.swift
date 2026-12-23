import Foundation

/// A parsed "where to connect" entry: `host`, `host:port`, `[ipv6]:port`, `vnc://user@host:port`,
/// `rdp://host`, or a VNC display number such as `host:1` (port 5901).
public struct ParsedAddress: Equatable, Sendable {
    public var host: String
    public var port: Int?
    public var remoteProtocol: RemoteProtocol?
    public var username: String?

    public init(host: String, port: Int? = nil, remoteProtocol: RemoteProtocol? = nil, username: String? = nil) {
        self.host = host
        self.port = port
        self.remoteProtocol = remoteProtocol
        self.username = username
    }
}

public enum AddressParser {
    public enum Failure: Error, Equatable, Sendable {
        case empty
        case invalidPort
        case invalidHost
    }

    public static func parse(_ text: String, assuming proto: RemoteProtocol? = nil) throws(Failure) -> ParsedAddress {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { throw .empty }
        var result = ParsedAddress(host: "")

        let lower = s.lowercased()
        for (scheme, p) in [("vnc://", RemoteProtocol.vnc), ("rdp://", .rdp)] where lower.hasPrefix(scheme) {
            result.remoteProtocol = p
            s.removeFirst(scheme.count)
        }
        if lower.hasPrefix("ms-rd:") || lower.hasPrefix("ssh://") { throw .invalidHost }
        if let slash = s.firstIndex(of: "/") { s = String(s[..<slash]) }
        if let at = s.lastIndex(of: "@") {
            let user = String(s[..<at]).removingPercentEncoding ?? String(s[..<at])
            if !user.isEmpty { result.username = user }
            s = String(s[s.index(after: at)...])
        }
        let effectiveProtocol = result.remoteProtocol ?? proto

        if s.hasPrefix("[") {
            guard let close = s.firstIndex(of: "]") else { throw .invalidHost }
            result.host = String(s[s.index(after: s.startIndex)..<close])
            let rest = s[s.index(after: close)...]
            if rest.hasPrefix(":") {
                result.port = try port(String(rest.dropFirst()), proto: effectiveProtocol)
            } else if !rest.isEmpty {
                throw .invalidHost
            }
        } else if s.filter({ $0 == ":" }).count == 1, let colon = s.firstIndex(of: ":") {
            result.host = String(s[..<colon])
            result.port = try port(String(s[s.index(after: colon)...]), proto: effectiveProtocol)
        } else {
            // A bare IPv6 address (several colons) or a plain host name.
            result.host = s
        }
        guard isPlausibleHost(result.host) else { throw .invalidHost }
        return result
    }

    private static func port(_ text: String, proto: RemoteProtocol?) throws(Failure) -> Int {
        guard let n = Int(text), n > 0, n <= 65535 else { throw .invalidPort }
        // VNC display numbers: host:0 … host:99 mean port 5900 + n.
        if proto != .rdp, n < 100 { return 5900 + n }
        return n
    }

    static func isPlausibleHost(_ host: String) -> Bool {
        guard !host.isEmpty, host.count <= 253 else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_:%"))
        return host.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
}
