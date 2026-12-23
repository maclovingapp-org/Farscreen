import Foundation

/// X11 keysyms used by VNC.
public enum Keysym {
    public static let backSpace: UInt32 = 0xFF08, tab: UInt32 = 0xFF09, returnKey: UInt32 = 0xFF0D
    public static let pause: UInt32 = 0xFF13, scrollLock: UInt32 = 0xFF14, sysReq: UInt32 = 0xFF15
    public static let escape: UInt32 = 0xFF1B, delete: UInt32 = 0xFFFF
    public static let home: UInt32 = 0xFF50, left: UInt32 = 0xFF51, up: UInt32 = 0xFF52, right: UInt32 = 0xFF53
    public static let down: UInt32 = 0xFF54, pageUp: UInt32 = 0xFF55, pageDown: UInt32 = 0xFF56, end: UInt32 = 0xFF57
    public static let print: UInt32 = 0xFF61, insert: UInt32 = 0xFF63, menu: UInt32 = 0xFF67, numLock: UInt32 = 0xFF7F
    public static let kpEnter: UInt32 = 0xFF8D, kpMultiply: UInt32 = 0xFFAA, kpAdd: UInt32 = 0xFFAB
    public static let kpSeparator: UInt32 = 0xFFAC, kpSubtract: UInt32 = 0xFFAD, kpDecimal: UInt32 = 0xFFAE
    public static let kpDivide: UInt32 = 0xFFAF, kp0: UInt32 = 0xFFB0, kpEqual: UInt32 = 0xFFBD
    public static let f1: UInt32 = 0xFFBE
    public static let shiftL: UInt32 = 0xFFE1, shiftR: UInt32 = 0xFFE2, controlL: UInt32 = 0xFFE3, controlR: UInt32 = 0xFFE4
    public static let capsLock: UInt32 = 0xFFE5, metaL: UInt32 = 0xFFE7, metaR: UInt32 = 0xFFE8
    public static let altL: UInt32 = 0xFFE9, altR: UInt32 = 0xFFEA, superL: UInt32 = 0xFFEB, superR: UInt32 = 0xFFEC
    public static let hyperL: UInt32 = 0xFFED, hyperR: UInt32 = 0xFFEE
    public static let space: UInt32 = 0x0020
    public static let volumeDown: UInt32 = 0x1008_FF11, mute: UInt32 = 0x1008_FF12, volumeUp: UInt32 = 0x1008_FF13

    public static func function(_ n: Int) -> UInt32 { f1 + UInt32(n - 1) }

    /// The keysym for a character: Latin-1 maps directly, everything else is 0x01000000 + code point.
    public static func forCharacter(_ scalar: Unicode.Scalar) -> UInt32? {
        let v = scalar.value
        switch v {
        case 0x08: return backSpace
        case 0x09: return tab
        case 0x0A, 0x0D: return returnKey
        case 0x1B: return escape
        case 0x7F: return backSpace
        case 0x20...0x7E, 0xA0...0xFF: return v
        case 0..<0x20, 0x80..<0xA0: return nil
        case 0xF700...0xF8FF: return nil // AppKit function-key private-use characters
        default: return 0x0100_0000 + v
        }
    }
}

/// macOS virtual key codes (Carbon `kVK_…`).
public enum MacKey {
    public static let a: UInt16 = 0x00, s: UInt16 = 0x01, d: UInt16 = 0x02, f: UInt16 = 0x03, h: UInt16 = 0x04
    public static let g: UInt16 = 0x05, z: UInt16 = 0x06, x: UInt16 = 0x07, c: UInt16 = 0x08, v: UInt16 = 0x09
    public static let isoSection: UInt16 = 0x0A, b: UInt16 = 0x0B, q: UInt16 = 0x0C, w: UInt16 = 0x0D, e: UInt16 = 0x0E
    public static let r: UInt16 = 0x0F, y: UInt16 = 0x10, t: UInt16 = 0x11, l: UInt16 = 0x25, n: UInt16 = 0x2D, m: UInt16 = 0x2E
    public static let returnKey: UInt16 = 0x24, tab: UInt16 = 0x30, space: UInt16 = 0x31, grave: UInt16 = 0x32
    public static let delete: UInt16 = 0x33, escape: UInt16 = 0x35, rightCommand: UInt16 = 0x36, command: UInt16 = 0x37
    public static let shift: UInt16 = 0x38, capsLock: UInt16 = 0x39, option: UInt16 = 0x3A, control: UInt16 = 0x3B
    public static let rightShift: UInt16 = 0x3C, rightOption: UInt16 = 0x3D, rightControl: UInt16 = 0x3E, function: UInt16 = 0x3F
    public static let keypadEnter: UInt16 = 0x4C, help: UInt16 = 0x72, home: UInt16 = 0x73, pageUp: UInt16 = 0x74
    public static let forwardDelete: UInt16 = 0x75, end: UInt16 = 0x77, pageDown: UInt16 = 0x79
    public static let leftArrow: UInt16 = 0x7B, rightArrow: UInt16 = 0x7C, downArrow: UInt16 = 0x7D, upArrow: UInt16 = 0x7E
    public static let f1: UInt16 = 0x7A, f2: UInt16 = 0x78, f3: UInt16 = 0x63, f4: UInt16 = 0x76, f5: UInt16 = 0x60
    public static let f6: UInt16 = 0x61, f7: UInt16 = 0x62, f8: UInt16 = 0x64, f9: UInt16 = 0x65, f10: UInt16 = 0x6D
    public static let f11: UInt16 = 0x67, f12: UInt16 = 0x6F

    public static let modifiers: Set<UInt16> = [command, rightCommand, shift, rightShift, option, rightOption, control, rightControl, capsLock, function]
}

/// A key on a PC keyboard: its set-1 scancode (RDP) and its keysym (VNC).
public struct PCKey: Hashable, Sendable {
    public var scancode: UInt16
    public var extended: Bool
    public var keysym: UInt32

    public init(_ scancode: UInt16, extended: Bool = false, keysym: UInt32) {
        self.scancode = scancode
        self.extended = extended
        self.keysym = keysym
    }

    public static let leftControl = PCKey(0x1D, keysym: Keysym.controlL)
    public static let rightControl = PCKey(0x1D, extended: true, keysym: Keysym.controlR)
    public static let leftShift = PCKey(0x2A, keysym: Keysym.shiftL)
    public static let rightShift = PCKey(0x36, keysym: Keysym.shiftR)
    public static let leftAlt = PCKey(0x38, keysym: Keysym.altL)
    public static let rightAlt = PCKey(0x38, extended: true, keysym: Keysym.altR)
    public static let leftWindows = PCKey(0x5B, extended: true, keysym: Keysym.superL)
    public static let rightWindows = PCKey(0x5C, extended: true, keysym: Keysym.superR)
    public static let capsLock = PCKey(0x3A, keysym: Keysym.capsLock)
    public static let delete = PCKey(0x53, extended: true, keysym: Keysym.delete)
    public static let escape = PCKey(0x01, keysym: Keysym.escape)
    public static let tab = PCKey(0x0F, keysym: Keysym.tab)
    public static let space = PCKey(0x39, keysym: Keysym.space)
    public static let printScreen = PCKey(0x37, extended: true, keysym: Keysym.print)
    public static let pause = PCKey(0x45, extended: true, keysym: Keysym.pause)
    public static let scrollLock = PCKey(0x46, keysym: Keysym.scrollLock)
    public static let insert = PCKey(0x52, extended: true, keysym: Keysym.insert)
    public static let menu = PCKey(0x5D, extended: true, keysym: Keysym.menu)
    public static let letterL = PCKey(0x26, keysym: 0x6C)
    public static let letterD = PCKey(0x20, keysym: 0x64)
    public static let letterE = PCKey(0x12, keysym: 0x65)
    public static let letterR = PCKey(0x13, keysym: 0x72)
    public static let backSpace = PCKey(0x0E, keysym: Keysym.backSpace)
    public static func function(_ n: Int) -> PCKey {
        let codes: [UInt16] = [0x3B, 0x3C, 0x3D, 0x3E, 0x3F, 0x40, 0x41, 0x42, 0x43, 0x44, 0x57, 0x58]
        return PCKey(n <= 12 ? codes[n - 1] : UInt16(0x64 + n - 13), keysym: Keysym.function(n))
    }
}

/// Every Mac key and its PC equivalent. Letters and digits use the US (ANSI) positions; the remote computer's
/// own layout decides what they type when keys are sent as physical keys.
public enum KeyTable {
    /// Keys that never type text: always sent as keys, in both keyboard modes.
    public static let special: [UInt16: PCKey] = [
        MacKey.returnKey: PCKey(0x1C, keysym: Keysym.returnKey),
        MacKey.tab: PCKey.tab,
        MacKey.space: PCKey.space,
        MacKey.delete: PCKey.backSpace,
        MacKey.escape: PCKey.escape,
        MacKey.forwardDelete: PCKey.delete,
        MacKey.help: PCKey.insert,
        MacKey.home: PCKey(0x47, extended: true, keysym: Keysym.home),
        MacKey.end: PCKey(0x4F, extended: true, keysym: Keysym.end),
        MacKey.pageUp: PCKey(0x49, extended: true, keysym: Keysym.pageUp),
        MacKey.pageDown: PCKey(0x51, extended: true, keysym: Keysym.pageDown),
        MacKey.leftArrow: PCKey(0x4B, extended: true, keysym: Keysym.left),
        MacKey.rightArrow: PCKey(0x4D, extended: true, keysym: Keysym.right),
        MacKey.upArrow: PCKey(0x48, extended: true, keysym: Keysym.up),
        MacKey.downArrow: PCKey(0x50, extended: true, keysym: Keysym.down),
        MacKey.keypadEnter: PCKey(0x1C, extended: true, keysym: Keysym.kpEnter),
        0x6E: PCKey.menu,
        // Function keys
        MacKey.f1: PCKey.function(1), MacKey.f2: PCKey.function(2), MacKey.f3: PCKey.function(3),
        MacKey.f4: PCKey.function(4), MacKey.f5: PCKey.function(5), MacKey.f6: PCKey.function(6),
        MacKey.f7: PCKey.function(7), MacKey.f8: PCKey.function(8), MacKey.f9: PCKey.function(9),
        MacKey.f10: PCKey.function(10), MacKey.f11: PCKey.function(11), MacKey.f12: PCKey.function(12),
        0x69: PCKey.function(13), 0x6B: PCKey.function(14), 0x71: PCKey.function(15), 0x6A: PCKey.function(16),
        0x40: PCKey.function(17), 0x4F: PCKey.function(18), 0x50: PCKey.function(19), 0x5A: PCKey.function(20),
        // Keypad
        0x41: PCKey(0x53, keysym: Keysym.kpDecimal), 0x43: PCKey(0x37, keysym: Keysym.kpMultiply),
        0x45: PCKey(0x4E, keysym: Keysym.kpAdd), 0x47: PCKey(0x45, keysym: Keysym.numLock),
        0x4B: PCKey(0x35, extended: true, keysym: Keysym.kpDivide), 0x4E: PCKey(0x4A, keysym: Keysym.kpSubtract),
        0x51: PCKey(0x59, keysym: Keysym.kpEqual),
        0x52: PCKey(0x52, keysym: Keysym.kp0), 0x53: PCKey(0x4F, keysym: Keysym.kp0 + 1),
        0x54: PCKey(0x50, keysym: Keysym.kp0 + 2), 0x55: PCKey(0x51, keysym: Keysym.kp0 + 3),
        0x56: PCKey(0x4B, keysym: Keysym.kp0 + 4), 0x57: PCKey(0x4C, keysym: Keysym.kp0 + 5),
        0x58: PCKey(0x4D, keysym: Keysym.kp0 + 6), 0x59: PCKey(0x47, keysym: Keysym.kp0 + 7),
        0x5B: PCKey(0x48, keysym: Keysym.kp0 + 8), 0x5C: PCKey(0x49, keysym: Keysym.kp0 + 9),
        // Media keys
        0x48: PCKey(0x30, extended: true, keysym: Keysym.volumeUp),
        0x49: PCKey(0x2E, extended: true, keysym: Keysym.volumeDown),
        0x4A: PCKey(0x20, extended: true, keysym: Keysym.mute),
    ]

    /// Keys that type text, by US position: (scancode, unshifted keysym).
    public static let text: [UInt16: PCKey] = {
        let rows: [(UInt16, UInt16, Character)] = [
            (0x00, 0x1E, "a"), (0x01, 0x1F, "s"), (0x02, 0x20, "d"), (0x03, 0x21, "f"), (0x04, 0x23, "h"),
            (0x05, 0x22, "g"), (0x06, 0x2C, "z"), (0x07, 0x2D, "x"), (0x08, 0x2E, "c"), (0x09, 0x2F, "v"),
            (0x0A, 0x56, "<"), (0x0B, 0x30, "b"), (0x0C, 0x10, "q"), (0x0D, 0x11, "w"), (0x0E, 0x12, "e"),
            (0x0F, 0x13, "r"), (0x10, 0x15, "y"), (0x11, 0x14, "t"), (0x12, 0x02, "1"), (0x13, 0x03, "2"),
            (0x14, 0x04, "3"), (0x15, 0x05, "4"), (0x16, 0x07, "6"), (0x17, 0x06, "5"), (0x18, 0x0D, "="),
            (0x19, 0x0A, "9"), (0x1A, 0x08, "7"), (0x1B, 0x0C, "-"), (0x1C, 0x09, "8"), (0x1D, 0x0B, "0"),
            (0x1E, 0x1B, "]"), (0x1F, 0x18, "o"), (0x20, 0x16, "u"), (0x21, 0x1A, "["), (0x22, 0x17, "i"),
            (0x23, 0x19, "p"), (0x25, 0x26, "l"), (0x26, 0x24, "j"), (0x27, 0x28, "'"), (0x28, 0x25, "k"),
            (0x29, 0x27, ";"), (0x2A, 0x2B, "\\"), (0x2B, 0x33, ","), (0x2C, 0x35, "/"), (0x2D, 0x31, "n"),
            (0x2E, 0x32, "m"), (0x2F, 0x34, "."), (0x32, 0x29, "`"),
            (0x5D, 0x7D, "\\"), (0x5E, 0x73, "_"), (0x5F, 0x7E, ","),
        ]
        var table: [UInt16: PCKey] = [:]
        for (mac, scan, ch) in rows {
            table[mac] = PCKey(scan, keysym: ch.unicodeScalars.first!.value)
        }
        return table
    }()

    /// Either table.
    public static func pcKey(for macKey: UInt16) -> PCKey? { special[macKey] ?? text[macKey] }
}
