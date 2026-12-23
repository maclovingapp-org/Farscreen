import FarscreenCore
import MaclovingOnboarding
import SwiftUI

/// First-run onboarding, built with the shared MaclovingOnboarding template in Farscreen's own look.
@MainActor
enum FarscreenOnboarding {
    static var style: OnboardingStyle {
        var s = OnboardingStyle()
        s.titleFont = .fs(.title, .semibold)
        s.messageFont = .fs(.callout)
        s.itemTitleFont = .fs(.body, .semibold)
        s.bodyFont = .fs(.body)
        s.noteFont = .fs(.footnote)
        s.keyFont = .fs(.title3, .medium)
        s.primaryText = Palette.ink
        s.secondaryText = Palette.inkSecondary
        s.accent = Palette.lampText
        s.groupBackground = Palette.raised
        s.separator = Palette.hairline
        s.cornerRadius = Radius.card
        s.background = AnyView(Palette.surface)
        s.primaryButton = OnboardingButtonStyle(PrimaryButtonStyle())
        s.secondaryButton = OnboardingButtonStyle(SecondaryButtonStyle())
        return s
    }

    static func showIfNeeded(model: AppModel) {
        MaclovingOnboarding.showIfNeeded(style: style) { pages(model: model) }
    }

    static func show(model: AppModel) {
        MaclovingOnboarding.show(style: style) { pages(model: model) }
    }

    @OnboardingBuilder
    static func pages(model: AppModel) -> [OnboardingPage] {
        OnboardingPage.welcome(
            title: "Welcome to Farscreen",
            message: "See and use your other Macs, Windows PCs and Linux computers from this Mac, in a window or full screen."
        ) {
            WelcomeIllustration()
        }
        OnboardingPage.custom(id: "other-computer", title: "Turn on sharing over there",
                              message: "Each computer you want to reach needs sharing turned on once.") {
            OtherComputerSteps()
        }
        OnboardingPage.custom(id: "local-network", title: "Find computers nearby",
                              message: "Farscreen can list Macs and VNC servers on your network. macOS asks first; choose Allow.") {
            LocalNetworkStep(discovery: model.discovery, preferences: model.preferences)
        }
        OnboardingPage.done(title: "Add your first computer",
                            message: "Choose Add Computer and enter its address, or pick one found on your network. Double-click a computer to connect.",
                            finishTitle: "Open Farscreen")
    }
}

/// A small piece of the real library: two windows over the horizon, one lit.
struct WelcomeIllustration: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: Space.l) {
                unlit(.tower)
                lit
                unlit(.terminal)
            }
            .padding(.bottom, Space.m)
            Rectangle().fill(Palette.horizon).frame(width: 440, height: 1.5)
        }
        .padding(.vertical, Space.s)
        .accessibilityHidden(true)
    }

    private func unlit(_ glyph: Glyph) -> some View {
        ZStack {
            WindowFrame().fill(Palette.unlit)
            WindowFrame().strokeBorder(Palette.hairline, lineWidth: 1)
            GlyphView(glyph, size: 20).foregroundStyle(Palette.inkTertiary)
        }
        .frame(width: 112, height: 70)
    }

    private var lit: some View {
        ZStack(alignment: .bottomTrailing) {
            WindowFrame().fill(Palette.lamp).shadow(color: Palette.lamp.opacity(0.5), radius: 12)
            GlyphView(.pointer, size: 18).foregroundStyle(Palette.onLamp).padding(Space.s)
        }
        .frame(width: 144, height: 90)
    }
}

private struct OtherComputerSteps: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            step(.laptop, "Mac", "System Settings › General › Sharing › Screen Sharing. Sign in with an account on that Mac.")
            step(.tower, "Windows", "Settings › System › Remote Desktop. Needs Windows Pro, Enterprise or Server.")
            step(.terminal, "Linux", "Any VNC server, such as TigerVNC or x11vnc, or the desktop’s own screen sharing.")
        }
        .frame(maxWidth: 440, alignment: .leading)
    }

    private func step(_ glyph: Glyph, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: Space.m) {
            GlyphView(glyph, size: 20).foregroundStyle(Palette.lampText).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.fs(.body, .semibold)).foregroundStyle(Palette.ink)
                Text(detail).font(.fs(.body)).foregroundStyle(Palette.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct LocalNetworkStep: View {
    let discovery: Discovery
    let preferences: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.m) {
                Circle().fill(statusColor).frame(width: 8, height: 8)
                Text(status).font(.fs(.body, .medium)).foregroundStyle(Palette.ink)
                Spacer()
                switch discovery.state {
                case .idle:
                    Button("Look on This Network") {
                        preferences.lookForNearby = true
                        discovery.start()
                    }.buttonStyle(SecondaryButtonStyle())
                case .denied:
                    Button("Open Privacy Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!)
                    }.buttonStyle(SecondaryButtonStyle())
                default:
                    EmptyView()
                }
            }
            .padding(Space.m)
            .background(RoundedRectangle(cornerRadius: Radius.control).fill(Palette.raised))
            Text("Optional. You can always type a computer’s address instead.")
                .font(.fs(.footnote)).foregroundStyle(Palette.inkTertiary)
        }
        .frame(maxWidth: 440, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var status: String {
        switch discovery.state {
        case .idle: "Not looking yet"
        case .browsing: discovery.found.isEmpty ? "Allowed · looking" : "Allowed · found \(discovery.found.count)"
        case .denied: "Not allowed"
        case .failed: "Couldn’t look on this network"
        }
    }

    private var statusColor: Color {
        switch discovery.state {
        case .browsing: Palette.connected
        case .denied, .failed: Palette.danger
        case .idle: Palette.inkTertiary
        }
    }
}
