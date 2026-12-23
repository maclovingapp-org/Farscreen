import FarscreenCore
import SwiftUI

/// Adding or editing a computer, as a card over the library.
struct ComputerEditor: View {
    let original: Computer
    let isNew: Bool
    let onSave: (Computer, String?) -> Void
    let onCancel: () -> Void

    @Environment(AppModel.self) private var model
    @State private var c: Computer
    @State private var address: String
    @State private var password = ""
    @State private var passwordChanged = false
    @State private var showOptions = false
    @State private var addressError: String?
    @State private var newGroup = ""
    @State private var contentHeight: CGFloat = 400
    @FocusState private var focus: Field?

    enum Field: Hashable { case name, address, user, password, domain, group }

    init(original: Computer, isNew: Bool, onSave: @escaping (Computer, String?) -> Void, onCancel: @escaping () -> Void) {
        self.original = original
        self.isNew = isNew
        self.onSave = onSave
        self.onCancel = onCancel
        _c = State(initialValue: original)
        _address = State(initialValue: original.displayAddress)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(isNew ? "Add Computer" : "Edit “\(original.name)”")
                .font(.fs(.title3, .semibold))
                .foregroundStyle(Palette.ink)
                .padding([.horizontal, .top], Space.xl)
                .padding(.bottom, Space.l)
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    basics
                    signIn
                    groupRow
                    optionsDisclosure
                }
                .padding(.horizontal, Space.xl)
                .padding(.bottom, Space.l)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(contentHeight, 540))
            Hairline()
            HStack {
                if c.bonjour != nil {
                    Text("Found on this network").font(.fs(.footnote)).foregroundStyle(Palette.inkTertiary)
                }
                Spacer()
                Button("Cancel", action: onCancel).buttonStyle(SecondaryButtonStyle()).keyboardShortcut(.cancelAction)
                Button(isNew ? "Add Computer" : "Save", action: save).buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty && c.bonjour == nil)
            }
            .padding(Space.l)
        }
        .frame(width: 480)
        .onAppear { focus = isNew && c.bonjour == nil ? .address : .name }
    }

    private var basics: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            FieldRow(label: "Address", note: addressError ?? addressNote) {
                TextField("", text: $address, prompt: Text("mac-mini.local, 192.168.1.20 or pc:3390").foregroundStyle(Palette.inkTertiary))
                    .textFieldStyle(FarscreenFieldStyle(focused: focus == .address))
                    .focused($focus, equals: .address)
                    .disabled(c.bonjour != nil)
                    .onChange(of: address) { _, new in applyAddress(new) }
                    .accessibilityLabel("Address")
            }
            FieldRow(label: "Name") {
                TextField("", text: $c.name, prompt: Text(defaultName).foregroundStyle(Palette.inkTertiary))
                    .textFieldStyle(FarscreenFieldStyle(focused: focus == .name))
                    .focused($focus, equals: .name)
                    .accessibilityLabel("Name")
            }
            HStack(alignment: .top, spacing: Space.l) {
                FieldRow(label: "Connect with") {
                    SegmentedChoice(options: [(RemoteProtocol.vnc, "VNC"), (.rdp, "Remote Desktop")],
                                    selection: Binding(get: { c.remoteProtocol }, set: { setProtocol($0) }), label: "Connect with")
                }
                FieldRow(label: "It’s a") {
                    ChoiceMenu(label: "System", options: RemoteSystem.allCases.map { ($0, $0.displayName) }, selection: $c.system)
                        .frame(width: 110)
                }
            }
        }
    }

    private var addressNote: String? {
        if c.remoteProtocol == .vnc && c.system == .mac { return "VNC reaches a Mac’s Screen Sharing: turn it on in System Settings › General › Sharing." }
        if c.remoteProtocol == .vnc { return "VNC reaches Linux and other VNC servers." }
        if c.remoteProtocol == .rdp { return "Windows needs Remote Desktop turned on (Pro, Enterprise or Server editions)." }
        return nil
    }

    private var signIn: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            HStack(alignment: .top, spacing: Space.l) {
                FieldRow(label: c.remoteProtocol == .vnc && c.system != .mac ? "User name (if the server asks)" : "User name") {
                    TextField("", text: $c.username)
                        .textFieldStyle(FarscreenFieldStyle(focused: focus == .user))
                        .focused($focus, equals: .user)
                        .accessibilityLabel("User name")
                }
                if c.remoteProtocol == .rdp {
                    FieldRow(label: "Domain (optional)") {
                        TextField("", text: $c.domain)
                            .textFieldStyle(FarscreenFieldStyle(focused: focus == .domain))
                            .focused($focus, equals: .domain)
                            .frame(width: 140)
                            .accessibilityLabel("Domain")
                    }
                }
            }
            FieldRow(label: "Password", note: passwordNote) {
                SecureField("", text: $password, prompt: Text(hasSaved && !passwordChanged ? "Saved in the Keychain" : "").foregroundStyle(Palette.inkTertiary))
                    .textFieldStyle(FarscreenFieldStyle(focused: focus == .password))
                    .focused($focus, equals: .password)
                    .onChange(of: password) { _, _ in passwordChanged = true }
                    .accessibilityLabel("Password")
            }
        }
    }

    private var hasSaved: Bool { !isNew && model.hasPassword(original.id) }

    private var passwordNote: String {
        if hasSaved && !passwordChanged { return "Leave empty to keep the saved password. Type a new one to replace it." }
        return "Stored only in your Keychain. Leave empty to be asked each time."
    }

    private var groupRow: some View {
        FieldRow(label: "Group") {
            HStack(spacing: Space.s) {
                ChoiceMenu(label: "Group", options: [(String?.none, "No Group")] + model.library.allGroups.map { (Optional($0), $0) },
                           selection: $c.group)
                    .frame(width: 180)
                TextField("", text: $newGroup, prompt: Text("or a new group").foregroundStyle(Palette.inkTertiary))
                    .textFieldStyle(FarscreenFieldStyle(focused: focus == .group))
                    .focused($focus, equals: .group)
                    .onSubmit { if !newGroup.isEmpty { c.group = newGroup.trimmingCharacters(in: .whitespaces) } }
                    .accessibilityLabel("New group name")
            }
        }
    }

    private var optionsDisclosure: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Button {
                showOptions.toggle()
            } label: {
                HStack(spacing: Space.xs) {
                    GlyphView(showOptions ? .chevronDown : .chevronRight, size: 12)
                    Text("Display, keyboard and sharing").font(.fs(.body, .medium))
                }
                .foregroundStyle(Palette.ink)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(showOptions ? "Shown" : "Hidden")
            if showOptions {
                SessionOptionsForm(options: $c.options, system: c.system, remoteProtocol: c.remoteProtocol)
                    .padding(.leading, Space.l)
            }
        }
    }

    private var defaultName: String {
        if let parsed = try? AddressParser.parse(address) { return parsed.host.components(separatedBy: ".").first ?? parsed.host }
        return "A name you’ll recognise"
    }

    private func setProtocol(_ p: RemoteProtocol) {
        c.remoteProtocol = p
        if p == .rdp && c.system == .mac { c.system = .windows }
        if c.port == RemoteProtocol.vnc.defaultPort || c.port == RemoteProtocol.rdp.defaultPort { c.port = nil }
        applyAddress(address)
    }

    private func applyAddress(_ text: String) {
        guard c.bonjour == nil else { return }
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            addressError = nil
            return
        }
        do {
            let parsed = try AddressParser.parse(text, assuming: c.remoteProtocol)
            addressError = nil
            if let p = parsed.remoteProtocol, p != c.remoteProtocol { c.remoteProtocol = p }
            if let u = parsed.username, c.username.isEmpty { c.username = u }
        } catch {
            switch error {
            case .invalidPort: addressError = "The port must be a number from 1 to 65535."
            case .invalidHost: addressError = "That doesn’t look like a computer name or IP address."
            case .empty: addressError = nil
            }
        }
    }

    private func save() {
        var result = c
        if c.bonjour == nil {
            guard let parsed = try? AddressParser.parse(address, assuming: c.remoteProtocol) else {
                applyAddress(address)
                focus = .address
                return
            }
            result.host = parsed.host
            result.port = parsed.port == result.remoteProtocol.defaultPort ? nil : parsed.port
        }
        if !newGroup.trimmingCharacters(in: .whitespaces).isEmpty { result.group = newGroup.trimmingCharacters(in: .whitespaces) }
        if result.name.trimmingCharacters(in: .whitespaces).isEmpty { result.name = defaultName == "A name you’ll recognise" ? result.host : defaultName }
        onSave(result, passwordChanged && !(password.isEmpty && hasSaved) ? password : nil)
    }
}

/// Per-computer session settings, used by the editor.
struct SessionOptionsForm: View {
    @Binding var options: SessionOptions
    let system: RemoteSystem
    let remoteProtocol: RemoteProtocol

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            FieldRow(label: "Scaling") {
                ChoiceMenu(label: "Scaling", options: ScalingMode.allCases.map { ($0, $0.displayName) }, selection: $options.scaling)
                    .frame(width: 230)
            }
            Toggle("Use the full Retina resolution when resizing", isOn: $options.retinaResolution).toggleStyle(FarscreenSwitchStyle())
            if system != .mac {
                FieldRow(label: "Command key sends") {
                    SegmentedChoice(options: CommandKeyMapping.allCases.map { ($0, $0.displayName) }, selection: $options.commandKey, label: "Command key sends")
                        .frame(width: 260)
                }
                FieldRow(label: "Typing", note: options.keyboardMode == .characters
                         ? "Types what your Mac’s layout shows, whatever layout the other computer uses."
                         : "Sends key positions. Use the same keyboard layout on both computers.") {
                    SegmentedChoice(options: KeyboardMode.allCases.map { ($0, $0.displayName) }, selection: $options.keyboardMode, label: "Typing")
                        .frame(width: 260)
                }
                Toggle("Option key is always Alt", isOn: $options.optionIsAlt).toggleStyle(FarscreenSwitchStyle())
            }
            Toggle("In full screen, send shortcuts like ⌘Tab to the computer", isOn: $options.passShortcutsInFullScreen).toggleStyle(FarscreenSwitchStyle())
            Toggle("Share clipboard text", isOn: $options.shareClipboard).toggleStyle(FarscreenSwitchStyle())
            if remoteProtocol == .rdp {
                Toggle("Play the computer’s sound on this Mac", isOn: $options.playRemoteAudio).toggleStyle(FarscreenSwitchStyle())
            }
            FieldRow(label: "Picture") {
                SegmentedChoice(options: PictureQuality.allCases.map { ($0, $0.displayName) }, selection: $options.quality, label: "Picture quality")
                    .frame(width: 260)
            }
            Toggle("Watch only (no keyboard or pointer)", isOn: $options.viewOnly).toggleStyle(FarscreenSwitchStyle())
        }
    }
}
