import AppKit
import FarscreenCore
import SwiftUI

/// A session window: the remote screen fills it; everything else stays out of the way until needed.
struct SessionWindow: View {
    let computerID: UUID
    @Environment(AppModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var controller: SessionController?

    var body: some View {
        Group {
            if let controller {
                SessionView(controller: controller)
            } else {
                VStack(spacing: Space.m) {
                    Text("This computer isn’t in your library any more.").font(.fs(.callout)).foregroundStyle(Palette.ink)
                    Button("Close") { dismissWindow() }.buttonStyle(SecondaryButtonStyle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: Palette.letterbox))
            }
        }
        .onAppear {
            controller = model.session(for: computerID)
            controller?.start()
        }
        .onDisappear { model.sessionClosed(computerID) }
    }
}

struct SessionView: View {
    @Bindable var controller: SessionController
    @Environment(AppModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showBar = false
    @State private var hideTask: Task<Void, Never>?
    @State private var zoomReset = 0

    var body: some View {
        ZStack(alignment: .top) {
            Color(nsColor: Palette.letterbox).ignoresSafeArea()
            RemoteScreenRepresentable(controller: controller, pinchToZoom: model.preferences.pinchToZoom, dim: dim, zoomResetToken: zoomReset)
                .ignoresSafeArea()
                .accessibilityLabel("Screen of \(controller.title)")
            overlay
            if barVisible {
                SessionBar(controller: controller, onResetZoom: { zoomReset += 1 })
                    .padding(.top, controller.isFullScreen ? Space.s : 4)
                    .transition(.opacity)
                    .onHover { inside in if inside { keepBar() } else { scheduleHide() } }
            }
            // A thin strip along the top edge reveals the bar.
            Color.clear.frame(height: 10).contentShape(Rectangle())
                .onHover { if $0 { keepBar() } }
        }
        .animation(Motion.animation(reduceMotion), value: barVisible)
        .animation(Motion.animation(reduceMotion), value: controller.phase)
        .navigationTitle(controller.title)
        .focusedSceneValue(\.sessionController, controller)
        .background(WindowAccessor(controller: controller))
    }

    private var barVisible: Bool { showBar }

    private var dim: Float {
        switch controller.phase {
        case .connected: 0
        case .reconnecting: 0.45
        default: controller.everConnected ? 0.55 : 0
        }
    }

    private func keepBar() {
        hideTask?.cancel()
        showBar = true
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { showBar = false }
        }
    }

    @ViewBuilder private var overlay: some View {
        if let pending = controller.pending {
            ChallengeCard(pending: pending, computer: controller.computer) { controller.answer($0) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.scrim)
        } else {
            switch controller.phase {
            case .idle, .connecting, .authenticating:
                if !controller.everConnected {
                    ConnectingCard(name: controller.title, address: controller.computer.displayAddress,
                                   step: controller.phase == .authenticating ? "Signing in" : "Connecting") {
                        controller.disconnect()
                        dismissWindow()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            case .connected:
                EmptyView()
            case let .reconnecting(attempt, reason):
                VStack {
                    Spacer()
                    ReconnectingPill(reason: reason, attempt: attempt, online: model.connectivity.isOnline,
                                     onTryNow: { controller.reconnectNow() },
                                     onStop: { controller.disconnect() })
                        .padding(.bottom, Space.xxl)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case let .ended(error):
                EndedCard(name: controller.title, error: error, onReconnect: { controller.reconnectNow() }, onClose: { dismissWindow() })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(controller.everConnected ? Color.clear : Color(nsColor: Palette.letterbox))
            }
        }
    }
}

/// The almost invisible session chrome: shown when the pointer reaches the top edge.
struct SessionBar: View {
    let controller: SessionController
    let onResetZoom: () -> Void

    var body: some View {
        HStack(spacing: Space.xs) {
            HStack(spacing: Space.xs + 2) {
                Circle().fill(statusColor).frame(width: 7, height: 7)
                Text(controller.title).font(.fs(.body, .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                Text(statusWord).font(.fs(.footnote)).foregroundStyle(Palette.inkSecondary)
            }
            .padding(.leading, Space.s)
            .padding(.trailing, Space.s)
            barDivider
            Menu {
                ForEach(ScalingMode.allCases) { mode in
                    Button { controller.scaling = mode } label: { Text((controller.scaling == mode ? "✓ " : "") + mode.displayName) }
                        .disabled(mode == .resizeRemote && !controller.capabilities.canResizeDesktop)
                }
                Divider()
                Button("Reset Zoom", action: onResetZoom)
            } label: { GlyphView(scalingGlyph, size: 16) }
                .menuStyle(.button).menuIndicator(.hidden).buttonStyle(IconButtonStyle())
                .help("Scaling").accessibilityLabel("Scaling")
            if controller.screens.count > 1 {
                Menu {
                    Button((controller.selectedScreenID == nil ? "✓ " : "") + "All Displays") { controller.selectedScreenID = nil }
                    ForEach(Array(controller.screens.enumerated()), id: \.element.id) { index, screen in
                        Button((controller.selectedScreenID == screen.id ? "✓ " : "") + "Display \(index + 1) (\(screen.rect.width)×\(screen.rect.height))") {
                            controller.selectedScreenID = screen.id
                        }
                    }
                } label: { GlyphView(.displays, size: 16) }
                    .menuStyle(.button).menuIndicator(.hidden).buttonStyle(IconButtonStyle())
                    .help("Displays").accessibilityLabel("Displays")
            }
            Menu {
                ForEach(SpecialCombination.available(for: controller.computer.system)) { combo in
                    Button(combo.title) { controller.send(combo) }
                }
                Divider()
                Button("Type Clipboard Text") { controller.typeClipboard() }
            } label: { GlyphView(.keyboard, size: 16) }
                .menuStyle(.button).menuIndicator(.hidden).buttonStyle(IconButtonStyle())
                .help("Send keys").accessibilityLabel("Send keys")
                .disabled(!controller.acceptsInput)
            Button { NSApp.keyWindow?.toggleFullScreen(nil) } label: {
                GlyphView(controller.isFullScreen ? .exitFullScreen : .fullScreen, size: 16)
            }
            .buttonStyle(IconButtonStyle())
            .help(controller.isFullScreen ? "Exit Full Screen (⌃⌘F)" : "Full Screen (⌃⌘F)")
            .accessibilityLabel(controller.isFullScreen ? "Exit Full Screen" : "Full Screen")
            barDivider
            Button { controller.disconnect() } label: { GlyphView(.power, size: 16) }
                .buttonStyle(IconButtonStyle())
                .help("Disconnect")
                .accessibilityLabel("Disconnect")
                .disabled(controller.isEnded)
        }
        .padding(Space.xs)
        .background(RoundedRectangle(cornerRadius: Radius.card).fill(Palette.surface))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 16, y: 6)
        .environment(\.colorScheme, .dark)
    }

    private var barDivider: some View { Rectangle().fill(Palette.hairline).frame(width: 1, height: 18) }

    private var scalingGlyph: Glyph {
        switch controller.scaling {
        case .fit: .fit
        case .actualSize: .actualSize
        case .resizeRemote: .resizeRemote
        }
    }

    private var statusColor: Color {
        switch controller.phase {
        case .connected: Palette.connected
        case .reconnecting, .connecting, .authenticating: Palette.lamp
        default: Palette.danger
        }
    }

    private var statusWord: String {
        switch controller.phase {
        case .connected: controller.capabilities.isEncrypted ? "Connected · Encrypted" : "Connected"
        case .reconnecting: "Reconnecting"
        case .connecting, .idle: "Connecting"
        case .authenticating: "Signing in"
        case .ended: "Disconnected"
        }
    }
}

/// Hooks the hosting NSWindow: full-screen presentation options, key-window clipboard sync and title.
struct WindowAccessor: NSViewRepresentable {
    let controller: SessionController

    func makeNSView(context: Context) -> NSView {
        let view = WindowObserverView()
        view.controller = controller
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? WindowObserverView)?.controller = controller
    }
}

final class WindowObserverView: NSView, NSWindowDelegate {
    var controller: SessionController?
    private var observers: [NSObjectProtocol] = []
    private weak var previousDelegate: NSWindowDelegate?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard let window else { return }
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = Palette.letterbox
        window.tabbingMode = .preferred
        window.tabbingIdentifier = "FarscreenSession"
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.controller?.pushClipboardIfChanged() }
        })
        observers.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.controller?.releaseKeys() }
        })
        observers.append(center.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.controller?.isFullScreen = true; self?.applyPresentation(true) }
        })
        observers.append(center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.controller?.isFullScreen = false; self?.applyPresentation(false) }
        })
    }

    /// In full screen with shortcut capture on, ⌘Tab, ⌘H and Force Quit go to the remote computer.
    private func applyPresentation(_ fullScreen: Bool) {
        guard fullScreen, controller?.capturingShortcuts == true else {
            NSApp.presentationOptions = []
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            NSApp.presentationOptions = [.fullScreen, .autoHideDock, .autoHideMenuBar, .disableProcessSwitching, .disableHideApplication, .disableForceQuit]
        }
    }

}
