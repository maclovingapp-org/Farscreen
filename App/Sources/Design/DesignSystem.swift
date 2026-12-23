import AppKit
import SwiftUI

// Farscreen's design tokens: "an observatory at night". Every colour, size, radius and timing in the app's
// own windows comes from here; views never use literals. See docs/design-system.md for the roles, the
// contrast table and the decisions behind them.

// MARK: Colour

/// A colour with a night (dark) and dawn (light) value, plus Increase Contrast variants.
struct Tone: Sendable {
    let night: UInt32
    let dawn: UInt32
    let nightContrast: UInt32?
    let dawnContrast: UInt32?

    init(night: UInt32, dawn: UInt32, nightContrast: UInt32? = nil, dawnContrast: UInt32? = nil) {
        self.night = night
        self.dawn = dawn
        self.nightContrast = nightContrast
        self.dawnContrast = dawnContrast
    }

    var nsColor: NSColor {
        let tone = self
        return NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
            switch dark {
            case .darkAqua: return NSColor(hex: tone.night)
            case .accessibilityHighContrastDarkAqua: return NSColor(hex: tone.nightContrast ?? tone.night)
            case .accessibilityHighContrastAqua: return NSColor(hex: tone.dawnContrast ?? tone.dawn)
            default: return NSColor(hex: tone.dawn)
            }
        }
    }

    var color: Color { Color(nsColor: nsColor) }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

/// Colours by role. Values are recorded with their contrast ratios in docs/design-system.md.
enum Palette {
    // Surfaces
    /// The sky: window background.
    static let skyTone = Tone(night: 0x0A1020, dawn: 0xE6ECF4, nightContrast: 0x05080F, dawnContrast: 0xF2F5FA)
    /// Panels, sheets, cards, the top strip.
    static let surfaceTone = Tone(night: 0x111A2E, dawn: 0xF6F8FB, nightContrast: 0x0C1322, dawnContrast: 0xFFFFFF)
    /// Fields, hovered rows, raised controls.
    static let raisedTone = Tone(night: 0x19243C, dawn: 0xFFFFFF, nightContrast: 0x1C2842, dawnContrast: 0xFFFFFF)
    /// Below the horizon: the status strip.
    static let groundTone = Tone(night: 0x070B15, dawn: 0xD8E0EB, nightContrast: 0x000000, dawnContrast: 0xC9D3E0)
    /// A computer without a screenshot: an unlit window.
    static let unlitTone = Tone(night: 0x0E1628, dawn: 0xD5DDE8)

    // Ink
    static let inkTone = Tone(night: 0xE9EEF7, dawn: 0x142036, nightContrast: 0xFFFFFF, dawnContrast: 0x000814)
    static let inkSecondaryTone = Tone(night: 0xAAB5C9, dawn: 0x43516A, nightContrast: 0xD3DBE8, dawnContrast: 0x1E2A40)
    static let inkTertiaryTone = Tone(night: 0x8794AC, dawn: 0x535F77, nightContrast: 0xB8C3D6, dawnContrast: 0x2E3A52)

    // Lines
    /// Decorative separators only.
    static let hairlineTone = Tone(night: 0x24314D, dawn: 0xC7D1DE, nightContrast: 0x5C6C8F, dawnContrast: 0x6B7891)
    /// Outlines of controls (fields, secondary buttons): at least 3:1 on every surface.
    static let controlLineTone = Tone(night: 0x66779A, dawn: 0x717E93, nightContrast: 0x9AA9C6, dawnContrast: 0x46536A)

    // Light
    /// Lamplight: lit windows, the primary button, selection.
    static let lampTone = Tone(night: 0xF2B85B, dawn: 0xE5A03A, nightContrast: 0xFFC56A, dawnContrast: 0xC9831E)
    /// The edge of anything lamplit (primary buttons, the selected group, switches, a connected computer's
    /// window): at dawn the lamp itself is too pale to stand out from the sky, so its edge carries the 3:1.
    static let lampEdgeTone = Tone(night: 0xF2B85B, dawn: 0x9A5D0C, nightContrast: 0xFFC56A, dawnContrast: 0x6B3F04)
    /// Ink on lamplight.
    static let onLampTone = Tone(night: 0x1A1206, dawn: 0x1A1206)
    /// Lamplight as text (counts, links, the selected group).
    static let lampTextTone = Tone(night: 0xF5C57A, dawn: 0x8A5208, nightContrast: 0xFFD596, dawnContrast: 0x6B3F04)
    /// The horizon: status line, focus rings.
    static let horizonTone = Tone(night: 0x7CC4D4, dawn: 0x2B6A80, nightContrast: 0x9FDCEA, dawnContrast: 0x1B4E60)

    // Status (always with a word)
    static let connectedTone = Tone(night: 0x74D39C, dawn: 0x186E41, nightContrast: 0x92E6B4, dawnContrast: 0x125A35)
    static let dangerTone = Tone(night: 0xFF8E7E, dawn: 0xB0281E, nightContrast: 0xFFB0A4, dawnContrast: 0x8A1A12)

    /// The session window's letterbox: always night, so the remote screen is the picture.
    static let letterbox = NSColor(hex: 0x05080F)

    static var sky: Color { skyTone.color }
    static var surface: Color { surfaceTone.color }
    static var raised: Color { raisedTone.color }
    static var ground: Color { groundTone.color }
    static var unlit: Color { unlitTone.color }
    static var ink: Color { inkTone.color }
    static var inkSecondary: Color { inkSecondaryTone.color }
    static var inkTertiary: Color { inkTertiaryTone.color }
    static var hairline: Color { hairlineTone.color }
    static var controlLine: Color { controlLineTone.color }
    static var lamp: Color { lampTone.color }
    static var onLamp: Color { onLampTone.color }
    static var lampEdge: Color { lampEdgeTone.color }
    static var lampText: Color { lampTextTone.color }
    static var horizon: Color { horizonTone.color }
    static var connected: Color { connectedTone.color }
    static var danger: Color { dangerTone.color }
    /// The dimmed backdrop behind sheets and session overlays.
    static var scrim: Color { Color(nsColor: NSColor(hex: 0x03060C, alpha: 0.62)) }
}

// MARK: Type

/// Lexend (SIL OFL, bundled as a variable font) for all interface text.
enum TypeScale: CGFloat, CaseIterable {
    case caption = 11
    case footnote = 12
    case body = 13
    case callout = 15
    case title3 = 18
    case title2 = 22
    case title = 28
}

enum TypeWeight: CGFloat {
    case light = 300
    case regular = 400
    case medium = 500
    case semibold = 600
    case bold = 700
}

enum Typeface {
    static let family = "Lexend"

    /// Registers the bundled font once (Info.plist ATSApplicationFontsPath also does this; this is the fallback
    /// for previews and tests).
    static func register() {
        guard NSFont(name: family, size: 12) == nil,
              let url = Bundle.main.url(forResource: "Lexend-Variable", withExtension: "ttf", subdirectory: "Fonts")
                ?? Bundle.main.url(forResource: "Lexend-Variable", withExtension: "ttf") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }

    /// The Lexend instance at a weight (variation axis 'wght').
    static func nsFont(size: CGFloat, weight: TypeWeight) -> NSFont {
        let wght = 0x7767_6874 // 'wght'
        let descriptor = NSFontDescriptor(fontAttributes: [
            .family: family,
            NSFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [wght: weight.rawValue],
        ])
        return NSFont(descriptor: descriptor, size: size) ?? .systemFont(ofSize: size)
    }
}

extension Font {
    /// Interface text in Lexend.
    static func fs(_ size: TypeScale = .body, _ weight: TypeWeight = .regular) -> Font {
        Font(Typeface.nsFont(size: size.rawValue * TextSize.factor, weight: weight))
    }

    static func fs(size: CGFloat, _ weight: TypeWeight = .regular) -> Font {
        Font(Typeface.nsFont(size: size * TextSize.factor, weight: weight))
    }

    /// Addresses, fingerprints and key caps: Lexend with tabular-feeling spacing via the system monospaced digits
    /// isn't available, so addresses use Lexend too; fingerprints use the system monospaced font (data, not interface).
    static var fsFingerprint: Font { .system(size: 11 * TextSize.factor, weight: .regular, design: .monospaced) }
}

/// Larger text: Settings › General › Text Size scales every interface size.
enum TextSize {
    nonisolated(unsafe) static var factor: CGFloat = 1
}

// MARK: Space, shape, motion

enum Space {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let xxxl: CGFloat = 48
}

enum Radius {
    /// Chips, key caps.
    static let small: CGFloat = 6
    /// Buttons, fields.
    static let control: CGFloat = 8
    /// Computer windows in the library.
    static let tile: CGFloat = 10
    /// Sheets, panels, overlays.
    static let card: CGFloat = 14
}

enum Metrics {
    static let controlHeight: CGFloat = 28
    static let largeControlHeight: CGFloat = 34
    static let topStripHeight: CGFloat = 40
    static let horizonHeight: CGFloat = 30
    static let tileMinWidth: CGFloat = 220
    static let tileAspect: CGFloat = 16.0 / 10.0
    static let focusRing: CGFloat = 2
    static let hairline: CGFloat = 1
    static let libraryMinSize = CGSize(width: 560, height: 420)
}

enum Motion {
    static let quick: Double = 0.14
    static let standard: Double = 0.24

    /// An animation, or none when Reduce Motion is on.
    static func animation(_ reduceMotion: Bool, duration: Double = standard) -> Animation? {
        reduceMotion ? nil : .snappy(duration: duration)
    }
}
