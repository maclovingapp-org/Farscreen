@testable import FarscreenCore
import Foundation
import Testing

struct AddressParserTests {
    @Test func plainHost() throws {
        #expect(try AddressParser.parse("studio.local") == ParsedAddress(host: "studio.local"))
    }

    @Test func hostAndPort() throws {
        #expect(try AddressParser.parse("10.0.0.5:5901") == ParsedAddress(host: "10.0.0.5", port: 5901))
        #expect(try AddressParser.parse("pc:3390", assuming: .rdp) == ParsedAddress(host: "pc", port: 3390))
    }

    @Test func vncDisplayNumberMeansPortOffset() throws {
        #expect(try AddressParser.parse("linuxbox:1").port == 5901)
        #expect(try AddressParser.parse("pc:1", assuming: .rdp).port == 1)
    }

    @Test func urlsCarryProtocolAndUser() throws {
        let a = try AddressParser.parse("vnc://anna@mac-mini.local:5900")
        #expect(a == ParsedAddress(host: "mac-mini.local", port: 5900, remoteProtocol: .vnc, username: "anna"))
        let b = try AddressParser.parse("rdp://WORKSTATION")
        #expect(b.remoteProtocol == .rdp && b.host == "WORKSTATION")
    }

    @Test func ipv6() throws {
        #expect(try AddressParser.parse("[fe80::1%en0]:5900") == ParsedAddress(host: "fe80::1%en0", port: 5900))
        #expect(try AddressParser.parse("2001:db8::7").host == "2001:db8::7")
    }

    @Test func rejectsNonsense() {
        #expect(throws: AddressParser.Failure.empty) { try AddressParser.parse("  ") }
        #expect(throws: AddressParser.Failure.invalidPort) { try AddressParser.parse("host:99999") }
        #expect(throws: AddressParser.Failure.invalidHost) { try AddressParser.parse("bad host!") }
    }
}

struct LibraryTests {
    func sample() -> LibraryDocument {
        LibraryDocument(computers: [
            Computer(name: "Studio Mac", host: "studio.local", remoteProtocol: .vnc, system: .mac, username: "anna", group: "Home"),
            Computer(name: "Build Box", host: "10.0.0.20", remoteProtocol: .vnc, system: .linux, group: "Office"),
            Computer(name: "Accounts PC", host: "acct-pc", remoteProtocol: .rdp, system: .windows, group: "Office"),
        ], groups: ["Office"])
    }

    @Test func searchMatchesEveryWord() {
        let lib = sample()
        #expect(lib.search("office windows").map(\.name) == ["Accounts PC"])
        #expect(lib.search("STUDIO").count == 1)
        #expect(lib.search("").count == 3)
        #expect(lib.search("", group: "Office").count == 2)
    }

    @Test func groupsIncludeOnesComputersUse() {
        #expect(sample().allGroups == ["Office", "Home"])
    }

    @Test func renameAndRemoveGroups() {
        var lib = sample()
        lib.renameGroup("Office", to: "Work")
        #expect(lib.computers.filter { $0.group == "Work" }.count == 2)
        #expect(lib.groups == ["Work"])
        lib.removeGroup("Work")
        #expect(lib.computers.allSatisfy { $0.group != "Work" })
        #expect(lib.computers.count == 3)
    }

    @Test func displayAddressHidesStandardPort() {
        var c = Computer(name: "x", host: "h", remoteProtocol: .rdp, system: .windows)
        #expect(c.displayAddress == "h")
        c.port = 3390
        #expect(c.displayAddress == "h:3390")
        c.host = "fe80::1"
        #expect(c.displayAddress == "[fe80::1]:3390")
    }

    @Test func oldFilesWithoutNewFieldsStillDecode() throws {
        let json = #"{"id":"6F9A1E2C-6C1B-4B0B-9C59-1B6B7E1D2A11","name":"Old","host":"h","protocol":"vnc","options":{"scaling":"actualSize"}}"#
        let c = try JSONDecoder().decode(Computer.self, from: Data(json.utf8))
        #expect(c.options.scaling == .actualSize)
        #expect(c.options.shareClipboard)
        #expect(c.system == .other)
    }
}

struct VersionedFileTests {
    func tempURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("farscreen-tests-\(UUID().uuidString)/Library.json")
    }

    @Test func roundTrip() throws {
        let file = VersionedFile<LibraryDocument>(url: tempURL(), currentVersion: 1)
        guard case .missing = file.load() else { Issue.record("expected missing"); return }
        let doc = LibraryDocument(computers: [Computer(name: "A", host: "a", remoteProtocol: .vnc, system: .mac)], groups: ["G"])
        try file.save(doc)
        guard case let .loaded(loaded) = file.load() else { Issue.record("expected loaded"); return }
        #expect(loaded == doc)
    }

    @Test func damagedFileIsSetAsideNotDeleted() throws {
        let url = tempURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: url)
        let file = VersionedFile<LibraryDocument>(url: url, currentVersion: 1)
        guard case let .damaged(aside?) = file.load() else { Issue.record("expected damaged"); return }
        #expect(FileManager.default.fileExists(atPath: aside.path))
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(try String(contentsOf: aside, encoding: .utf8) == "{ not json")
    }

    @Test func newerFormatIsRefusedAndLeftAlone() throws {
        let url = tempURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = #"{"format": 9, "value": {"computers": [], "groups": [], "future": true}}"#
        try Data(original.utf8).write(to: url)
        let file = VersionedFile<LibraryDocument>(url: url, currentVersion: 1)
        guard case let .newerFormat(version) = file.load() else { Issue.record("expected newer"); return }
        #expect(version == 9)
        #expect(try String(contentsOf: url, encoding: .utf8) == original)
    }
}

struct KnownIdentityTests {
    func presented(_ fp: String) -> PresentedIdentity {
        PresentedIdentity(endpoint: PresentedIdentity.endpoint(.rdp, host: "PC.local", port: 3389), kind: .tlsCertificate, fingerprint: fp)
    }

    @Test func firstSeenThenTrustedThenChanged() {
        let store = KnownIdentityStore(url: nil)
        #expect(store.check(presented("AA")) == .unknown)
        store.trust(presented("AA"))
        #expect(store.check(presented("AA")) == .trusted)
        guard case let .changed(previous) = store.check(presented("BB")) else { Issue.record("expected change"); return }
        #expect(previous.fingerprint == "AA")
    }

    @Test func endpointIsCaseInsensitiveForHost() {
        #expect(PresentedIdentity.endpoint(.rdp, host: "PC.Local", port: 3389) == "rdp://pc.local:3389")
    }

    @Test func persistsAcrossLaunches() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("farscreen-ids-\(UUID().uuidString).json")
        KnownIdentityStore(url: url).trust(presented("CC"))
        let reopened = KnownIdentityStore(url: url)
        #expect(reopened.check(presented("CC")) == .trusted)
        reopened.forgetAll()
        #expect(KnownIdentityStore(url: url).check(presented("CC")) == .unknown)
    }

    @Test func fingerprintFormat() {
        let fp = PresentedIdentity.fingerprint(of: Data("abc".utf8))
        #expect(fp.hasPrefix("BA:78:16:BF"))
        #expect(fp.split(separator: ":").count == 32)
    }
}

struct FramebufferTests {
    @Test func resizeKeepsPixelsAndMarksAllDirty() {
        let fb = Framebuffer()
        fb.resize(width: 4, height: 4)
        fb.write { p, row, _, _ in
            p.storeBytes(of: UInt32(0xFF11_2233), toByteOffset: 0, as: UInt32.self)
            return [PixelRect(x: 0, y: 0, width: 1, height: 1)]
        }
        fb.resize(width: 8, height: 2)
        var dirty: [PixelRect] = []
        fb.drain { p, _, size, _, rects in
            #expect(size == PixelSize(width: 8, height: 2))
            #expect(p.load(as: UInt32.self) == 0xFF11_2233)
            dirty = rects
        }
        #expect(dirty == [PixelRect(x: 0, y: 0, width: 8, height: 2)])
        #expect(!fb.drain { _, _, _, _, _ in })
    }

    @Test func dirtyRectsAreClippedAndMerged() {
        let fb = Framebuffer()
        fb.resize(width: 100, height: 100)
        fb.drain { _, _, _, _, _ in }
        fb.write { _, _, _, _ in [PixelRect(x: 90, y: 90, width: 50, height: 50), PixelRect(x: 0, y: 0, width: 10, height: 10), PixelRect(x: 10, y: 0, width: 10, height: 10)] }
        var dirty: [PixelRect] = []
        fb.drain { _, _, _, _, rects in dirty = rects }
        #expect(dirty.contains(PixelRect(x: 90, y: 90, width: 10, height: 10)))
        #expect(dirty.contains(PixelRect(x: 0, y: 0, width: 20, height: 10)))
    }

    @Test func manySmallChangesCollapse() {
        let fb = Framebuffer()
        fb.resize(width: 1000, height: 1000)
        fb.drain { _, _, _, _, _ in }
        fb.write { _, _, _, _ in (0..<200).map { PixelRect(x: ($0 * 37) % 990, y: ($0 * 53) % 990, width: 2, height: 2) } }
        var count = 0
        fb.drain { _, _, _, _, rects in count = rects.count }
        #expect(count <= 64)
    }
}

struct ReconnectPolicyTests {
    @Test func backsOffThenHolds() {
        let p = ReconnectPolicy()
        #expect(p.delay(beforeAttempt: 1) == .seconds(1))
        #expect(p.delay(beforeAttempt: 4) == .seconds(5))
        #expect(p.delay(beforeAttempt: 50) == .seconds(30))
    }

    @Test func onlyNetworkTroubleRetries() {
        #expect(SessionError.networkLost.isRetryable)
        #expect(!SessionError.authenticationFailed(nil).isRetryable)
        #expect(!SessionError.identityRejected.isRetryable)
    }
}

struct KeyboardLayoutTests {
    @Test func knownLayouts() {
        #expect(KeyboardLayouts.windowsLayoutID(forInputSource: "com.apple.keylayout.German") == 0x0407)
        #expect(KeyboardLayouts.windowsLayoutID(forInputSource: "com.apple.keylayout.French") == 0x040C)
        #expect(KeyboardLayouts.windowsLayoutID(forInputSource: "com.apple.keylayout.Dvorak") == 0x0001_0409)
        #expect(KeyboardLayouts.windowsLayoutID(forInputSource: "com.apple.inputmethod.Kotoeri.Japanese") == 0xE001_0411)
        #expect(KeyboardLayouts.windowsLayoutID(forInputSource: "org.example.Unknown") == 0x0409)
    }
}
