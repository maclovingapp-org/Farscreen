@testable import FarscreenCore
import Testing

/// Key mapping per protocol and target system. Key codes are the Mac's; characters are what a real layout
/// would produce.
struct KeyboardTranslatorTests {
    func down(_ code: UInt16, _ chars: String, base: String? = nil, _ mods: KeyModifiers = []) -> KeyInput {
        KeyInput(keyCode: code, kind: .down(isRepeat: false), characters: chars, baseCharacters: base ?? chars, modifiers: mods)
    }

    func up(_ code: UInt16) -> KeyInput { KeyInput(keyCode: code, kind: .up) }
    func mod(_ code: UInt16, _ isDown: Bool) -> KeyInput { KeyInput(keyCode: code, kind: .modifier(down: isDown)) }

    // MARK: VNC to Linux

    @Test func typingSendsCharacterKeysyms() {
        let t = KeyboardTranslator(target: KeyTarget(wire: .vnc(appleServer: false), system: .linux))
        #expect(t.translate(down(MacKey.a, "a")) == [.keysym(0x61, down: true)])
        #expect(t.translate(up(MacKey.a)) == [.keysym(0x61, down: false)])
        // Punctuation and non-Latin-1 characters
        #expect(t.translate(down(0x2B, ",")) == [.keysym(0x2C, down: true)])
        #expect(t.translate(down(0x12, "€")) == [.keysym(0x0100_20AC, down: true)])
        #expect(!t.hasKeysDown == false)
    }

    @Test func commandBecomesControlForShortcuts() {
        let t = KeyboardTranslator(target: KeyTarget(wire: .vnc(appleServer: false), system: .linux, commandKey: .control))
        #expect(t.translate(mod(MacKey.command, true)) == [.keysym(Keysym.controlL, down: true, scancode: 0x1D)])
        // ⌘C: AppKit reports "c" for both; the base key goes out under Control.
        #expect(t.translate(down(MacKey.c, "c", base: "c", [.command])) == [.keysym(0x63, down: true, scancode: 0x2E)])
        #expect(t.translate(up(MacKey.c)) == [.keysym(0x63, down: false, scancode: 0x2E)])
        #expect(t.translate(mod(MacKey.command, false)) == [.keysym(Keysym.controlL, down: false, scancode: 0x1D)])
        #expect(!t.hasKeysDown)
    }

    @Test func commandCanBeTheWindowsKey() {
        let t = KeyboardTranslator(target: KeyTarget(wire: .rdp, system: .windows, commandKey: .windowsKey))
        #expect(t.translate(mod(MacKey.command, true)) == [.scancode(0x5B, extended: true, down: true)])
    }

    @Test func optionThatTypesACharacterSendsOnlyTheCharacter() {
        // German layout: ⌥L types @. Windows must receive @, not Alt+L.
        let t = KeyboardTranslator(target: KeyTarget(wire: .rdp, system: .windows))
        #expect(t.translate(mod(MacKey.option, true)) == [])
        #expect(t.translate(down(MacKey.l, "@", base: "l", [.option])) == [.unicode(0x40, down: true)])
        #expect(t.translate(up(MacKey.l)) == [.unicode(0x40, down: false)])
        #expect(t.translate(mod(MacKey.option, false)) == [])
        #expect(!t.hasKeysDown)
    }

    @Test func optionWithAKeyThatTypesNothingNewIsAlt() {
        // ⌥F4 closes a window on Windows: Alt goes down first.
        let t = KeyboardTranslator(target: KeyTarget(wire: .rdp, system: .windows))
        _ = t.translate(mod(MacKey.option, true))
        #expect(t.translate(down(0x76, "\u{F707}", base: "\u{F707}", [.option])) ==
                [.scancode(0x38, extended: false, down: true), .scancode(0x3E, extended: false, down: true)])
        #expect(t.translate(up(0x76)) == [.scancode(0x3E, extended: false, down: false)])
        #expect(t.translate(mod(MacKey.option, false)) == [.scancode(0x38, extended: false, down: false)])
    }

    @Test func deadKeysWaitForTheComposedCharacter() {
        let t = KeyboardTranslator(target: KeyTarget(wire: .vnc(appleServer: false), system: .linux))
        // ⌥E is a dead key on US; then E gives é.
        _ = t.translate(mod(MacKey.option, true))
        #expect(t.translate(down(MacKey.e, "", base: "e", [.option])) == [])
        #expect(t.translate(up(MacKey.e)) == [])
        #expect(t.translate(mod(MacKey.option, false)) == [])
        #expect(t.translate(down(MacKey.e, "é", base: "e")) == [.keysym(0xE9, down: true)])
        let plain = KeyboardTranslator(target: KeyTarget(wire: .vnc(appleServer: false), system: .linux))
        // A dead key from a layout where it needs no modifier (´ on German): nothing, then é.
        #expect(plain.translate(down(0x18, "", base: "´")) == [])
        #expect(plain.translate(up(0x18)) == [])
        #expect(plain.translate(down(MacKey.e, "é", base: "e")) == [.keysym(0xE9, down: true)])
    }

    @Test func optionCanBeAlwaysAlt() {
        let t = KeyboardTranslator(target: KeyTarget(wire: .rdp, system: .windows, optionIsAlt: true))
        #expect(t.translate(mod(MacKey.option, true)) == [.scancode(0x38, extended: false, down: true)])
        #expect(t.translate(down(0x03, "ƒ", base: "f", [.option])) == [.scancode(0x21, extended: false, down: true)])
    }

    @Test func deadKeyThatDoesNotComposeTypesBoth() {
        let t = KeyboardTranslator(target: KeyTarget(wire: .rdp, system: .windows))
        let actions = t.translate(down(MacKey.x, "´x", base: "x"))
        #expect(actions == [.unicode(0xB4, down: true), .unicode(0xB4, down: false), .unicode(0x78, down: true), .unicode(0x78, down: false)])
        #expect(t.translate(up(MacKey.x)) == [])
    }

    @Test func specialKeysAreAlwaysKeys() {
        let t = KeyboardTranslator(target: KeyTarget(wire: .rdp, system: .windows))
        #expect(t.translate(down(MacKey.forwardDelete, "\u{F728}")) == [.scancode(0x53, extended: true, down: true)])
        #expect(t.translate(down(MacKey.returnKey, "\r")) == [.scancode(0x1C, extended: false, down: true)])
        #expect(t.translate(down(MacKey.leftArrow, "\u{F702}")) == [.scancode(0x4B, extended: true, down: true)])
        let v = KeyboardTranslator(target: KeyTarget(wire: .vnc(appleServer: false), system: .linux))
        #expect(v.translate(down(MacKey.delete, "\u{7F}")) == [.keysym(Keysym.backSpace, down: true, scancode: 0x0E)])
        #expect(v.translate(down(MacKey.f5, "\u{F708}")) == [.keysym(Keysym.function(5), down: true, scancode: 0x3F)])
    }

    @Test func physicalKeysModeSendsScancodes() {
        let t = KeyboardTranslator(target: KeyTarget(wire: .rdp, system: .windows, mode: .keys))
        #expect(t.translate(down(MacKey.z, "y")) == [.scancode(0x2C, extended: false, down: true)])
        #expect(t.translate(mod(MacKey.option, true)) == [.scancode(0x38, extended: false, down: true)])
        #expect(t.translate(mod(MacKey.capsLock, true)) == [.scancode(0x3A, extended: false, down: true), .scancode(0x3A, extended: false, down: false)])
    }

    @Test func capsLockIsIgnoredWhenTypingCharacters() {
        let t = KeyboardTranslator(target: KeyTarget(wire: .rdp, system: .windows))
        #expect(t.translate(mod(MacKey.capsLock, true)) == [])
        #expect(t.translate(down(MacKey.a, "A", base: "a", [.capsLock])) == [.unicode(0x41, down: true)])
    }

    @Test func repeatsResendThePress() {
        let t = KeyboardTranslator(target: KeyTarget(wire: .vnc(appleServer: false), system: .linux))
        _ = t.translate(down(MacKey.a, "a"))
        let repeated = t.translate(KeyInput(keyCode: MacKey.a, kind: .down(isRepeat: true), characters: "a", baseCharacters: "a"))
        #expect(repeated == [.keysym(0x61, down: true)])
    }

    @Test func releaseMatchesPressEvenIfModifiersChangeBetween() {
        let t = KeyboardTranslator(target: KeyTarget(wire: .vnc(appleServer: false), system: .linux))
        _ = t.translate(mod(MacKey.shift, true))
        #expect(t.translate(down(MacKey.a, "A", base: "A", [.shift])) == [.keysym(0x41, down: true)])
        _ = t.translate(mod(MacKey.shift, false))
        #expect(t.translate(up(MacKey.a)) == [.keysym(0x41, down: false)])
    }

    @Test func releaseAllLiftsEverything() {
        let t = KeyboardTranslator(target: KeyTarget(wire: .rdp, system: .windows))
        _ = t.translate(mod(MacKey.control, true))
        _ = t.translate(down(MacKey.a, "\u{1}", base: "a", [.control]))
        let released = Set(t.releaseAll())
        #expect(released == [.scancode(0x1D, extended: false, down: false), .scancode(0x1E, extended: false, down: false)])
        #expect(!t.hasKeysDown)
    }

    // MARK: Mac on the other end

    @Test func appleScreenSharingGetsItsOwnModifierKeysyms() {
        let t = KeyboardTranslator(target: KeyTarget(wire: .vnc(appleServer: true), system: .mac))
        #expect(t.translate(mod(MacKey.command, true)) == [.keysym(Keysym.hyperL, down: true, scancode: 0x5B)])
        #expect(t.translate(mod(MacKey.option, true)) == [.keysym(Keysym.metaL, down: true, scancode: 0x38)])
        // ⌥⌘ plus a letter: the base key, so the remote Mac's own layout decides.
        #expect(t.translate(down(MacKey.e, "´", base: "e", [.command, .option])) == [.keysym(0x65, down: true, scancode: 0x12)])
    }

    @Test func combinations() {
        let t = KeyboardTranslator(target: KeyTarget(wire: .rdp, system: .windows))
        let cad = t.combination(SpecialCombination.controlAltDelete.keys(appleServer: false))
        #expect(cad == [
            .scancode(0x1D, extended: false, down: true), .scancode(0x38, extended: false, down: true), .scancode(0x53, extended: true, down: true),
            .scancode(0x53, extended: true, down: false), .scancode(0x38, extended: false, down: false), .scancode(0x1D, extended: false, down: false),
        ])
        #expect(SpecialCombination.available(for: .mac).contains(.forceQuit))
        #expect(!SpecialCombination.available(for: .mac).contains(.controlAltDelete))
    }

    @Test func keysymsForCharacters() {
        #expect(Keysym.forCharacter("A") == 0x41)
        #expect(Keysym.forCharacter("ß") == 0xDF)
        #expect(Keysym.forCharacter("Ж") == 0x0100_0416)
        #expect(Keysym.forCharacter("\u{F700}") == nil)
        #expect(Keysym.forCharacter("\r") == Keysym.returnKey)
    }
}
