import SwiftUI

// Farscreen's controls. They keep native roles (buttons, toggles, text fields) so VoiceOver and the keyboard
// work as usual; only the drawing is Farscreen's.

// MARK: Buttons

/// The one main action on a surface: a lamplit pill.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var large = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.fs(large ? .callout : .body, .medium))
            .foregroundStyle(Palette.onLamp)
            .padding(.horizontal, large ? Space.xl : Space.l)
            .frame(minHeight: large ? Metrics.largeControlHeight : Metrics.controlHeight)
            .background(RoundedRectangle(cornerRadius: Radius.control).fill(Palette.lamp))
            .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Palette.lampEdge, lineWidth: Metrics.hairline))
            .opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1) : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: Radius.control))
            .animation(Motion.animation(reduceMotion, duration: Motion.quick), value: configuration.isPressed)
    }
}

/// Everything else: an outlined button on the surface.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var large = false
    var destructive = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.fs(large ? .callout : .body, .medium))
            .foregroundStyle(destructive ? Palette.danger : Palette.ink)
            .padding(.horizontal, large ? Space.xl : Space.l)
            .frame(minHeight: large ? Metrics.largeControlHeight : Metrics.controlHeight)
            .background(RoundedRectangle(cornerRadius: Radius.control).fill(configuration.isPressed ? Palette.hairline : Palette.raised))
            .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(destructive ? Palette.danger : Palette.controlLine, lineWidth: Metrics.hairline))
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: Radius.control))
    }
}

/// A square icon button with a glyph; hover shows a soft fill.
struct IconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var size: CGFloat = Metrics.controlHeight
    var isOn = false
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isOn ? Palette.onLamp : Palette.ink)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: Radius.control).fill(
                isOn ? Palette.lamp : (configuration.isPressed ? Palette.hairline : (hovering ? Palette.raised : .clear))))
            .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(isOn ? Palette.lampEdge : .clear, lineWidth: Metrics.hairline))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(RoundedRectangle(cornerRadius: Radius.control))
            .onHover { hovering = $0 }
    }
}

/// Text-only button for low-emphasis actions ("Not Now", "Forget").
struct QuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var tint: Color = Palette.lampText

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.fs(.body, .medium))
            .foregroundStyle(tint)
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
            .contentShape(Rectangle())
    }
}

/// A group in the library's strip: plain text, the selected one lit.
struct ChipButtonStyle: ButtonStyle {
    var isSelected: Bool
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.fs(.body, isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? Palette.onLamp : Palette.inkSecondary)
            .padding(.horizontal, Space.m)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 13, style: .circular).fill(isSelected ? Palette.lamp : (hovering ? Palette.raised : .clear)))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .circular).strokeBorder(isSelected ? Palette.lampEdge : .clear, lineWidth: Metrics.hairline))
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .circular))
            .onHover { hovering = $0 }
    }
}

// MARK: Focus ring

extension View {
    /// The horizon-coloured focus ring for keyboard focus.
    func focusRing(_ focused: Bool, radius: CGFloat = Radius.control) -> some View {
        overlay(RoundedRectangle(cornerRadius: radius + 2)
            .strokeBorder(Palette.horizon, lineWidth: Metrics.focusRing)
            .padding(-3)
            .opacity(focused ? 1 : 0))
    }
}

// MARK: Fields

struct FarscreenFieldStyle: TextFieldStyle {
    var focused: Bool

    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .textFieldStyle(.plain)
            .font(.fs(.body))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, Space.s + 2)
            .frame(height: Metrics.controlHeight)
            .background(RoundedRectangle(cornerRadius: Radius.control).fill(Palette.raised))
            .overlay(RoundedRectangle(cornerRadius: Radius.control)
                .strokeBorder(focused ? Palette.horizon : Palette.controlLine, lineWidth: focused ? Metrics.focusRing : Metrics.hairline))
    }
}

/// A labelled row in a form: the label above the control.
struct FieldRow<Content: View>: View {
    let label: String
    var note: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs + 1) {
            Text(label).font(.fs(.footnote, .medium)).foregroundStyle(Palette.inkSecondary)
            content
            if let note {
                Text(note).font(.fs(.footnote)).foregroundStyle(Palette.inkTertiary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: Switch

struct FarscreenSwitchStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                configuration.label
                    .font(.fs(.body))
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    RoundedRectangle(cornerRadius: 999, style: .circular).fill(configuration.isOn ? Palette.lamp : Palette.raised)
                        .overlay(RoundedRectangle(cornerRadius: 999, style: .circular).strokeBorder(configuration.isOn ? Palette.lampEdge : Palette.controlLine, lineWidth: Metrics.hairline))
                    Circle().fill(configuration.isOn ? Palette.onLamp : Palette.inkSecondary)
                        .frame(width: 14, height: 14)
                        .padding(3)
                }
                .frame(width: 36, height: 20)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                .animation(Motion.animation(reduceMotion, duration: Motion.quick), value: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

// MARK: Segmented choice

/// Two to four side-by-side options.
struct SegmentedChoice<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    var label: String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, title in
                let selected = value == selection
                Button { selection = value } label: {
                    Text(title)
                        .font(.fs(.body, selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Palette.onLamp : Palette.ink)
                        .padding(.horizontal, Space.m)
                        .frame(maxWidth: .infinity, minHeight: Metrics.controlHeight - 4)
                        .background(RoundedRectangle(cornerRadius: Radius.control - 2).fill(selected ? Palette.lamp : .clear))
                        .overlay(RoundedRectangle(cornerRadius: Radius.control - 2).strokeBorder(selected ? Palette.lampEdge : .clear, lineWidth: Metrics.hairline))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: Radius.control).fill(Palette.raised))
        .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Palette.controlLine, lineWidth: Metrics.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

// MARK: Menu-like picker

/// A field-shaped button that opens a menu of choices (the menu itself is macOS's).
struct ChoiceMenu<Value: Hashable>: View {
    let label: String
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        Menu {
            ForEach(options, id: \.0) { value, title in
                Button { selection = value } label: {
                    if value == selection { Text("✓ " + title) } else { Text(title) }
                }
            }
        } label: {
            HStack {
                Text(options.first { $0.0 == selection }?.1 ?? "").font(.fs(.body)).foregroundStyle(Palette.ink)
                Spacer(minLength: Space.s)
                GlyphView(.chevronDown, size: 12).foregroundStyle(Palette.inkSecondary)
            }
            .padding(.horizontal, Space.s + 2)
            .frame(height: Metrics.controlHeight)
            .background(RoundedRectangle(cornerRadius: Radius.control).fill(Palette.raised))
            .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Palette.controlLine, lineWidth: Metrics.hairline))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(label)
        .accessibilityValue(options.first { $0.0 == selection }?.1 ?? "")
    }
}

// MARK: Cards and overlays

struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: Radius.card).fill(Palette.surface))
            .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Palette.hairline, lineWidth: Metrics.hairline))
            .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }

    /// Shows `content` as a card over the dimmed window (Farscreen's own sheet). Escape closes it.
    func cardOverlay<C: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> C) -> some View {
        modifier(CardOverlayModifier(isPresented: isPresented, cardContent: content))
    }
}

struct CardOverlayModifier<C: View>: ViewModifier {
    @Binding var isPresented: Bool
    let cardContent: () -> C
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                if isPresented {
                    ZStack {
                        Palette.scrim
                            .ignoresSafeArea()
                            .onTapGesture { isPresented = false }
                            .accessibilityHidden(true)
                        cardContent()
                            .card()
                            .padding(Space.xl)
                            .onExitCommand { isPresented = false }
                            .accessibilityAddTraits(.isModal)
                    }
                    .transition(.opacity)
                }
            }
            .animation(Motion.animation(reduceMotion), value: isPresented)
    }
}

/// A small horizontal rule.
struct Hairline: View {
    var body: some View { Rectangle().fill(Palette.hairline).frame(height: Metrics.hairline) }
}

/// The library's "unlit window" placeholder and tiles share this frame.
struct WindowFrame: InsettableShape {
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        Path(roundedRect: rect.insetBy(dx: insetAmount, dy: insetAmount), cornerRadius: max(0, Radius.tile - insetAmount))
    }

    func inset(by amount: CGFloat) -> WindowFrame {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}
