import Foundation

/// Key combinations the Keys menu sends, because the Mac would act on them itself.
public enum SpecialCombination: String, CaseIterable, Identifiable, Sendable {
    case controlAltDelete
    case controlShiftEscape
    case windowsKey
    case lockWindows
    case altTab
    case altF4
    case printScreen
    case windowsR
    case windowsD
    case windowsE
    case controlAltF1
    case controlAltF2
    case controlAltF7
    case commandTab
    case commandSpace
    case forceQuit
    case lockMac

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .controlAltDelete: "Control-Alt-Delete"
        case .controlShiftEscape: "Task Manager (Control-Shift-Escape)"
        case .windowsKey: "Windows Key"
        case .lockWindows: "Lock (Windows-L)"
        case .altTab: "Switch Apps (Alt-Tab)"
        case .altF4: "Close Window (Alt-F4)"
        case .printScreen: "Print Screen"
        case .windowsR: "Run (Windows-R)"
        case .windowsD: "Show Desktop (Windows-D)"
        case .windowsE: "File Explorer (Windows-E)"
        case .controlAltF1: "Console 1 (Control-Alt-F1)"
        case .controlAltF2: "Console 2 (Control-Alt-F2)"
        case .controlAltF7: "Graphical Console (Control-Alt-F7)"
        case .commandTab: "Switch Apps (Command-Tab)"
        case .commandSpace: "Spotlight (Command-Space)"
        case .forceQuit: "Force Quit (Command-Option-Escape)"
        case .lockMac: "Lock Screen (Control-Command-Q)"
        }
    }

    /// Which combinations make sense for a remote system.
    public static func available(for system: RemoteSystem) -> [SpecialCombination] {
        switch system {
        case .windows:
            [.controlAltDelete, .controlShiftEscape, .windowsKey, .lockWindows, .altTab, .altF4, .printScreen, .windowsR, .windowsD, .windowsE]
        case .linux:
            [.controlAltDelete, .altTab, .altF4, .printScreen, .windowsKey, .controlAltF1, .controlAltF2, .controlAltF7]
        case .mac:
            [.commandTab, .commandSpace, .forceQuit, .lockMac]
        case .other:
            [.controlAltDelete, .altTab, .altF4, .printScreen, .windowsKey]
        }
    }

    /// The keys, pressed in order and released in reverse.
    public func keys(appleServer: Bool) -> [PCKey] {
        let command = appleServer ? PCKey(0x5B, extended: true, keysym: Keysym.hyperL) : PCKey.leftWindows
        let option = appleServer ? PCKey(0x38, keysym: Keysym.metaL) : PCKey.leftAlt
        switch self {
        case .controlAltDelete: return [.leftControl, .leftAlt, .delete]
        case .controlShiftEscape: return [.leftControl, .leftShift, .escape]
        case .windowsKey: return [.leftWindows]
        case .lockWindows: return [.leftWindows, .letterL]
        case .altTab: return [.leftAlt, .tab]
        case .altF4: return [.leftAlt, .function(4)]
        case .printScreen: return [.printScreen]
        case .windowsR: return [.leftWindows, .letterR]
        case .windowsD: return [.leftWindows, .letterD]
        case .windowsE: return [.leftWindows, .letterE]
        case .controlAltF1: return [.leftControl, .leftAlt, .function(1)]
        case .controlAltF2: return [.leftControl, .leftAlt, .function(2)]
        case .controlAltF7: return [.leftControl, .leftAlt, .function(7)]
        case .commandTab: return [command, .tab]
        case .commandSpace: return [command, .space]
        case .forceQuit: return [command, option, .escape]
        case .lockMac: return [.leftControl, command, PCKey(0x10, keysym: 0x71)]
        }
    }
}
