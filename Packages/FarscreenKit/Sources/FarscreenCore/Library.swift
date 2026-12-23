import Foundation

/// Everything in the library file: the saved computers and the order of groups.
public struct LibraryDocument: Codable, Hashable, Sendable {
    public var computers: [Computer]
    public var groups: [String]

    public init(computers: [Computer] = [], groups: [String] = []) {
        self.computers = computers
        self.groups = groups
    }

    /// Groups in their saved order, followed by any a computer uses that the list doesn't name yet.
    public var allGroups: [String] {
        var result = groups
        for computer in computers {
            if let g = computer.group, !g.isEmpty, !result.contains(g) { result.append(g) }
        }
        return result
    }

    /// Computers whose name, address, user name or group contains every word of `query`.
    public func search(_ query: String, group: String? = nil) -> [Computer] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        return computers.filter { computer in
            if let group, computer.group != group { return false }
            guard !words.isEmpty else { return true }
            let haystack = [computer.name, computer.host, computer.username, computer.group ?? "",
                            computer.system.displayName, computer.remoteProtocol.displayName]
                .joined(separator: " ").lowercased()
            return words.allSatisfy { haystack.contains($0) }
        }
    }

    public mutating func renameGroup(_ old: String, to new: String) {
        let new = new.trimmingCharacters(in: .whitespaces)
        guard !new.isEmpty else { return }
        for i in computers.indices where computers[i].group == old { computers[i].group = new }
        if let i = groups.firstIndex(of: old) {
            if groups.contains(new) { groups.remove(at: i) } else { groups[i] = new }
        } else if !groups.contains(new) {
            groups.append(new)
        }
    }

    /// Removes a group. Its computers stay in the library without a group.
    public mutating func removeGroup(_ name: String) {
        groups.removeAll { $0 == name }
        for i in computers.indices where computers[i].group == name { computers[i].group = nil }
    }

    public static let fileVersion = 1
}

/// Where Farscreen keeps its files (inside the app's sandbox container).
public struct FarscreenPaths: Sendable {
    public let root: URL

    public init(root: URL) { self.root = root }

    public static func applicationSupport() -> FarscreenPaths {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return FarscreenPaths(root: base.appendingPathComponent("Farscreen", isDirectory: true))
    }

    public var library: URL { root.appendingPathComponent("Library.json") }
    public var identities: URL { root.appendingPathComponent("Server Identities.json") }
    public var screenshots: URL { root.appendingPathComponent("Screenshots", isDirectory: true) }
}
