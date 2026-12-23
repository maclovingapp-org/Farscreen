import Foundation

/// The protocol a computer is reached with.
public enum RemoteProtocol: String, Codable, Sendable, CaseIterable, Identifiable {
    case vnc
    case rdp

    public var id: String { rawValue }
    public var defaultPort: Int { self == .vnc ? 5900 : 3389 }
    public var displayName: String { self == .vnc ? "VNC" : "RDP" }
}

/// The operating system on the other end. It decides key mapping and which keys the Keys menu offers.
public enum RemoteSystem: String, Codable, Sendable, CaseIterable, Identifiable {
    case mac
    case windows
    case linux
    case other

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .mac: "Mac"
        case .windows: "Windows"
        case .linux: "Linux"
        case .other: "Other"
        }
    }
}

/// How the remote screen fills the session window.
public enum ScalingMode: String, Codable, Sendable, CaseIterable, Identifiable {
    /// The whole remote screen, scaled to fit the window.
    case fit
    /// One remote pixel per screen pixel. Larger screens pan with the pointer.
    case actualSize
    /// Asks the remote computer to change its resolution to match the window.
    case resizeRemote

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .fit: "Fit to Window"
        case .actualSize: "Actual Size"
        case .resizeRemote: "Resize Remote to Window"
        }
    }
}

/// What the Mac's Command key does on Windows and Linux computers.
public enum CommandKeyMapping: String, Codable, Sendable, CaseIterable, Identifiable {
    /// ⌘C sends Control-C, so Mac shortcuts work as expected.
    case control
    /// Command is the Windows (Super) key.
    case windowsKey

    public var id: String { rawValue }
    public var displayName: String { self == .control ? "Control" : "Windows key" }
}

/// How typed text reaches the remote computer.
public enum KeyboardMode: String, Codable, Sendable, CaseIterable, Identifiable {
    /// Sends the characters your Mac's layout produces. Right for typing, whatever layout either side uses.
    case characters
    /// Sends physical key positions. Right for games and apps that read raw keys; both sides should use the same layout.
    case keys

    public var id: String { rawValue }
    public var displayName: String { self == .characters ? "Characters" : "Physical Keys" }
}

/// Picture quality for VNC (the JPEG quality and compression the server is asked for).
public enum PictureQuality: String, Codable, Sendable, CaseIterable, Identifiable {
    case best
    case balanced
    case fast

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .best: "Best"
        case .balanced: "Balanced"
        case .fast: "Fastest"
        }
    }
}

/// Per-computer session settings.
public struct SessionOptions: Codable, Hashable, Sendable {
    public var scaling: ScalingMode = .fit
    /// Use the Mac's full pixel resolution when resizing the remote desktop (sharp text on Retina displays).
    public var retinaResolution: Bool = true
    public var commandKey: CommandKeyMapping = .control
    public var keyboardMode: KeyboardMode = .characters
    /// Windows and Linux: Option is always Alt instead of typing the Mac's special characters.
    public var optionIsAlt: Bool = false
    /// In full screen, send shortcuts such as ⌘Tab and ⌘Q to the remote computer instead of this Mac.
    public var passShortcutsInFullScreen: Bool = true
    public var shareClipboard: Bool = true
    /// RDP only: play the remote computer's sound on this Mac.
    public var playRemoteAudio: Bool = true
    public var quality: PictureQuality = .balanced
    /// The remote display shown when the remote computer has several. `nil` shows all of them.
    public var displayID: UInt32?
    /// Watch only: no keyboard or pointer input is sent.
    public var viewOnly: Bool = false

    public init() {}

    public init(from decoder: Decoder) throws {
        // Every field is optional so older files keep working when new settings are added.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SessionOptions()
        scaling = try c.decodeIfPresent(ScalingMode.self, forKey: .scaling) ?? d.scaling
        retinaResolution = try c.decodeIfPresent(Bool.self, forKey: .retinaResolution) ?? d.retinaResolution
        commandKey = try c.decodeIfPresent(CommandKeyMapping.self, forKey: .commandKey) ?? d.commandKey
        keyboardMode = try c.decodeIfPresent(KeyboardMode.self, forKey: .keyboardMode) ?? d.keyboardMode
        optionIsAlt = try c.decodeIfPresent(Bool.self, forKey: .optionIsAlt) ?? d.optionIsAlt
        passShortcutsInFullScreen = try c.decodeIfPresent(Bool.self, forKey: .passShortcutsInFullScreen) ?? d.passShortcutsInFullScreen
        shareClipboard = try c.decodeIfPresent(Bool.self, forKey: .shareClipboard) ?? d.shareClipboard
        playRemoteAudio = try c.decodeIfPresent(Bool.self, forKey: .playRemoteAudio) ?? d.playRemoteAudio
        quality = try c.decodeIfPresent(PictureQuality.self, forKey: .quality) ?? d.quality
        displayID = try c.decodeIfPresent(UInt32.self, forKey: .displayID)
        viewOnly = try c.decodeIfPresent(Bool.self, forKey: .viewOnly) ?? d.viewOnly
    }
}

/// Where a computer found on the local network can be reached (a Bonjour service).
public struct BonjourService: Codable, Hashable, Sendable {
    public var name: String
    public var type: String
    public var domain: String

    public init(name: String, type: String, domain: String = "local.") {
        self.name = name
        self.type = type
        self.domain = domain
    }
}

/// A saved computer in the library.
public struct Computer: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    /// Host name or IP address. For computers found on the local network this is the last resolved address.
    public var host: String
    /// `nil` uses the protocol's standard port.
    public var port: Int?
    public var remoteProtocol: RemoteProtocol
    public var system: RemoteSystem
    /// The user name for Screen Sharing sign-in and RDP. The password is in the Keychain, never here.
    public var username: String
    /// RDP only: the Windows domain, if any.
    public var domain: String
    /// The group the computer belongs to, `nil` for none.
    public var group: String?
    public var options: SessionOptions
    public var bonjour: BonjourService?
    public var createdAt: Date
    public var lastConnectedAt: Date?

    public init(
        id: UUID = UUID(), name: String, host: String, port: Int? = nil,
        remoteProtocol: RemoteProtocol, system: RemoteSystem, username: String = "", domain: String = "",
        group: String? = nil, options: SessionOptions = SessionOptions(), bonjour: BonjourService? = nil,
        createdAt: Date = Date(), lastConnectedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.host = host
        self.port = port
        self.remoteProtocol = remoteProtocol
        self.system = system
        self.username = username
        self.domain = domain
        self.group = group
        self.options = options
        self.bonjour = bonjour
        self.createdAt = createdAt
        self.lastConnectedAt = lastConnectedAt
    }

    public var effectivePort: Int { port ?? remoteProtocol.defaultPort }

    /// "host" or "host:port" when the port isn't the standard one. IPv6 addresses get brackets with a port.
    public var displayAddress: String {
        guard let port, port != remoteProtocol.defaultPort else { return host }
        return host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"
    }

    enum CodingKeys: String, CodingKey {
        case id, name, host, port, remoteProtocol = "protocol", system, username, domain, group, options, bonjour
        case createdAt, lastConnectedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        host = try c.decode(String.self, forKey: .host)
        port = try c.decodeIfPresent(Int.self, forKey: .port)
        remoteProtocol = try c.decode(RemoteProtocol.self, forKey: .remoteProtocol)
        system = try c.decodeIfPresent(RemoteSystem.self, forKey: .system) ?? .other
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        domain = try c.decodeIfPresent(String.self, forKey: .domain) ?? ""
        group = try c.decodeIfPresent(String.self, forKey: .group)
        options = try c.decodeIfPresent(SessionOptions.self, forKey: .options) ?? SessionOptions()
        bonjour = try c.decodeIfPresent(BonjourService.self, forKey: .bonjour)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        lastConnectedAt = try c.decodeIfPresent(Date.self, forKey: .lastConnectedAt)
    }
}
