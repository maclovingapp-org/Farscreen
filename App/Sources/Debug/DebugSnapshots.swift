#if DEBUG
import AppKit
import FarscreenCore
import os
import MaclovingKit
import MaclovingOnboarding
import SwiftUI

/// Debug-only: `-FarscreenSnapshotDir <folder>` (with fixtures) renders the main screens in light and dark,
/// at the smallest and a normal size, to PNG files for design review. Windows are drawn almost transparent,
/// so nothing flashes on screen and nothing needs the mouse or keyboard.
@MainActor
enum DebugSnapshots {
    static var isActive: Bool { UserDefaults.standard.string(forKey: "FarscreenSnapshotDir") != nil }

    static func runIfRequested() {
        guard let dir = UserDefaults.standard.string(forKey: "FarscreenSnapshotDir"), let model = AppDelegate.model else { return }
        let url = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // Keep App Nap from delaying the run while Farscreen is in the background.
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Design review snapshots")
        log.info("Snapshots: starting")
        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: false) { _ in MainActor.assumeIsolated {
            for window in NSApp.windows where window.isVisible { window.alphaValue = 0.01 }
            render(all: url, model: model)
            log.info("Snapshots: done")
            if UserDefaults.standard.bool(forKey: "FarscreenSnapshotQuit") { NSApp.terminate(nil) }
        } }
    }

    nonisolated(unsafe) private static var activity: NSObjectProtocol?
    private static let log = Logger(subsystem: "com.macloving.farscreen", category: "snapshots")

    static func render(all url: URL, model: AppModel) {
        let appearances: [(String, NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]
        for (label, name) in appearances {
            snap(LibraryView(), model: model, size: CGSize(width: 1100, height: 720), appearance: name, to: url.appendingPathComponent("library-\(label).png"))
            snap(LibraryView(), model: model, size: Metrics.libraryMinSize, appearance: name, to: url.appendingPathComponent("library-small-\(label).png"))
            if let c = model.library.computers.first {
                snap(ComputerEditor(original: c, isNew: false, onSave: { _, _ in }, onCancel: {}).card().padding(Space.xl).background(Palette.sky),
                     model: model, size: CGSize(width: 560, height: 700), appearance: name, to: url.appendingPathComponent("editor-\(label).png"))
            }
            snap(SettingsView(), model: model, size: CGSize(width: 540, height: 500), appearance: name, to: url.appendingPathComponent("settings-\(label).png"))
            snap(EmptyLibrary(addComputer: {}, lookNearby: {}).background(Palette.sky), model: model, size: CGSize(width: 900, height: 560), appearance: name,
                 to: url.appendingPathComponent("library-empty-\(label).png"))
        }
        // The session window is always night; show it with each overlay over a sample desktop.
        let art = NSImage(cgImage: FixtureArt.desktop(style: 0, width: 1600, height: 1000), size: NSSize(width: 1280, height: 800))
        let computer = model.library.computers.first(where: { $0.remoteProtocol == .rdp }) ?? Computer(name: "Accounts PC", host: "10.0.4.21", remoteProtocol: .rdp, system: .windows)
        let presented = PresentedIdentity(endpoint: "rdp://10.0.4.21:3389", kind: .tlsCertificate,
                                          fingerprint: "3F:A9:12:7C:55:0B:E4:91:2D:6A:C8:1E:77:B0:4F:93:0A:6C:D2:58:E1:3B:9F:44:72:C5:08:AE:61:1D:F7:2B",
                                          subject: "ACCOUNTS-PC")
        let previous = KnownIdentity(endpoint: presented.endpoint, kind: .tlsCertificate,
                                     fingerprint: "9C:04:E7:3A:B2:61:58:DF:10:C3:7E:25:A8:4B:F9:66:D1:0E:83:57:2C:BA:49:F0:7D:16:E2:93:5B:C8:04:AF",
                                     subject: "ACCOUNTS-PC", firstAccepted: Date().addingTimeInterval(-86400 * 40))
        let sessionScenes: [(String, AnyView)] = [
            ("session-connected", AnyView(SessionPreview(image: art, overlay: AnyView(EmptyView()), dim: 0, bar: true, computer: computer))),
            ("session-connecting", AnyView(SessionPreview(image: nil, overlay: AnyView(ConnectingCard(name: computer.name, address: computer.displayAddress, step: "Connecting", onCancel: {})), dim: 0, bar: false, computer: computer))),
            ("session-reconnecting", AnyView(SessionPreview(image: art, overlay: AnyView(VStack { Spacer(); ReconnectingPill(reason: .wokeFromSleep, attempt: 2, online: true, onTryNow: {}, onStop: {}).padding(.bottom, Space.xxl) }), dim: 0.45, bar: false, computer: computer))),
            ("session-new-identity", AnyView(SessionPreview(image: nil, overlay: AnyView(ChallengeCard(pending: PendingChallenge(challenge: .newIdentity(presented), reply: { _ in }), computer: computer, answer: { _ in }).frame(maxWidth: .infinity, maxHeight: .infinity).background(Palette.scrim)), dim: 0, bar: false, computer: computer))),
            ("session-changed-identity", AnyView(SessionPreview(image: art, overlay: AnyView(ChallengeCard(pending: PendingChallenge(challenge: .changedIdentity(presented, previous: previous), reply: { _ in }), computer: computer, answer: { _ in }).frame(maxWidth: .infinity, maxHeight: .infinity).background(Palette.scrim)), dim: 0.55, bar: false, computer: computer))),
            ("session-credentials", AnyView(SessionPreview(image: nil, overlay: AnyView(ChallengeCard(pending: PendingChallenge(challenge: .credentials(needsUsername: true, needsDomain: true, failedBefore: true), reply: { _ in }), computer: computer, answer: { _ in }).frame(maxWidth: .infinity, maxHeight: .infinity).background(Palette.scrim)), dim: 0, bar: false, computer: computer))),
            ("session-ended", AnyView(SessionPreview(image: nil, overlay: AnyView(EndedCard(name: computer.name, error: .connectionRefused, onReconnect: {}, onClose: {})), dim: 0, bar: false, computer: computer))),
        ]
        for (name, view) in sessionScenes {
            snap(view, model: model, size: CGSize(width: 1100, height: 700), appearance: .darkAqua, to: url.appendingPathComponent("\(name).png"))
        }
        // Onboarding runs only when asked. The kit's writeSnapshots activates the app (it takes focus), so
        // Farscreen draws the same view in a window that only reports itself as key: nothing is activated.
        guard UserDefaults.standard.bool(forKey: "FarscreenSnapshotOnboarding") else { return }
        renderOnboarding(to: url.appendingPathComponent("onboarding"), model: model)
    }

    /// Writes `<n>-light.png` and `<n>-dark.png` for every onboarding page without activating the app.
    static func renderOnboarding(to dir: URL, model: AppModel) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let pages = FarscreenOnboarding.pages(model: model)
        for index in pages.indices {
            for (label, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let flow = OnboardingFlow(pages: pages, startAt: index)
                let window = QuietKeyWindow(contentRect: NSRect(origin: .zero, size: CGSize(width: 600, height: 500)),
                                            styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.isReleasedWhenClosed = false
                window.standardWindowButton(.miniaturizeButton)?.isHidden = true
                window.standardWindowButton(.zoomButton)?.isHidden = true
                window.appearance = NSAppearance(named: name)
                window.contentView = NSHostingView(rootView: MaclovingOnboardingView(flow: flow, style: FarscreenOnboarding.style))
                window.alphaValue = 0.01
                window.orderFront(nil)
                RunLoop.main.run(until: Date().addingTimeInterval(1.6))
                guard let frameView = window.contentView?.superview else { continue }
                frameView.layoutSubtreeIfNeeded()
                if let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) {
                    frameView.cacheDisplay(in: frameView.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(index + 1)-\(label).png"))
                }
                window.orderOut(nil)
            }
        }
    }

    static func snap<V: View>(_ view: V, model: AppModel, size: CGSize, appearance: NSAppearance.Name, to url: URL) {
        log.info("Snapshots: \(url.lastPathComponent, privacy: .public)")
        guard let macloving = AppDelegate.macloving else { return }
        let host = NSHostingView(rootView: view.environment(model).environmentObject(macloving).frame(width: size.width, height: size.height))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        window.alphaValue = 0.01
        window.orderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.orderOut(nil)
    }
}

/// The session window as drawn for screenshots (the Metal view can't be captured offscreen, so the sample
/// desktop is shown as an image behind the same overlays and bar).
private struct SessionPreview: View {
    let image: NSImage?
    let overlay: AnyView
    let dim: Double
    let bar: Bool
    let computer: Computer
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack(alignment: .top) {
            Color(nsColor: Palette.letterbox)
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                    .overlay(Color.black.opacity(dim))
            }
            overlay
            if bar, let controller = model.session(for: computer.id) {
                SessionBar(controller: controller, onResetZoom: {}).padding(.top, 4)
                    .onAppear { controller.debugShowAsConnected() }
            }
        }
    }
}

/// Draws as the key window (real control colours) without the app being activated.
private final class QuietKeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override var canBecomeKey: Bool { false }
}
#endif
