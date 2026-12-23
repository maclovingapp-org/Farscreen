import Foundation

/// One thing to send to the remote keyboard.
public enum KeyAction: Hashable, Sendable {
    /// A key by its keysym (VNC). `scancode` is set when the physical key is known (for servers that accept
    /// scancodes alongside keysyms).
    case keysym(UInt32, down: Bool, scancode: UInt16? = nil)
    /// A physical key by its PC scancode (RDP).
    case scancode(UInt16, extended: Bool, down: Bool)
    /// A typed character as a UTF-16 unit (RDP).
    case unicode(UInt16, down: Bool)

    public var isDown: Bool {
        switch self {
        case let .keysym(_, down, _), let .scancode(_, _, down), let .unicode(_, down): down
        }
    }

    /// The matching release for a press.
    public var released: KeyAction {
        switch self {
        case let .keysym(k, _, s): .keysym(k, down: false, scancode: s)
        case let .scancode(s, e, _): .scancode(s, extended: e, down: false)
        case let .unicode(u, _): .unicode(u, down: false)
        }
    }
}

/// The modifier keys held on the Mac.
public struct KeyModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let shift = KeyModifiers(rawValue: 1 << 0)
    public static let control = KeyModifiers(rawValue: 1 << 1)
    public static let option = KeyModifiers(rawValue: 1 << 2)
    public static let command = KeyModifiers(rawValue: 1 << 3)
    public static let capsLock = KeyModifiers(rawValue: 1 << 4)
    public static let function = KeyModifiers(rawValue: 1 << 5)
}

/// A key event from the Mac, stripped down to what the translator needs (so it can be tested without AppKit).
public struct KeyInput: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case down(isRepeat: Bool)
        case up
        /// A modifier key changed: `down` tells whether it's now pressed.
        case modifier(down: Bool)
    }

    public var keyCode: UInt16
    public var kind: Kind
    /// What the Mac's layout typed (`NSEvent.characters`). Empty for a dead key.
    public var characters: String
    /// The same key without Option and Control (`NSEvent.charactersIgnoringModifiers`).
    public var baseCharacters: String
    public var modifiers: KeyModifiers

    public init(keyCode: UInt16, kind: Kind, characters: String = "", baseCharacters: String = "", modifiers: KeyModifiers = []) {
        self.keyCode = keyCode
        self.kind = kind
        self.characters = characters
        self.baseCharacters = baseCharacters
        self.modifiers = modifiers
    }
}

/// Who receives the keys.
public struct KeyTarget: Hashable, Sendable {
    public enum Wire: Hashable, Sendable {
        /// VNC: keysyms. `appleServer` uses the keysyms Apple's Screen Sharing expects for Command and Option.
        case vnc(appleServer: Bool)
        /// RDP: scancodes and Unicode characters.
        case rdp
    }

    public var wire: Wire
    public var system: RemoteSystem
    public var commandKey: CommandKeyMapping
    public var mode: KeyboardMode
    /// Option always sends Alt (Windows and Linux), instead of typing the Mac's special characters.
    public var optionIsAlt: Bool

    public init(wire: Wire, system: RemoteSystem, commandKey: CommandKeyMapping = .control, mode: KeyboardMode = .characters,
                optionIsAlt: Bool = false) {
        self.wire = wire
        self.system = system
        self.commandKey = commandKey
        self.mode = mode
        self.optionIsAlt = optionIsAlt
    }

    var isMac: Bool { system == .mac }
}

/// Turns Mac key events into what the remote computer expects, for one session.
///
/// It remembers what it sent for each pressed key, so every press gets exactly the matching release even when
/// modifiers change in between, and `releaseAll()` can lift everything when the window loses focus.
///
/// Rules, for Windows and Linux in Characters mode (the default):
/// - Command sends Control (or the Windows key, if chosen); Control sends Control; Shift sends Shift.
/// - Option is held back. If Option changes the character (⌥2 → ™, or ⌥L → @ on a German layout), the
///   character is sent on its own; an Option dead key waits for the composed character. If Option doesn't
///   change the key (⌥F4, ⌥Tab), Alt is sent first, as Windows expects. `optionIsAlt` makes Option plain Alt.
/// - With Command or Control held, the base key is sent, so shortcuts work whatever the character.
/// - Dead keys send nothing until they compose; then the finished character is sent.
/// For a Mac on the other end, keys and modifiers go through as they are, and the remote Mac's layout types.
public final class KeyboardTranslator {
    public var target: KeyTarget
    /// Releases to send for each Mac key currently pressed.
    private var pressed: [UInt16: [KeyAction]] = [:]
    /// Releases for the modifier keys sent to the remote computer.
    private var sentModifiers: [UInt16: [KeyAction]] = [:]
    /// Option keys held on the Mac but not yet sent (Characters mode, Windows and Linux).
    private var heldOption: Set<UInt16> = []

    public init(target: KeyTarget) {
        self.target = target
    }

    public func translate(_ input: KeyInput) -> [KeyAction] {
        switch input.kind {
        case let .modifier(down):
            return down ? modifierDown(input.keyCode) : modifierUp(input.keyCode)
        case .down:
            return keyDown(input)
        case .up:
            return pressed.removeValue(forKey: input.keyCode) ?? []
        }
    }

    /// Releases everything sent and still held (focus lost, window closed, session paused).
    public func releaseAll() -> [KeyAction] {
        var actions: [KeyAction] = []
        for (_, releases) in pressed { actions += releases }
        for (_, releases) in sentModifiers { actions += releases }
        pressed.removeAll()
        sentModifiers.removeAll()
        heldOption.removeAll()
        return actions
    }

    /// The presses and releases for a key combination such as Control-Alt-Delete.
    public func combination(_ keys: [PCKey]) -> [KeyAction] {
        let downs = keys.map { press($0) }
        return downs + downs.reversed().map(\.released)
    }

    public var hasKeysDown: Bool { !pressed.isEmpty || !sentModifiers.isEmpty }

    // MARK: Modifiers

    private func modifierKey(for code: UInt16) -> PCKey? {
        let mac = target.isMac
        let apple: Bool = if case .vnc(true) = target.wire { true } else { false }
        switch code {
        case MacKey.shift: return .leftShift
        case MacKey.rightShift: return .rightShift
        case MacKey.control: return .leftControl
        case MacKey.rightControl: return .rightControl
        case MacKey.option:
            return mac && apple ? PCKey(0x38, keysym: Keysym.metaL) : .leftAlt
        case MacKey.rightOption:
            return mac && apple ? PCKey(0x38, extended: true, keysym: Keysym.metaR) : .rightAlt
        case MacKey.command:
            if mac { return apple ? PCKey(0x5B, extended: true, keysym: Keysym.hyperL) : .leftWindows }
            return target.commandKey == .control ? .leftControl : .leftWindows
        case MacKey.rightCommand:
            if mac { return apple ? PCKey(0x5C, extended: true, keysym: Keysym.hyperR) : .rightWindows }
            return target.commandKey == .control ? .rightControl : .rightWindows
        case MacKey.capsLock: return .capsLock
        default: return nil
        }
    }

    private func modifierDown(_ code: UInt16) -> [KeyAction] {
        if code == MacKey.capsLock {
            // In Characters mode the Mac already types capitals. With physical keys, Caps Lock is a toggle press.
            guard target.mode == .keys || target.isMac else { return [] }
            let a = press(.capsLock)
            return [a, a.released]
        }
        guard let key = modifierKey(for: code), sentModifiers[code] == nil else { return [] }
        if (code == MacKey.option || code == MacKey.rightOption), !target.isMac, target.mode == .characters, !target.optionIsAlt {
            heldOption.insert(code)
            return []
        }
        let a = press(key)
        sentModifiers[code] = [a.released]
        return [a]
    }

    private func modifierUp(_ code: UInt16) -> [KeyAction] {
        if code == MacKey.capsLock {
            guard target.mode == .keys || target.isMac else { return [] }
            let a = press(.capsLock)
            return [a, a.released]
        }
        heldOption.remove(code)
        return sentModifiers.removeValue(forKey: code) ?? []
    }

    /// Sends Alt for any Option held back.
    private func flushHeldOption() -> [KeyAction] {
        var actions: [KeyAction] = []
        for code in heldOption.sorted() {
            guard let key = modifierKey(for: code) else { continue }
            let a = press(key)
            sentModifiers[code] = [a.released]
            actions.append(a)
        }
        heldOption.removeAll()
        return actions
    }

    // MARK: Keys

    private func keyDown(_ input: KeyInput) -> [KeyAction] {
        // A repeat of a key already down: send the same presses again (remote auto-repeat).
        if case .down(isRepeat: true) = input.kind, let releases = pressed[input.keyCode] {
            return releases.map { r in
                switch r {
                case let .keysym(k, _, s): .keysym(k, down: true, scancode: s)
                case let .scancode(s, e, _): .scancode(s, extended: e, down: true)
                case let .unicode(u, _): .unicode(u, down: true)
                }
            }
        }
        if let previous = pressed.removeValue(forKey: input.keyCode) {
            // A press without a release (focus quirks): release it first.
            return previous + keyDown(input)
        }

        let shortcut = !input.modifiers.intersection([.command, .control]).isEmpty
            || (target.optionIsAlt && input.modifiers.contains(.option))

        if let key = KeyTable.special[input.keyCode] {
            let flush = flushHeldOption()
            let a = press(key)
            pressed[input.keyCode] = [a.released]
            return flush + [a]
        }

        if target.isMac {
            // The remote Mac types with its own layout: send the base key with the modifiers already down.
            return sendBase(input)
        }

        if target.mode == .keys {
            return flushHeldOption() + sendPhysical(input)
        }

        if shortcut {
            return flushHeldOption() + sendBase(input)
        }

        if !heldOption.isEmpty {
            let typed = input.characters
            if typed.isEmpty { return [] } // an Option dead key (⌥E, ⌥U): wait for the composed character
            if typed != input.baseCharacters {
                return sendText(typed, keyCode: input.keyCode)
            }
            return flushHeldOption() + sendBase(input)
        }

        return sendText(input.characters, keyCode: input.keyCode)
    }

    /// The key without Option's effect: for shortcuts, and for a Mac on the other end.
    private func sendBase(_ input: KeyInput) -> [KeyAction] {
        switch target.wire {
        case .rdp:
            return sendPhysical(input)
        case .vnc:
            var base = input.baseCharacters
            // A shifted letter is sent as the capital, with Shift already down; anything else stays as typed.
            if base.isEmpty, let key = KeyTable.text[input.keyCode] {
                base = String(Unicode.Scalar(key.keysym)!)
            }
            guard let scalar = base.unicodeScalars.first, let sym = Keysym.forCharacter(scalar) else {
                return sendPhysical(input)
            }
            let a = KeyAction.keysym(sym, down: true, scancode: KeyTable.text[input.keyCode]?.scancode)
            pressed[input.keyCode] = [a.released]
            return [a]
        }
    }

    private func sendPhysical(_ input: KeyInput) -> [KeyAction] {
        guard let key = KeyTable.pcKey(for: input.keyCode) else { return [] }
        let a: KeyAction
        switch target.wire {
        case .rdp: a = .scancode(key.scancode, extended: key.extended, down: true)
        case .vnc:
            // Without a scancode-capable server, the keysym of the base character is the best guess.
            if let scalar = input.baseCharacters.unicodeScalars.first, let sym = Keysym.forCharacter(scalar) {
                a = .keysym(sym, down: true, scancode: key.scancode)
            } else {
                a = .keysym(key.keysym, down: true, scancode: key.scancode)
            }
        }
        pressed[input.keyCode] = [a.released]
        return [a]
    }

    /// Typed characters. A single character is held like a key; several (a dead key that didn't compose)
    /// are typed at once.
    private func sendText(_ text: String, keyCode: UInt16) -> [KeyAction] {
        guard !text.isEmpty else { return [] } // dead key: wait for the composed character
        var presses: [KeyAction] = []
        switch target.wire {
        case .vnc:
            for scalar in text.unicodeScalars {
                if let sym = Keysym.forCharacter(scalar) { presses.append(.keysym(sym, down: true)) }
            }
        case .rdp:
            for unit in text.utf16 where unit >= 0x20 && unit != 0x7F {
                presses.append(.unicode(unit, down: true))
            }
        }
        if presses.count == 1 {
            pressed[keyCode] = [presses[0].released]
            return presses
        }
        return presses.flatMap { [$0, $0.released] }
    }

    private func press(_ key: PCKey) -> KeyAction {
        switch target.wire {
        case .rdp: .scancode(key.scancode, extended: key.extended, down: true)
        case .vnc: .keysym(key.keysym, down: true, scancode: key.scancode)
        }
    }
}
