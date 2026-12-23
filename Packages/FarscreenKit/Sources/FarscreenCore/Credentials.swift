import Foundation
import Security

/// A user name and password for one connection.
public struct Credentials: Hashable, Sendable {
    public var username: String
    public var password: String
    public var domain: String

    public init(username: String, password: String, domain: String = "") {
        self.username = username
        self.password = password
        self.domain = domain
    }
}

public enum CredentialStoreError: Error, Equatable, Sendable, LocalizedError {
    case keychain(OSStatus)

    public var errorDescription: String? {
        switch self {
        case let .keychain(status):
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "Error \(status)"
            return "The Keychain couldn’t save the password. \(message)"
        }
    }
}

/// Saved passwords, one per computer. Passwords live only here, never in the library file or logs.
public protocol CredentialStore: Sendable {
    func password(for computer: UUID) throws -> String?
    func setPassword(_ password: String, for computer: UUID) throws
    func removePassword(for computer: UUID) throws
}

/// Passwords in the data protection Keychain, in Farscreen's own access group.
public struct KeychainCredentialStore: CredentialStore {
    public static let service = "com.macloving.farscreen.password"
    let accessGroup: String?

    /// `accessGroup` is Farscreen's own group ("YOURTEAMID.com.macloving.farscreen"), so the password is never
    /// in the group Macloving apps share.
    public init(accessGroup: String?) {
        self.accessGroup = accessGroup
    }

    private func query(_ id: UUID) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: id.uuidString,
            kSecUseDataProtectionKeychain as String: true,
        ]
        if let accessGroup { q[kSecAttrAccessGroup as String] = accessGroup }
        return q
    }

    public func password(for computer: UUID) throws -> String? {
        var q = query(computer)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw CredentialStoreError.keychain(status) }
        return String(data: data, encoding: .utf8)
    }

    public func setPassword(_ password: String, for computer: UUID) throws {
        let data = Data(password.utf8)
        let status = SecItemUpdate(query(computer) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = query(computer)
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            q[kSecAttrLabel as String] = "Farscreen"
            let add = SecItemAdd(q as CFDictionary, nil)
            guard add == errSecSuccess else { throw CredentialStoreError.keychain(add) }
        } else if status != errSecSuccess {
            throw CredentialStoreError.keychain(status)
        }
    }

    public func removePassword(for computer: UUID) throws {
        let status = SecItemDelete(query(computer) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw CredentialStoreError.keychain(status) }
    }
}

/// Passwords in memory only (tests, previews and the Debug fixture mode).
public final class MemoryCredentialStore: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var passwords: [UUID: String] = [:]

    public init(_ initial: [UUID: String] = [:]) { passwords = initial }

    public func password(for computer: UUID) throws -> String? { lock.withLock { passwords[computer] } }
    public func setPassword(_ password: String, for computer: UUID) throws { lock.withLock { passwords[computer] = password } }
    public func removePassword(for computer: UUID) throws { lock.withLock { _ = passwords.removeValue(forKey: computer) } }
}
