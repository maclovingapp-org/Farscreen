#if DEBUG
import AppKit
import FarscreenCore
import MaclovingKit
import SwiftUI
import os

/// Debug-only end-to-end check (`-FarscreenSmoke <spec>`), run by script/smoke.sh. It uses its own temporary
/// library and in-memory passwords (never the person's data), opens real session windows through
/// SessionController and the Metal renderer, answers questions automatically, and writes what happened to
/// smoke.json in the app's caches folder.
///
/// spec: `name|vnc|host|port|password|system,…` (comma-separated computers)
@MainActor
enum DebugSmoke {
    static var spec: String? { UserDefaults.standard.string(forKey: "FarscreenSmoke") }
    private static var windows: [NSWindow] = []
    private static var events: [[String: String]] = []
    private static let log = Logger(subsystem: "com.macloving.farscreen", category: "smoke")

    static func makeModel() -> AppModel {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Farscreen-Smoke", isDirectory: true)
        try? FileManager.default.removeItem(at: root)
        let defaults = UserDefaults(suiteName: "com.macloving.farscreen.smoke")!
        defaults.removePersistentDomain(forName: "com.macloving.farscreen.smoke")
        return AppModel(paths: FarscreenPaths(root: root), credentials: MemoryCredentialStore(), preferences: Preferences(defaults: defaults), isFixture: false)
    }

    static func run(model: AppModel, macloving: Macloving) {
        guard let spec else { return }
        for entry in spec.split(separator: ",") {
            let f = entry.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 6 else { continue }
            var c = Computer(name: f[0], host: f[2], port: Int(f[3]), remoteProtocol: f[1] == "rdp" ? .rdp : .vnc,
                             system: RemoteSystem(rawValue: f[5]) ?? .linux, username: f[1] == "rdp" ? "tester" : "")
            c.options.playRemoteAudio = false
            model.add(c, password: f[4])
            guard let controller = model.session(for: c.id) else { continue }
            let host = NSHostingView(rootView: SmokeSessionView(controller: controller).environment(model).environmentObject(macloving))
            let window = NSWindow(contentRect: NSRect(x: 40 + windows.count * 60, y: 80, width: 1024, height: 700),
                                  styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            window.contentView = host
            window.title = c.name
            window.alphaValue = 0.02
            window.orderFrontRegardless()
            windows.append(window)
            controller.start()
            watch(controller, name: c.name)
        }
    }

    /// Records every phase change and answers questions: trust new identities, refuse changed ones.
    private static func watch(_ controller: SessionController, name: String) {
        Task { @MainActor in
            var lastPhase = ""
            var lastChallenge: UUID?
            var reportedPicture = false
            while true {
                let phase = String(describing: controller.phase)
                if phase != lastPhase {
                    lastPhase = phase
                    record(name, "phase", phase)
                }
                if let p = controller.pending, p.id != lastChallenge {
                    lastChallenge = p.id
                    switch p.challenge {
                    case .newIdentity:
                        record(name, "challenge", "newIdentity")
                        controller.answer(.trust(remember: true))
                    case .changedIdentity:
                        record(name, "challenge", "changedIdentity")
                        controller.answer(.cancel)
                    case .credentials:
                        record(name, "challenge", "credentials")
                        controller.answer(.cancel)
                    }
                }
                if !reportedPicture, controller.phase == .connected, let fb = controller.framebuffer, let snap = fb.snapshot() {
                    var lit = 0
                    for i in stride(from: 0, to: snap.data.count, by: 16) where snap.data[i] | snap.data[i + 1] | snap.data[i + 2] > 40 { lit += 1 }
                    if lit > 50 {
                        reportedPicture = true
                        record(name, "picture", "\(snap.size.width)x\(snap.size.height) lit=\(lit)")
                        exercise(controller, name: name)
                    }
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// Typing, pointer, scaling modes, a combination, the clipboard.
    private static func exercise(_ controller: SessionController, name: String) {
        for ch in "The quick brown fox, 1234!" {
            let s = String(ch)
            controller.send(KeyInput(keyCode: 0x00, kind: .down(isRepeat: false), characters: s, baseCharacters: s))
            controller.send(KeyInput(keyCode: 0x00, kind: .up))
        }
        controller.pointer(x: 50, y: 60, buttons: .left)
        controller.pointer(x: 70, y: 80, buttons: [])
        controller.scroll(x: 70, y: 80, dx: 0, dy: 3, buttons: [])
        for mode in [ScalingMode.actualSize, .fit, .resizeRemote, .fit] { controller.scaling = mode }
        controller.send(.altTab)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("Farscreen clipboard test", forType: .string)
        controller.pushClipboardIfChanged(force: true)
        record(name, "exercised", "keys, pointer, scroll, scaling, combination, clipboard")
    }

    static func record(_ name: String, _ kind: String, _ value: String) {
        let entry = ["t": String(format: "%.2f", Date().timeIntervalSince1970), "computer": name, "kind": kind, "value": value]
        events.append(entry)
        log.info("smoke \(name, privacy: .public) \(kind, privacy: .public) \(value, privacy: .public)")
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("smoke.json")
        if let data = try? JSONSerialization.data(withJSONObject: events, options: [.prettyPrinted]) { try? data.write(to: url, options: .atomic) }
    }

    /// Simulates the Mac going to sleep and waking (script/smoke.sh sends these via defaults write).
    static func simulateSleepWake() {
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        }
    }
}

private struct SmokeSessionView: View {
    let controller: SessionController
    var body: some View { SessionView(controller: controller) }
}
#endif
