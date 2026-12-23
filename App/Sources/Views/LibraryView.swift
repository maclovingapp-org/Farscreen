import FarscreenCore
import MaclovingKit
import SwiftUI

/// What the library's menu commands act on.
struct LibraryActions {
    var addComputer: () -> Void
    var connectSelected: () -> Void
    var editSelected: () -> Void
    var removeSelected: () -> Void
    var focusSearch: () -> Void
    var hasSelection: Bool
}

extension FocusedValues {
    @Entry var libraryActions: LibraryActions?
    @Entry var sessionController: SessionController?
}

/// The library: every saved computer as a window in the dark, groups along the top, the horizon of status
/// along the bottom.
struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.undoManager) private var undoManager
    @State private var query = ""
    @State private var group: String?
    @State private var selection: Set<UUID> = []
    @State private var editing: EditorRequest?
    @State private var newGroupName = ""
    @State private var addingGroup = false
    @State private var columns = 3
    @FocusState private var searchFocused: Bool
    @FocusState private var gridFocused: Bool

    struct EditorRequest: Identifiable {
        let id = UUID()
        var computer: Computer
        var isNew: Bool
    }

    var body: some View {
        VStack(spacing: 0) {
            topStrip
            if let problem = model.libraryProblem { notice(problem) }
            content
            HorizonStatus()
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(Palette.sky.ignoresSafeArea())
        .frame(minWidth: Metrics.libraryMinSize.width, minHeight: Metrics.libraryMinSize.height)
        .cardOverlay(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            if let request = editing {
                ComputerEditor(original: request.computer, isNew: request.isNew) { saved, password in
                    if request.isNew { model.add(saved, password: password) } else { model.update(saved, password: password) }
                    selection = [saved.id]
                    editing = nil
                } onCancel: { editing = nil }
            }
        }
        .cardOverlay(isPresented: $addingGroup) { newGroupCard }
        .onAppear { LaunchTiming.libraryAppeared() }
        .focusedSceneValue(\.libraryActions, LibraryActions(
            addComputer: { addComputer() },
            connectSelected: { connect(selection) },
            editSelected: { if let id = selection.first, let c = model.computer(id) { editing = EditorRequest(computer: c, isNew: false) } },
            removeSelected: { model.remove(selection, undoManager: undoManager); selection = [] },
            focusSearch: { searchFocused = true },
            hasSelection: !selection.isEmpty))
    }

    // MARK: Top strip

    private var topStrip: some View {
        HStack(spacing: Space.s) {
            // Room for the window buttons, which sit in this strip.
            Spacer().frame(width: 70)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.xs) {
                    Button("All") { group = nil }.buttonStyle(ChipButtonStyle(isSelected: group == nil))
                    ForEach(model.library.allGroups, id: \.self) { g in
                        Button(g) { group = g }
                            .buttonStyle(ChipButtonStyle(isSelected: group == g))
                            .contextMenu {
                                Button("Remove Group") {
                                    if group == g { group = nil }
                                    model.removeGroup(g)
                                }
                            }
                            .dropDestination(for: String.self) { items, _ in
                                let ids = Set(items.compactMap(UUID.init(uuidString:)))
                                model.move(ids, toGroup: g)
                                return !ids.isEmpty
                            }
                    }
                    Button { addingGroup = true } label: { GlyphView(.plus, size: 14) }
                        .buttonStyle(IconButtonStyle(size: 26))
                        .help("New Group")
                        .accessibilityLabel("New Group")
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 3)
            }
            Spacer(minLength: Space.s)
            searchField
            ViewThatFits(in: .horizontal) {
                Button { addComputer() } label: {
                    HStack(spacing: Space.xs + 2) {
                        GlyphView(.plus, size: 14, weight: 1.8)
                        Text("Add Computer").fixedSize()
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                Button { addComputer() } label: { GlyphView(.plus, size: 14, weight: 1.8) }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityLabel("Add Computer")
            }
            .frame(maxWidth: 160, alignment: .trailing)
            .disabled(model.isReadOnly)
            .help(model.isReadOnly ? "This library was saved by a newer Farscreen, so it can’t be changed here." : "Add a computer (⌘N)")
        }
        .padding(.horizontal, Space.l)
        .frame(height: Metrics.topStripHeight)
        .background(Palette.sky)
    }

    private var searchField: some View {
        HStack(spacing: Space.xs + 2) {
            GlyphView(.search, size: 14).foregroundStyle(Palette.inkSecondary)
            TextField("Search", text: $query)
                .textFieldStyle(.plain)
                .font(.fs(.body))
                .foregroundStyle(Palette.ink)
                .focused($searchFocused)
                .accessibilityLabel("Search computers")
            if !query.isEmpty {
                Button { query = "" } label: { GlyphView(.close, size: 12) }
                    .buttonStyle(IconButtonStyle(size: 20))
                    .accessibilityLabel("Clear Search")
            }
        }
        .padding(.horizontal, Space.s + 2)
        .frame(minWidth: 130, idealWidth: 200, maxWidth: 200, minHeight: Metrics.controlHeight, maxHeight: Metrics.controlHeight)
        .background(RoundedRectangle(cornerRadius: Radius.control).fill(Palette.raised))
        .overlay(RoundedRectangle(cornerRadius: Radius.control)
            .strokeBorder(searchFocused ? Palette.horizon : Palette.controlLine, lineWidth: searchFocused ? 2 : 1))
    }

    private func notice(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            GlyphView(.warning, size: 14).foregroundStyle(Palette.lampText)
            Text(text).font(.fs(.body)).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Dismiss") {
                model.dismissProblem()
            }.buttonStyle(QuietButtonStyle())
        }
        .padding(Space.m)
        .background(RoundedRectangle(cornerRadius: Radius.control).fill(Palette.surface))
        .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Palette.lamp.opacity(0.6), lineWidth: 1))
        .padding(.horizontal, Space.l)
        .padding(.bottom, Space.s)
    }

    // MARK: Content

    private var shown: [Computer] {
        model.library.search(query, group: group)
            .sorted { ($0.lastConnectedAt ?? $0.createdAt) > ($1.lastConnectedAt ?? $1.createdAt) }
    }

    private var nearby: [NearbyComputer] {
        let saved = Set(model.library.computers.compactMap { $0.bonjour?.name })
        return model.discovery.found.filter { !saved.contains($0.name) && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)) }
    }

    @ViewBuilder private var content: some View {
        if model.library.computers.isEmpty && nearby.isEmpty {
            EmptyLibrary(addComputer: addComputer, lookNearby: model.discovery.state == .idle ? { lookNearby() } : nil)
        } else {
            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.xl) {
                        if shown.isEmpty {
                            Text(query.isEmpty ? "No computers in this group yet. Drag one onto the group’s name, or add one." : "No computers match “\(query)”.")
                                .font(.fs(.callout))
                                .foregroundStyle(Palette.inkSecondary)
                                .padding(.top, Space.l)
                        } else {
                            grid(shown)
                        }
                        nearbySection
                    }
                    .padding(.horizontal, Space.xl)
                    .padding(.vertical, Space.l)
                }
                .scrollIndicators(.automatic)
                .onAppear { columns = columnCount(geo.size.width) }
                .onChange(of: geo.size.width) { _, w in columns = columnCount(w) }
            }
        }
    }

    private func columnCount(_ width: CGFloat) -> Int {
        max(1, Int((width - Space.xl * 2 + Space.xl) / (Metrics.tileMinWidth + Space.xl)))
    }

    private func grid(_ computers: [Computer]) -> some View {
        let layout = Array(repeating: GridItem(.flexible(), spacing: Space.xl, alignment: .top), count: columns)
        return LazyVGrid(columns: layout, alignment: .leading, spacing: Space.xl) {
            ForEach(computers) { computer in
                ComputerTile(computer: computer,
                             screenshot: model.preferences.saveScreenshots ? model.screenshots.image(for: computer.id, revision: model.screenshotRevision) : nil,
                             isSelected: selection.contains(computer.id),
                             isConnected: model.sessions[computer.id]?.phase == .connected)
                    .onTapGesture(count: 2) { connect([computer.id]) }
                    .simultaneousGesture(TapGesture().modifiers(.command).onEnded { selection.formSymmetricDifference([computer.id]) })
                    .onTapGesture { selection = [computer.id]; gridFocused = true }
                    .draggable(computer.id.uuidString)
                    .contextMenu { menu(for: computer) }
            }
        }
        .focusable()
        .focused($gridFocused)
        .focusEffectDisabled()
        .onMoveCommand { move($0) }
        .onKeyPress(.return) {
            connect(selection)
            return .handled
        }
        .onDeleteCommand { model.remove(selection, undoManager: undoManager); selection = [] }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Computers")
    }

    @ViewBuilder private var nearbySection: some View {
        let list = nearby
        if !list.isEmpty || model.discovery.state != .idle {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(spacing: Space.s) {
                    Text("On this network").font(.fs(.callout, .semibold)).foregroundStyle(Palette.ink)
                    if model.discovery.state == .browsing && list.isEmpty {
                        Text("Looking…").font(.fs(.footnote)).foregroundStyle(Palette.inkSecondary)
                    }
                }
                switch model.discovery.state {
                case .denied:
                    HStack(spacing: Space.m) {
                        Text("Farscreen isn’t allowed to look on the local network.").font(.fs(.body)).foregroundStyle(Palette.inkSecondary)
                        Button("Open Privacy Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!)
                        }.buttonStyle(SecondaryButtonStyle())
                    }
                case let .failed(message):
                    Text(message).font(.fs(.body)).foregroundStyle(Palette.inkSecondary)
                default:
                    if !list.isEmpty {
                        let layout = Array(repeating: GridItem(.flexible(), spacing: Space.xl, alignment: .top), count: columns)
                        LazyVGrid(columns: layout, alignment: .leading, spacing: Space.xl) {
                            ForEach(list) { item in
                                NearbyTile(nearby: item)
                                    .onTapGesture { addNearby(item) }
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func menu(for computer: Computer) -> some View {
        Button("Connect") { connect([computer.id]) }
        Button("Edit…") { editing = EditorRequest(computer: computer, isNew: false) }
        Button("Duplicate") { if let c = model.duplicate(computer.id) { selection = [c.id] } }
        Menu("Move to Group") {
            Button("No Group") { model.move([computer.id], toGroup: nil) }
            ForEach(model.library.allGroups, id: \.self) { g in Button(g) { model.move([computer.id], toGroup: g) } }
        }
        Button("Copy Address") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(computer.displayAddress, forType: .string)
        }
        Divider()
        Button("Remove") { model.remove(selection.contains(computer.id) ? selection : [computer.id], undoManager: undoManager) }
    }

    // MARK: Actions

    private func addComputer() {
        var c = Computer(name: "", host: "", remoteProtocol: .vnc, system: .mac, group: group)
        c.options.scaling = model.preferences.defaultScaling
        editing = EditorRequest(computer: c, isNew: true)
    }

    private func addNearby(_ item: NearbyComputer) {
        var c = Computer(name: item.name, host: item.name.replacingOccurrences(of: " ", with: "-") + ".local", remoteProtocol: .vnc, system: .mac,
                         group: group, bonjour: item.service)
        c.options.scaling = model.preferences.defaultScaling
        editing = EditorRequest(computer: c, isNew: true)
    }

    private func lookNearby() {
        model.preferences.lookForNearby = true
        model.discovery.start()
    }

    private func connect(_ ids: Set<UUID>) {
        for id in ids { openWindow(id: "session", value: id) }
    }

    private func move(_ direction: MoveCommandDirection) {
        let list = shown
        guard !list.isEmpty else { return }
        let current = list.firstIndex { selection.contains($0.id) } ?? -1
        var next = current
        switch direction {
        case .left: next = max(0, current - 1)
        case .right: next = min(list.count - 1, current + 1)
        case .up: next = max(0, current - columns)
        case .down: next = current < 0 ? 0 : min(list.count - 1, current + columns)
        @unknown default: break
        }
        selection = [list[max(0, next)].id]
    }

    private var newGroupCard: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("New Group").font(.fs(.title3, .semibold)).foregroundStyle(Palette.ink)
            FieldRow(label: "Name") {
                TextField("", text: $newGroupName).textFieldStyle(FarscreenFieldStyle(focused: true))
                    .onSubmit(createGroup)
            }
            HStack {
                Spacer()
                Button("Cancel") { addingGroup = false }.buttonStyle(SecondaryButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Create Group", action: createGroup).buttonStyle(PrimaryButtonStyle())
                    .disabled(newGroupName.trimmingCharacters(in: .whitespaces).isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.xl)
        .frame(width: 340)
    }

    private func createGroup() {
        let name = newGroupName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        model.addGroup(name)
        group = name
        newGroupName = ""
        addingGroup = false
    }
}

/// The library with nothing in it yet: an unlit window over the horizon and the two ways to start.
struct EmptyLibrary: View {
    let addComputer: () -> Void
    let lookNearby: (() -> Void)?

    var body: some View {
        HStack(alignment: .center, spacing: Space.xxxl) {
            ZStack(alignment: .bottom) {
                WindowFrame().fill(Palette.unlit)
                    .overlay(WindowFrame().strokeBorder(Palette.hairline, lineWidth: 1))
                    .frame(width: 200, height: 125)
                    .padding(.bottom, 26)
                Rectangle().fill(Palette.horizon).frame(width: 260, height: 1.5)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Add your first computer").font(.fs(.title2, .semibold)).foregroundStyle(Palette.ink)
                Text("Enter the address of a Mac, a Windows PC or a Linux computer. Farscreen keeps it here, with its password in your Keychain.")
                    .font(.fs(.callout))
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(maxWidth: 360, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Space.s) {
                    Button("Add Computer", action: addComputer).buttonStyle(PrimaryButtonStyle(large: true))
                    if let lookNearby {
                        Button("Look on This Network", action: lookNearby).buttonStyle(SecondaryButtonStyle(large: true))
                    }
                }
                .padding(.top, Space.s)
            }
        }
        .padding(Space.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The thin line of status along the bottom of the library: the horizon.
struct HorizonStatus: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Palette.horizon).frame(height: 1.5)
            HStack(spacing: Space.s) {
                Text(summary).font(.fs(.footnote)).foregroundStyle(Palette.inkSecondary)
                Spacer()
                if model.connectivity.isOnline == false {
                    Text("Offline").font(.fs(.footnote, .medium)).foregroundStyle(Palette.lampText)
                }
                if model.discovery.state == .browsing {
                    HStack(spacing: Space.xs) {
                        GlyphView(.nearby, size: 12).foregroundStyle(Palette.horizon)
                        Text("Looking on this network").font(.fs(.footnote)).foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
            .padding(.horizontal, Space.l)
            .frame(height: Metrics.horizonHeight - 1.5)
            .background(Palette.ground)
        }
        .accessibilityElement(children: .combine)
    }

    private var summary: String {
        let n = model.library.computers.count
        var parts = [n == 1 ? "1 computer" : "\(n) computers"]
        let connected = model.connectedCount
        if connected > 0 { parts.append("\(connected) connected") }
        return parts.joined(separator: " · ")
    }
}
