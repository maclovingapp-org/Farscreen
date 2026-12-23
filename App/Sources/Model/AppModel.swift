import AppKit
import FarscreenCore
import Observation
import os

/// App-wide preferences (small values in UserDefaults).
@MainActor @Observable
final class Preferences {
    private let defaults: UserDefaults

    var saveScreenshots: Bool { didSet { defaults.set(saveScreenshots, forKey: "saveScreenshots") } }
    var pinchToZoom: Bool { didSet { defaults.set(pinchToZoom, forKey: "pinchToZoom") } }
    var lookForNearby: Bool { didSet { defaults.set(lookForNearby, forKey: "lookForNearby") } }
    var textSize: Double {
        didSet {
            defaults.set(textSize, forKey: "textSize")
            TextSize.factor = textSize
        }
    }
    /// Defaults for new computers.
    var defaultScaling: ScalingMode { didSet { defaults.set(defaultScaling.rawValue, forKey: "defaultScaling") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: ["saveScreenshots": true, "pinchToZoom": true, "lookForNearby": false, "textSize": 1.0])
        saveScreenshots = defaults.bool(forKey: "saveScreenshots")
        pinchToZoom = defaults.bool(forKey: "pinchToZoom")
        lookForNearby = defaults.bool(forKey: "lookForNearby")
        textSize = defaults.double(forKey: "textSize")
        defaultScaling = ScalingMode(rawValue: defaults.string(forKey: "defaultScaling") ?? "") ?? .fit
        TextSize.factor = textSize
    }
}

/// The library of computers and everything the windows share.
@MainActor @Observable
final class AppModel {
    private(set) var library = LibraryDocument()
    /// A problem reading the library file, shown as a notice in the library window.
    private(set) var libraryProblem: String?
    /// The library file is from a newer Farscreen: nothing is saved over it.
    private(set) var isReadOnly = false

    let paths: FarscreenPaths
    let credentials: CredentialStore
    let identities: KnownIdentityStore
    let screenshots: ScreenshotStore
    let discovery: Discovery
    let preferences: Preferences
    let connectivity = Connectivity()
    let isFixture: Bool
    private let file: VersionedFile<LibraryDocument>
    private var saveTask: Task<Void, Never>?
    private(set) var sessions: [UUID: SessionController] = [:]
    /// Bumped when a screenshot changes, so tiles reload.
    private(set) var screenshotRevision = 0
    nonisolated private static let log = Logger(subsystem: "com.macloving.farscreen", category: "library")

    static let keychainGroup = "YOURTEAMID.com.macloving.farscreen"

    init(paths: FarscreenPaths, credentials: CredentialStore, preferences: Preferences, isFixture: Bool) {
        self.paths = paths
        self.credentials = credentials
        self.preferences = preferences
        self.isFixture = isFixture
        identities = KnownIdentityStore(url: paths.identities)
        screenshots = ScreenshotStore(directory: paths.screenshots)
        discovery = Discovery(isFixture: isFixture)
        file = VersionedFile(url: paths.library, currentVersion: LibraryDocument.fileVersion)
        load()
        if let problem = identities.loadProblem { libraryProblem = [libraryProblem, problem].compactMap { $0 }.joined(separator: " ") }
        if preferences.lookForNearby { discovery.start() }
    }

    static func makeDefault() -> AppModel {
        #if DEBUG
        if FixtureMode.isOn { return FixtureMode.makeModel() }
        if DebugSmoke.spec != nil { return DebugSmoke.makeModel() }
        #endif
        return AppModel(paths: .applicationSupport(), credentials: KeychainCredentialStore(accessGroup: keychainGroup),
                        preferences: Preferences(), isFixture: false)
    }

    // MARK: Loading and saving

    private func load() {
        switch file.load() {
        case let .loaded(doc):
            library = doc
        case .missing:
            library = LibraryDocument()
        case let .damaged(aside):
            library = LibraryDocument()
            libraryProblem = "Your library couldn’t be read, so Farscreen started a new one. The old file was kept"
                + (aside.map { " as “\($0.lastPathComponent)”." } ?? ".")
        case .newerFormat:
            isReadOnly = true
            libraryProblem = "This library was saved by a newer version of Farscreen. Update Farscreen to change it."
        }
    }

    /// Writes the library soon (changes come in bursts), off the main thread, atomically.
    private func scheduleSave() {
        guard !isReadOnly else { return }
        saveTask?.cancel()
        let snapshot = library
        let file = self.file
        saveTask = Task.detached(priority: .utility) {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            do { try file.save(snapshot) } catch { AppModel.log.error("Saving the library failed") }
        }
    }

    /// Saves now (on quit).
    func flush() {
        guard !isReadOnly else { return }
        saveTask?.cancel()
        try? file.save(library)
    }

    // MARK: Editing

    func computer(_ id: UUID) -> Computer? { library.computers.first { $0.id == id } }

    func add(_ computer: Computer, password: String?) {
        library.computers.append(computer)
        if let g = computer.group, !g.isEmpty, !library.groups.contains(g) { library.groups.append(g) }
        storePassword(password, for: computer.id)
        scheduleSave()
    }

    func update(_ computer: Computer, password: String? = nil) {
        guard let i = library.computers.firstIndex(where: { $0.id == computer.id }) else { return }
        library.computers[i] = computer
        if let g = computer.group, !g.isEmpty, !library.groups.contains(g) { library.groups.append(g) }
        if let password { storePassword(password, for: computer.id) }
        sessions[computer.id]?.computerChanged(computer)
        scheduleSave()
    }

    /// Removes computers, with undo. Passwords and screenshots go only when the undo can no longer bring them back
    /// (on quit), so undo restores everything.
    func remove(_ ids: Set<UUID>, undoManager: UndoManager?) {
        let removed = library.computers.enumerated().filter { ids.contains($0.element.id) }
        guard !removed.isEmpty else { return }
        library.computers.removeAll { ids.contains($0.id) }
        pendingRemoval.formUnion(ids)
        scheduleSave()
        undoManager?.registerUndo(withTarget: self) { model in
            for (index, computer) in removed.sorted(by: { $0.offset < $1.offset }) {
                model.library.computers.insert(computer, at: min(index, model.library.computers.count))
                model.pendingRemoval.remove(computer.id)
            }
            model.scheduleSave()
            undoManager?.registerUndo(withTarget: model) { $0.remove(ids, undoManager: undoManager) }
        }
        undoManager?.setActionName(removed.count == 1 ? "Remove Computer" : "Remove Computers")
    }

    private var pendingRemoval: Set<UUID> = []

    /// Deletes the passwords and screenshots of computers removed this session (called on quit).
    func purgeRemoved() {
        for id in pendingRemoval {
            try? credentials.removePassword(for: id)
            screenshots.remove(id)
        }
        pendingRemoval.removeAll()
    }

    func duplicate(_ id: UUID) -> Computer? {
        guard var copy = computer(id) else { return nil }
        copy.id = UUID()
        copy.name += " copy"
        copy.lastConnectedAt = nil
        copy.createdAt = Date()
        library.computers.append(copy)
        if let pw = try? credentials.password(for: id) { storePassword(pw, for: copy.id) }
        scheduleSave()
        return copy
    }

    func addGroup(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !library.groups.contains(name) else { return }
        library.groups.append(name)
        scheduleSave()
    }

    func renameGroup(_ old: String, to new: String) {
        library.renameGroup(old, to: new)
        scheduleSave()
    }

    func removeGroup(_ name: String) {
        library.removeGroup(name)
        scheduleSave()
    }

    func move(_ ids: Set<UUID>, toGroup group: String?) {
        for i in library.computers.indices where ids.contains(library.computers[i].id) {
            library.computers[i].group = group
        }
        if let group, !library.groups.contains(group) { library.groups.append(group) }
        scheduleSave()
    }

    func noteConnected(_ id: UUID, username: String?) {
        guard let i = library.computers.firstIndex(where: { $0.id == id }) else { return }
        library.computers[i].lastConnectedAt = Date()
        if let username, !username.isEmpty { library.computers[i].username = username }
        scheduleSave()
    }

    func storePassword(_ password: String?, for id: UUID) {
        guard let password else { return }
        do {
            if password.isEmpty { try credentials.removePassword(for: id) } else { try credentials.setPassword(password, for: id) }
        } catch {
            libraryProblem = (error as? LocalizedError)?.errorDescription ?? "The Keychain couldn’t save the password."
        }
    }

    func hasPassword(_ id: UUID) -> Bool { ((try? credentials.password(for: id)) ?? nil) != nil }

    func dismissProblem() { libraryProblem = nil }

    // MARK: Screenshots

    func screenshotSaved(for id: UUID) { screenshotRevision += 1 }

    func clearScreenshots() {
        screenshots.removeAll()
        screenshotRevision += 1
    }

    // MARK: Sessions

    func session(for id: UUID) -> SessionController? {
        if let s = sessions[id] { return s }
        guard let computer = computer(id) else { return nil }
        let s = SessionController(computer: computer, model: self)
        sessions[id] = s
        return s
    }

    func sessionClosed(_ id: UUID) {
        sessions[id]?.close()
        sessions[id] = nil
    }

    var connectedCount: Int { sessions.values.filter { $0.phase == .connected }.count }

    /// After the first connection, look for nearby computers too (the local network prompt has been seen).
    func noteFirstConnection() {
        if !preferences.lookForNearby {
            preferences.lookForNearby = true
            discovery.start()
        }
    }
}
