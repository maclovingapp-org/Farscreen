import FarscreenCore
import Foundation
import Network
import Observation

/// A computer found on the local network: Macs with Screen Sharing and VNC servers that advertise themselves.
struct NearbyComputer: Identifiable, Hashable, Sendable {
    var id: String { service.name + "|" + service.type }
    var service: BonjourService
    var name: String { service.name }
}

/// Browses Bonjour for `_rfb._tcp` (Screen Sharing and VNC). Starts only after the first connection or when the
/// person asks, so the local network prompt appears when it makes sense.
@MainActor @Observable
final class Discovery {
    enum State: Equatable {
        case idle
        case browsing
        /// Local network access is turned off for Farscreen in System Settings.
        case denied
        case failed(String)
    }

    private(set) var state: State = .idle
    private(set) var found: [NearbyComputer] = []
    private var browser: NWBrowser?
    private let isFixture: Bool

    init(isFixture: Bool) {
        self.isFixture = isFixture
    }

    func start() {
        guard browser == nil, state != .browsing else { return }
        if isFixture {
            state = .browsing
            found = [
                NearbyComputer(service: BonjourService(name: "Studio iMac", type: "_rfb._tcp")),
                NearbyComputer(service: BonjourService(name: "Render Node 2", type: "_rfb._tcp")),
            ]
            return
        }
        let params = NWParameters.tcp
        params.includePeerToPeer = false
        let browser = NWBrowser(for: .bonjour(type: "_rfb._tcp", domain: nil), using: params)
        browser.stateUpdateHandler = { [weak self] state in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.handle(state) } }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let list = results.compactMap { result -> NearbyComputer? in
                guard case let .service(name, type, domain, _) = result.endpoint else { return nil }
                return NearbyComputer(service: BonjourService(name: name, type: type, domain: domain))
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.found = Array(Set(list)).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                }
            }
        }
        self.browser = browser
        state = .browsing
        browser.start(queue: .main)
    }

    func stop() {
        browser?.cancel()
        browser = nil
        state = .idle
        found = []
    }

    private func handle(_ s: NWBrowser.State) {
        switch s {
        case let .failed(error), let .waiting(error):
            if case let .dns(code) = error, code == -65570 /* kDNSServiceErr_PolicyDenied */ {
                state = .denied
            } else {
                state = .failed("Looking for computers stopped: \(error.localizedDescription)")
            }
        case .ready:
            state = .browsing
        default:
            break
        }
    }

    /// Finds the address of a Bonjour service right before connecting.
    nonisolated static func resolve(_ service: BonjourService, timeout: TimeInterval = 6) async -> (host: String, port: Int)? {
        await withCheckedContinuation { (cont: CheckedContinuation<(host: String, port: Int)?, Never>) in
            final class Once: @unchecked Sendable {
                let lock = NSLock()
                var done = false
                func run(_ body: () -> Void) {
                    lock.lock(); defer { lock.unlock() }
                    if !done { done = true; body() }
                }
            }
            let once = Once()
            let connection = NWConnection(to: .service(name: service.name, type: service.type, domain: service.domain, interface: nil), using: .tcp)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    var result: (host: String, port: Int)?
                    if case let .hostPort(host, port) = connection.currentPath?.remoteEndpoint {
                        var text: String
                        switch host {
                        case let .ipv4(a): text = "\(a)"
                        case let .ipv6(a): text = "\(a)"
                        case let .name(n, _): text = n
                        @unknown default: text = "\(host)"
                        }
                        if let percent = text.firstIndex(of: "%"), case .ipv4 = host { text = String(text[..<percent]) }
                        result = (text, Int(port.rawValue))
                    }
                    once.run { cont.resume(returning: result) }
                    connection.cancel()
                case .failed, .cancelled:
                    once.run { cont.resume(returning: nil) }
                default:
                    break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                once.run { cont.resume(returning: nil) }
                connection.cancel()
            }
        }
    }
}

/// Network reachability and sleep/wake, for reconnecting sessions.
@MainActor @Observable
final class Connectivity {
    private(set) var isOnline = true
    /// Increases each time the network comes back or the Mac wakes; sessions watch it.
    private(set) var recoveries = 0
    private(set) var sleeping = false
    private let monitor = NWPathMonitor()
    private var observers: [NSObjectProtocol] = []

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if online && !self.isOnline { self.recoveries += 1 }
                    self.isOnline = online
                }
            }
        }
        monitor.start(queue: .global(qos: .utility))
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sleeping = true }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sleeping = false
                self?.recoveries += 1
            }
        })
    }
}

import AppKit
