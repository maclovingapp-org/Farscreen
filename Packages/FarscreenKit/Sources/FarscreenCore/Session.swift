import Foundation

/// A display on the remote computer, in framebuffer pixels.
public struct RemoteScreen: Hashable, Sendable, Identifiable {
    public var id: UInt32
    public var rect: PixelRect

    public init(id: UInt32, rect: PixelRect) {
        self.id = id
        self.rect = rect
    }
}

/// The remote pointer's look.
public struct CursorImage: Sendable, Equatable {
    /// RGBA, premultiplied, tightly packed.
    public var rgba: Data
    public var width: Int
    public var height: Int
    public var hotX: Int
    public var hotY: Int

    public init(rgba: Data, width: Int, height: Int, hotX: Int, hotY: Int) {
        self.rgba = rgba
        self.width = width
        self.height = height
        self.hotX = hotX
        self.hotY = hotY
    }
}

/// Mouse buttons, as a bit mask (VNC's layout).
public struct PointerButtons: OptionSet, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let left = PointerButtons(rawValue: 1 << 0)
    public static let middle = PointerButtons(rawValue: 1 << 1)
    public static let right = PointerButtons(rawValue: 1 << 2)
    public static let back = PointerButtons(rawValue: 1 << 7)
}

/// What a session can do once connected.
public struct SessionCapabilities: Hashable, Sendable {
    /// The remote desktop can be resized to the window.
    public var canResizeDesktop: Bool
    public var hasAudio: Bool
    public var hasClipboard: Bool
    /// The server's identity can be verified (a certificate or key).
    public var verifiesIdentity: Bool
    /// The connection is encrypted.
    public var isEncrypted: Bool
    /// The server is a Mac's built-in Screen Sharing.
    public var isAppleScreenSharing: Bool
    /// The name the server gives its desktop.
    public var desktopName: String

    public init(canResizeDesktop: Bool = false, hasAudio: Bool = false, hasClipboard: Bool = false,
                verifiesIdentity: Bool = false, isEncrypted: Bool = false, isAppleScreenSharing: Bool = false,
                desktopName: String = "") {
        self.canResizeDesktop = canResizeDesktop
        self.hasAudio = hasAudio
        self.hasClipboard = hasClipboard
        self.verifiesIdentity = verifiesIdentity
        self.isEncrypted = isEncrypted
        self.isAppleScreenSharing = isAppleScreenSharing
        self.desktopName = desktopName
    }
}

/// Why a session stopped.
public enum SessionError: Error, Equatable, Sendable {
    case hostNotFound
    case connectionRefused
    case timedOut
    case networkLost
    case serverClosed
    case authenticationFailed(String?)
    case credentialsRequired
    case unsupportedSecurity(String)
    case identityRejected
    case protocolError(String)
    case serverMessage(String)
    case cancelled

    /// Network trouble that a reconnect can fix.
    public var isRetryable: Bool {
        switch self {
        case .networkLost, .timedOut, .serverClosed, .connectionRefused, .hostNotFound: true
        default: false
        }
    }

    /// One plain sentence for the person.
    public var message: String {
        switch self {
        case .hostNotFound: "Farscreen can’t find this computer on the network."
        case .connectionRefused: "The computer didn’t accept the connection. Check that screen sharing or remote desktop is turned on."
        case .timedOut: "The computer didn’t answer in time."
        case .networkLost: "The network connection was lost."
        case .serverClosed: "The computer ended the session."
        case let .authenticationFailed(reason):
            if let reason, !reason.isEmpty { "Sign-in didn’t work: \(reason)" } else { "The user name or password wasn’t accepted." }
        case .credentialsRequired: "This computer needs a user name and password."
        case let .unsupportedSecurity(detail): "This computer asks for a kind of security Farscreen doesn’t support (\(detail))."
        case .identityRejected: "The connection was stopped because the computer’s identity wasn’t accepted."
        case let .protocolError(detail): "The computer sent something Farscreen didn’t understand (\(detail))."
        case let .serverMessage(text): text
        case .cancelled: "The connection was cancelled."
        }
    }
}

/// Where a session is in its life.
public enum SessionState: Equatable, Sendable {
    case idle
    case connecting
    case authenticating
    case connected
    case disconnected(SessionError?)
}

/// A question the session asks the person before it continues.
public enum SessionChallenge: Sendable {
    /// First connection to a server: trust its identity?
    case newIdentity(PresentedIdentity)
    /// The server's identity changed since it was accepted.
    case changedIdentity(PresentedIdentity, previous: KnownIdentity)
    /// The server wants credentials and none are saved (or they were rejected).
    case credentials(needsUsername: Bool, needsDomain: Bool, failedBefore: Bool)
}

/// The person's answer to a challenge.
public enum ChallengeAnswer: Sendable {
    case trust(remember: Bool)
    case credentials(Credentials, remember: Bool)
    case cancel
}

/// Events from a session to its window. Called on the session's own thread.
public protocol RemoteSessionDelegate: AnyObject, Sendable {
    func session(stateChanged state: SessionState)
    func session(desktopResized size: PixelSize, screens: [RemoteScreen])
    func session(cursorChanged cursor: CursorImage?)
    func session(clipboardText text: String)
    func session(capabilitiesChanged capabilities: SessionCapabilities)
    func sessionBell()
    /// The session waits for the answer.
    func session(challenge: SessionChallenge) async -> ChallengeAnswer
}

/// One connection to a remote computer, whatever the protocol.
public protocol RemoteSession: AnyObject, Sendable {
    var framebuffer: Framebuffer { get }
    func start(delegate: RemoteSessionDelegate)
    /// Ends the session. Safe to call more than once.
    func stop()
    func send(keys: [KeyAction])
    /// `x`, `y` in framebuffer pixels.
    func sendPointer(x: Int, y: Int, buttons: PointerButtons)
    /// Scroll deltas in "lines" (positive is down and right); fractional amounts are accumulated.
    func sendScroll(x: Int, y: Int, deltaX: Double, deltaY: Double, buttons: PointerButtons)
    func sendClipboard(text: String)
    /// Asks the server to change the desktop size. `scale` is the Mac's backing scale (1 or 2).
    func requestDesktopSize(_ size: PixelSize, scale: Double)
    /// Requests a full refresh (after the window becomes visible again).
    func refresh()
}

/// What a session is created with.
public struct SessionConfiguration: Sendable {
    public var host: String
    public var port: Int
    public var system: RemoteSystem
    public var credentials: Credentials?
    public var options: SessionOptions
    /// Initial desktop size wanted (RDP; VNC servers choose their own size).
    public var desiredSize: PixelSize
    public var scale: Double
    /// The Windows keyboard layout ID matching the Mac's input source (RDP).
    public var keyboardLayoutID: UInt32

    public init(host: String, port: Int, system: RemoteSystem, credentials: Credentials?, options: SessionOptions,
                desiredSize: PixelSize, scale: Double, keyboardLayoutID: UInt32 = 0x0409) {
        self.host = host
        self.port = port
        self.system = system
        self.credentials = credentials
        self.options = options
        self.desiredSize = desiredSize
        self.scale = scale
        self.keyboardLayoutID = keyboardLayoutID
    }
}
