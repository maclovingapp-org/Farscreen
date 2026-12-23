import FarscreenCore
import MaclovingKit
import MaclovingOnboarding
import SwiftUI

@main
struct FarscreenApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model: AppModel
    @StateObject private var macloving: Macloving

    init() {
        Typeface.register()
        let model = AppModel.makeDefault()
        _model = State(initialValue: model)
        // The app's one Macloving object.
        let macloving = Macloving(appSlug: "farscreen")
        _macloving = StateObject(wrappedValue: macloving)
        AppDelegate.model = model
        AppDelegate.macloving = macloving
    }

    var body: some Scene {
        Window("Farscreen", id: "library") {
            LibraryView()
                .environment(model)
                .environmentObject(macloving)
                .onAppear {
                    #if DEBUG
                    if DebugSnapshots.isActive || FixtureMode.isOn || DebugSmoke.spec != nil { return }
                    #endif
                    FarscreenOnboarding.showIfNeeded(model: model)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1060, height: 720)
        .commands {
            MaclovingCommands(macloving: macloving)
            FarscreenCommands(model: model)
            CommandGroup(after: .help) {
                Button(MaclovingOnboarding.welcomeTitle) { FarscreenOnboarding.show(model: model) }
                Button("Acknowledgements") {
                    if let url = Bundle.main.url(forResource: "Acknowledgements", withExtension: "txt") { NSWorkspace.shared.open(url) }
                }
            }
        }

        WindowGroup("Session", id: "session", for: UUID.self) { $id in
            if let id {
                SessionWindow(computerID: id)
                    .environment(model)
                    .environmentObject(macloving)
                    .frame(minWidth: 480, minHeight: 320)
            }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)
        .restorationBehavior(.disabled)

        Settings {
            SettingsView().environment(model)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static var model: AppModel?
    @MainActor static var macloving: Macloving?

    func applicationDidFinishLaunching(_ notification: Notification) {
        LaunchTiming.finishedLaunching()
        #if DEBUG
        MainActor.assumeIsolated {
            DebugSnapshots.runIfRequested()
            if let model = Self.model, let macloving = Self.macloving { DebugSmoke.run(model: model, macloving: macloving) }
            // script/smoke.sh asks for a simulated sleep and wake with a distributed notification.
            DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.macloving.farscreen.debug.sleepwake"), object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { DebugSmoke.simulateSleepWake() }
            }
        }
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            for (_, session) in Self.model?.sessions ?? [:] { session.close() }
            Self.model?.flush()
            Self.model?.purgeRemoved()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// The menu bar: every command with its shortcut.
struct FarscreenCommands: Commands {
    let model: AppModel
    @FocusedValue(\.libraryActions) private var library
    @FocusedValue(\.sessionController) private var session
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Computer…") {
                if let library { library.addComputer() } else { openWindow(id: "library") }
            }
            .keyboardShortcut("n")
            Button("Connect") { library?.connectSelected() }
                .keyboardShortcut("o")
                .disabled(library?.hasSelection != true)
            Button("Edit Computer…") { library?.editSelected() }
                .keyboardShortcut("e")
                .disabled(library?.hasSelection != true)
            Divider()
            Button("Show Library") { openWindow(id: "library") }
                .keyboardShortcut("l", modifiers: [.command, .shift])
        }
        CommandGroup(after: .textEditing) {
            Button("Find Computer") { library?.focusSearch() }
                .keyboardShortcut("f")
                .disabled(library == nil)
        }
        CommandGroup(after: .toolbar) {
            Button("Fit to Window") { session?.scaling = .fit }
                .keyboardShortcut("1")
                .disabled(session == nil)
            Button("Actual Size") { session?.scaling = .actualSize }
                .keyboardShortcut("2")
                .disabled(session == nil)
            Button("Resize Remote to Window") { session?.scaling = .resizeRemote }
                .keyboardShortcut("3")
                .disabled(session?.capabilities.canResizeDesktop != true)
            if let session, session.screens.count > 1 {
                Menu("Display") {
                    Button("All Displays") { session.selectedScreenID = nil }
                    ForEach(Array(session.screens.enumerated()), id: \.element.id) { i, screen in
                        Button("Display \(i + 1)") { session.selectedScreenID = screen.id }
                    }
                }
            }
            Divider()
        }
        CommandMenu("Session") {
            Menu("Send Keys") {
                ForEach(SpecialCombination.available(for: session?.computer.system ?? .windows)) { combo in
                    Button(combo.title) { session?.send(combo) }
                }
            }
            .disabled(session?.acceptsInput != true)
            Button("Send Clipboard Text") { session?.pushClipboardIfChanged(force: true) }
                .disabled(session?.acceptsInput != true)
            Button("Type Clipboard Text") { session?.typeClipboard() }
                .disabled(session?.acceptsInput != true)
            Divider()
            Button("Refresh Screen") { session?.refresh() }
                .disabled(session?.phase != .connected)
            Button("Reconnect") { session?.reconnectNow() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(session == nil)
            Button("Disconnect") { session?.disconnect() }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(session == nil || session?.isEnded == true)
        }
    }
}
