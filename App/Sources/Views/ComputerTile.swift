import FarscreenCore
import SwiftUI

extension RemoteSystem {
    var glyph: Glyph {
        switch self {
        case .mac: .laptop
        case .windows: .tower
        case .linux: .terminal
        case .other: .display
        }
    }
}

extension Date {
    /// "Seen 2 days ago" style wording.
    var seenText: String {
        let interval = Date().timeIntervalSince(self)
        if interval < 90 { return "Seen just now" }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return "Seen " + f.localizedString(for: self, relativeTo: Date())
    }
}

/// A saved computer: a lit window (its last screenshot) or an unlit one, with its name and a line of facts.
struct ComputerTile: View {
    let computer: Computer
    let screenshot: NSImage?
    let isSelected: Bool
    let isConnected: Bool
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ZStack {
                WindowFrame().fill(Palette.unlit)
                if let screenshot {
                    Image(nsImage: screenshot)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .opacity(isConnected || hovering ? 1 : 0.86)
                } else {
                    VStack(spacing: Space.s) {
                        GlyphView(computer.system.glyph, size: 28, weight: 1.4)
                            .foregroundStyle(Palette.inkTertiary)
                        Text(computer.remoteProtocol.displayName)
                            .font(.fs(.caption, .medium))
                            .foregroundStyle(Palette.inkTertiary)
                    }
                }
            }
            .aspectRatio(Metrics.tileAspect, contentMode: .fit)
            .clipShape(WindowFrame())
            .overlay(WindowFrame().strokeBorder(borderColor, lineWidth: isConnected || isSelected ? 2 : Metrics.hairline))
            .shadow(color: isConnected ? Palette.lamp.opacity(0.45) : .clear, radius: 14)
            .scaleEffect(hovering && !reduceMotion ? 1.012 : 1)
            .animation(Motion.animation(reduceMotion, duration: Motion.quick), value: hovering)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.xs + 2) {
                    if isConnected {
                        Circle().fill(Palette.connected).frame(width: 7, height: 7)
                    }
                    Text(computer.name)
                        .font(.fs(.body, .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                }
                Text(facts)
                    .font(.fs(.footnote))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(computer.name)
        .accessibilityValue(facts)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint("Double-click or press Return to connect")
    }

    private var borderColor: Color {
        if isConnected { return Palette.lampEdge }
        if isSelected { return Palette.horizon }
        return Palette.hairline
    }

    private var facts: String {
        var parts = [computer.displayAddress, computer.system.displayName + " · " + computer.remoteProtocol.displayName]
        if isConnected {
            parts.append("Connected")
        } else if let seen = computer.lastConnectedAt {
            parts.append(seen.seenText)
        }
        return parts.joined(separator: " · ")
    }
}

/// A computer found on the network but not saved yet: an outlined, unlit window.
struct NearbyTile: View {
    let nearby: NearbyComputer
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ZStack {
                WindowFrame()
                    .strokeBorder(hovering ? Palette.horizon : Palette.hairline, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                VStack(spacing: Space.s) {
                    GlyphView(.nearby, size: 24, weight: 1.4).foregroundStyle(Palette.horizon)
                    Text("Add").font(.fs(.footnote, .medium)).foregroundStyle(Palette.inkSecondary)
                }
            }
            .aspectRatio(Metrics.tileAspect, contentMode: .fit)
            VStack(alignment: .leading, spacing: 2) {
                Text(nearby.name).font(.fs(.body, .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                Text("Screen Sharing or VNC · On this network").font(.fs(.footnote)).foregroundStyle(Palette.inkSecondary).lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(nearby.name), found on this network")
        .accessibilityHint("Adds it to your computers")
        .accessibilityAddTraits(.isButton)
    }
}
