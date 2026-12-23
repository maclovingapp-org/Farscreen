import Foundation

/// When to try again after a dropped connection: soon at first, then less often, never giving up while the
/// window is open (the person can cancel from the overlay).
public struct ReconnectPolicy: Sendable, Equatable {
    public var delays: [Duration]

    public init(delays: [Duration] = [.seconds(1), .seconds(2), .seconds(3), .seconds(5), .seconds(8), .seconds(13), .seconds(20), .seconds(30)]) {
        self.delays = delays
    }

    /// The wait before attempt `n` (1-based). Attempts past the list repeat its last entry.
    public func delay(beforeAttempt n: Int) -> Duration {
        guard !delays.isEmpty else { return .seconds(5) }
        return delays[min(max(n - 1, 0), delays.count - 1)]
    }
}

/// Why a session is being re-established.
public enum ReconnectReason: Equatable, Sendable {
    case networkLost
    case wokeFromSleep
    case serverClosed

    public var message: String {
        switch self {
        case .networkLost: "The network dropped. Reconnecting"
        case .wokeFromSleep: "Your Mac woke up. Reconnecting"
        case .serverClosed: "The connection closed. Reconnecting"
        }
    }
}
