import Foundation

/// What happened when a versioned JSON file was read.
public enum FileLoadOutcome<Value: Sendable>: Sendable {
    /// The file was read.
    case loaded(Value)
    /// There was no file yet.
    case missing
    /// The file could not be read. It was moved aside to `setAside` and an empty value is used.
    case damaged(setAside: URL?)
    /// The file was written by a newer Farscreen. It is left untouched and nothing is saved over it.
    case newerFormat(version: Int)
}

/// A small JSON document with a format version, written atomically.
///
/// - A damaged file is moved aside (never silently discarded) and reported.
/// - A file from a newer format is refused, not modified.
public struct VersionedFile<Value: Codable & Sendable>: Sendable {
    public let url: URL
    public let currentVersion: Int

    public init(url: URL, currentVersion: Int) {
        self.url = url
        self.currentVersion = currentVersion
    }

    private struct Envelope: Codable {
        var format: Int
        var value: Value
    }

    private struct VersionOnly: Decodable {
        var format: Int
    }

    public func load() -> FileLoadOutcome<Value> {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return .missing
        } catch {
            return .damaged(setAside: setAside())
        }
        let decoder = JSONDecoder()
        guard let version = try? decoder.decode(VersionOnly.self, from: data) else {
            return .damaged(setAside: setAside())
        }
        if version.format > currentVersion { return .newerFormat(version: version.format) }
        do {
            return .loaded(try decoder.decode(Envelope.self, from: data).value)
        } catch {
            return .damaged(setAside: setAside())
        }
    }

    public func save(_ value: Value) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(Envelope(format: currentVersion, value: value))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic])
    }

    private func setAside() -> URL? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let name = url.deletingPathExtension().lastPathComponent
            + ".damaged-\(formatter.string(from: Date())).\(url.pathExtension)"
        let destination = url.deletingLastPathComponent().appendingPathComponent(name)
        do {
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        } catch {
            return nil
        }
    }
}
