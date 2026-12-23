import FarscreenCore
import MaclovingOnboarding
import SwiftUI

/// Settings, in Farscreen's own look.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var tab: Tab = .general

    enum Tab: String, CaseIterable, Identifiable {
        case general = "General"
        case privacy = "Privacy & Security"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.xs) {
                ForEach(Tab.allCases) { t in
                    Button(t.rawValue) { tab = t }.buttonStyle(ChipButtonStyle(isSelected: tab == t))
                }
            }
            .padding(.top, Space.l)
            .padding(.bottom, Space.m)
            Hairline()
            ScrollView {
                Group {
                    switch tab {
                    case .general: GeneralSettings()
                    case .privacy: PrivacySettings()
                    }
                }
                .padding(Space.xl)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: 540, height: 500)
        .background(Palette.surface)
    }
}

private struct SettingsSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(title).font(.fs(.callout, .semibold)).foregroundStyle(Palette.ink)
            content
        }
        .padding(.bottom, Space.l)
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var prefs = model.preferences
        VStack(alignment: .leading, spacing: Space.l) {
            SettingsSection(title: "New computers") {
                FieldRow(label: "Scaling") {
                    ChoiceMenu(label: "Default scaling", options: ScalingMode.allCases.map { ($0, $0.displayName) }, selection: $prefs.defaultScaling)
                        .frame(width: 240)
                }
            }
            SettingsSection(title: "Sessions") {
                Toggle("Pinch on the trackpad to zoom the picture", isOn: $prefs.pinchToZoom).toggleStyle(FarscreenSwitchStyle())
                Text("Double-tap with two fingers to zoom in and back out. Full screen: ⌃⌘F leaves it, even while shortcuts go to the other computer.")
                    .font(.fs(.footnote)).foregroundStyle(Palette.inkTertiary).fixedSize(horizontal: false, vertical: true)
            }
            SettingsSection(title: "Local network") {
                Toggle("Look for Macs and VNC servers on this network", isOn: Binding(get: { prefs.lookForNearby }, set: { on in
                    prefs.lookForNearby = on
                    if on { model.discovery.start() } else { model.discovery.stop() }
                })).toggleStyle(FarscreenSwitchStyle())
                Text("Farscreen only looks; it never connects until you choose a computer.")
                    .font(.fs(.footnote)).foregroundStyle(Palette.inkTertiary)
            }
            SettingsSection(title: "Text size") {
                SegmentedChoice(options: [(1.0, "Standard"), (1.15, "Large"), (1.3, "Larger")], selection: $prefs.textSize, label: "Text size")
                    .frame(width: 300)
            }
            Button("Show the Welcome Window") { FarscreenOnboarding.show(model: model) }.buttonStyle(SecondaryButtonStyle())
        }
    }
}

private struct PrivacySettings: View {
    @Environment(AppModel.self) private var model
    @State private var confirmClear = false

    var body: some View {
        @Bindable var prefs = model.preferences
        VStack(alignment: .leading, spacing: Space.l) {
            SettingsSection(title: "Screenshots in the library") {
                Toggle("Keep each computer’s last screenshot", isOn: $prefs.saveScreenshots).toggleStyle(FarscreenSwitchStyle())
                HStack(spacing: Space.m) {
                    let count = model.screenshots.count
                    Text(count == 0 ? "No screenshots saved." : count == 1 ? "1 screenshot saved on this Mac." : "\(count) screenshots saved on this Mac.")
                        .font(.fs(.body)).foregroundStyle(Palette.inkSecondary)
                        .id(model.screenshotRevision)
                    Button("Clear Screenshots") { model.clearScreenshots() }.buttonStyle(SecondaryButtonStyle())
                        .disabled(model.screenshots.count == 0)
                }
            }
            SettingsSection(title: "Server identities") {
                Text("Certificates you accepted. Farscreen warns you if a computer presents a different one.")
                    .font(.fs(.footnote)).foregroundStyle(Palette.inkTertiary).fixedSize(horizontal: false, vertical: true)
                IdentityList()
            }
            SettingsSection(title: "Passwords") {
                Text("Passwords are kept only in your Keychain, never in Farscreen’s files or logs. Removing a computer removes its password.")
                    .font(.fs(.footnote)).foregroundStyle(Palette.inkTertiary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct IdentityList: View {
    @Environment(AppModel.self) private var model
    @State private var revision = 0

    var body: some View {
        let list = model.identities.all
        VStack(alignment: .leading, spacing: 0) {
            if list.isEmpty {
                Text("None yet.").font(.fs(.body)).foregroundStyle(Palette.inkSecondary).padding(.vertical, Space.s)
            }
            ForEach(list) { identity in
                HStack(alignment: .top, spacing: Space.m) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(identity.subject ?? identity.endpoint).font(.fs(.body, .medium)).foregroundStyle(Palette.ink)
                        Text(identity.endpoint.replacingOccurrences(of: "rdp://", with: "Remote Desktop · ").replacingOccurrences(of: "vnc://", with: "VNC · "))
                            .font(.fs(.footnote)).foregroundStyle(Palette.inkSecondary)
                        Text(identity.fingerprint).font(.fsFingerprint).foregroundStyle(Palette.inkTertiary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Button("Forget") {
                        model.identities.forget(identity.endpoint)
                        revision += 1
                    }.buttonStyle(QuietButtonStyle())
                }
                .padding(.vertical, Space.s)
                Hairline()
            }
        }
        .id(revision)
    }
}
