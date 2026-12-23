import AppKit
import Carbon.HIToolbox
import FarscreenCore
import FarscreenRDP
import FarscreenVNC
import Observation
import os

/// A question shown over the session (new or changed server identity, credentials).
struct PendingChallenge: Identifiable {
    let id = UUID()
    let challenge: SessionChallenge
    let reply: (ChallengeAnswer) -> Void
}

/// One session window's brain: connects, reconnects calmly after sleep or a network drop, answers the
/// session's questions through the window, and keeps clipboard and screenshots in step.
@MainActor @Observable
final class SessionController {
    enum Phase: Equatable {
        case idle
        case connecting
        case authenticating
        case connected
        case reconnecting(attempt: Int, reason: ReconnectReason)
        case ended(SessionError?)
    }

    private(set) var computer: Computer
    private(set) var phase: Phase = .idle
    private(set) var capabilities = SessionCapabilities()
    private(set) var remoteSize = PixelSize(width: 0, height: 0)
    private(set) var screens: [RemoteScreen] = []
    var selectedScreenID: UInt32? {
        didSet {
            computer.options.displayID = selectedScreenID
            model?.update(computer)
        }
    }
    private(set) var cursor: CursorImage?
    var pending: PendingChallenge?
    private(set) var everConnected = false
    /// The framebuffer the window draws. Swapped only when a new connection has its first picture, so the last
    /// frame stays visible (dimmed) while reconnecting.
    private(set) var framebuffer: Framebuffer?
    /// Bumped whenever `framebuffer` is replaced.
    private(set) var framebufferRevision = 0
    var scaling: ScalingMode {
        didSet {
            computer.options.scaling = scaling
            model?.update(computer)
            if scaling == .resizeRemote { requestRemoteResize() }
        }
    }
    /// Shortcuts such as ⌘Tab and ⌘Q go to the remote computer (full screen only).
    private(set) var capturingShortcuts = false
    var isFullScreen = false {
        didSet { capturingShortcuts = isFullScreen && computer.options.passShortcutsInFullScreen && !computer.options.viewOnly }
    }

    /// The view's size in points and backing scale, kept up to date by the session view.
    var viewSize = CGSize(width: 1280, height: 800)
    var backingScale: CGFloat = 2

    let translator: KeyboardTranslator
    private weak var model: AppModel?
    private var session: RemoteSession?
    private var proxy: SessionDelegateProxy?
    private var generation = 0
    private var userStopped = false
    private var reconnectTask: Task<Void, Never>?
    private var resizeTask: Task<Void, Never>?
    private var screenshotTask: Task<Void, Never>?
    private var lastPasteboardChange = NSPasteboard.general.changeCount
    private var sessionCredentials: Credentials?
    private var authFailures = 0
    private let policy = ReconnectPolicy()
    private var observation: Task<Void, Never>?
    nonisolated private static let log = Logger(subsystem: "com.macloving.farscreen", category: "session")

    init(computer: Computer, model: AppModel) {
        self.computer = computer
        self.model = model
        scaling = computer.options.scaling
        selectedScreenID = computer.options.displayID
        translator = KeyboardTranslator(target: Self.keyTarget(for: computer, apple: false))
        watchConnectivity()
    }

    static func keyTarget(for computer: Computer, apple: Bool) -> KeyTarget {
        KeyTarget(wire: computer.remoteProtocol == .rdp ? .rdp : .vnc(appleServer: apple), system: computer.system,
                  commandKey: computer.options.commandKey, mode: computer.options.keyboardMode,
                  optionIsAlt: computer.options.optionIsAlt)
    }

    func computerChanged(_ c: Computer) {
        computer = c
        translator.target = Self.keyTarget(for: c, apple: capabilities.isAppleScreenSharing)
    }

    var title: String { computer.name }

    // MARK: Connecting

    func start() {
        guard phase == .idle || isEnded else { return }
        userStopped = false
        authFailures = 0
        sessionCredentials = nil
        connect(reconnectReason: nil)
    }

    var isEnded: Bool { if case .ended = phase { true } else { false } }
    var isReconnecting: Bool { if case .reconnecting = phase { true } else { false } }

    private func connect(reconnectReason: ReconnectReason?) {
        guard let model else { return }
        reconnectTask?.cancel()
        generation += 1
        let gen = generation
        if reconnectReason == nil { phase = .connecting }
        let computer = self.computer
        let password = sessionCredentials?.password ?? ((try? model.credentials.password(for: computer.id)) ?? nil)
        let username = sessionCredentials?.username ?? computer.username
        let credentials: Credentials? = password.map { Credentials(username: username, password: $0, domain: computer.domain) }
            ?? (username.isEmpty ? nil : Credentials(username: username, password: "", domain: computer.domain))
        let desired = Viewport(viewSize: viewSize, backingScale: backingScale, source: PixelRect(x: 0, y: 0, width: 1, height: 1), mode: .resizeRemote)
            .desiredRemoteSize(retina: computer.options.retinaResolution)
        let layout = Self.currentKeyboardLayoutID()
        let scale = backingScale
        let identities = model.identities
        let isFixture = model.isFixture

        Task {
            var host = computer.host
            var port = computer.effectivePort
            if let service = computer.bonjour, !isFixture, let resolved = await Discovery.resolve(service) {
                host = resolved.host
                port = resolved.port
            }
            guard gen == generation, !userStopped else { return }
            let config = SessionConfiguration(host: host, port: port, system: computer.system, credentials: credentials,
                                              options: computer.options, desiredSize: desired, scale: scale, keyboardLayoutID: layout)
            let newSession: RemoteSession
            #if DEBUG
            if isFixture {
                newSession = FixtureSession(configuration: config)
            } else {
                newSession = computer.remoteProtocol == .rdp ? RDPSession(configuration: config, identities: identities) : VNCSession(configuration: config)
            }
            #else
            newSession = computer.remoteProtocol == .rdp ? RDPSession(configuration: config, identities: identities) : VNCSession(configuration: config)
            #endif
            let proxy = SessionDelegateProxy(controller: self, generation: gen)
            self.proxy = proxy
            let old = session
            session = newSession
            old?.stop()
            newSession.framebuffer.setChangeHandler { [weak proxy] in proxy?.framebufferChanged() }
            newSession.start(delegate: proxy)
        }
    }

    /// Ends the session at the person's request.
    func disconnect() {
        userStopped = true
        reconnectTask?.cancel()
        releaseKeys()
        session?.stop()
        saveScreenshot()
        phase = .ended(nil)
    }

    /// Window closed: stop everything.
    func close() {
        observation?.cancel()
        if !userStopped { saveScreenshot() }
        userStopped = true
        reconnectTask?.cancel()
        resizeTask?.cancel()
        screenshotTask?.cancel()
        pending?.reply(.cancel)
        pending = nil
        session?.stop()
        session = nil
    }

    func reconnectNow() {
        userStopped = false
        authFailures = 0
        if isEnded { phase = .connecting }
        connect(reconnectReason: isReconnecting ? .networkLost : nil)
    }

    // MARK: Events from the session (main thread, current generation only)

    fileprivate func handle(state: SessionState, generation gen: Int) {
        guard gen == generation else { return }
        switch state {
        case .idle:
            break
        case .connecting:
            if !isReconnecting { phase = .connecting }
        case .authenticating:
            if !isReconnecting { phase = .authenticating }
        case .connected:
            phase = .connected
            authFailures = 0
            if !everConnected { model?.noteFirstConnection() }
            everConnected = true
            if let session, framebuffer !== session.framebuffer {
                framebuffer = session.framebuffer
                framebufferRevision += 1
            }
            model?.noteConnected(computer.id, username: sessionCredentials?.username)
            if let c = sessionCredentials, rememberCredentials { model?.storePassword(c.password, for: computer.id) }
            pushClipboardIfChanged(force: true)
            if scaling == .resizeRemote { requestRemoteResize() }
            scheduleScreenshot(after: .seconds(4))
        case let .disconnected(error):
            releaseKeysLocally()
            handleDisconnect(error)
        }
    }

    private var rememberCredentials = false

    private func handleDisconnect(_ error: SessionError?) {
        if userStopped { return }
        if case .authenticationFailed = error ?? .cancelled {
            authFailures += 1
            askForCredentials(failedBefore: true, message: error?.message)
            return
        }
        if case .identityRejected = error {
            phase = .ended(.identityRejected)
            return
        }
        if let error, error.isRetryable, everConnected {
            beginReconnecting(.networkLost)
            return
        }
        if model?.connectivity.sleeping == true, everConnected {
            beginReconnecting(.wokeFromSleep)
            return
        }
        saveScreenshot()
        phase = .ended(error)
    }

    private func beginReconnecting(_ reason: ReconnectReason) {
        let attempt: Int
        if case let .reconnecting(n, _) = phase { attempt = n + 1 } else { attempt = 1 }
        phase = .reconnecting(attempt: attempt, reason: reason)
        reconnectTask?.cancel()
        let delay = policy.delay(beforeAttempt: attempt)
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled, !self.userStopped else { return }
            if self.model?.connectivity.sleeping == true || self.model?.connectivity.isOnline == false {
                // Wait for the network or the wake-up; `watchConnectivity` restarts the attempt.
                return
            }
            self.connect(reconnectReason: reason)
        }
    }

    private func watchConnectivity() {
        observation = Task { [weak self] in
            var lastRecoveries = 0
            var wasSleeping = false
            while !Task.isCancelled {
                guard let self, let model = self.model else { return }
                let (recoveries, sleeping) = await withCheckedContinuation { cont in
                    withObservationTracking {
                        _ = model.connectivity.recoveries
                        _ = model.connectivity.sleeping
                    } onChange: {
                        DispatchQueue.main.async { cont.resume(returning: (model.connectivity.recoveries, model.connectivity.sleeping)) }
                    }
                }
                if sleeping && !wasSleeping, self.phase == .connected {
                    // Going to sleep: end the connection cleanly and come back after waking.
                    self.phase = .reconnecting(attempt: 0, reason: .wokeFromSleep)
                    self.releaseKeys()
                    self.session?.stop()
                }
                wasSleeping = sleeping
                if recoveries != lastRecoveries {
                    lastRecoveries = recoveries
                    if self.isReconnecting && !self.userStopped {
                        try? await Task.sleep(for: .seconds(1.5))
                        if case let .reconnecting(_, reason) = self.phase { self.connect(reconnectReason: reason) }
                    }
                }
            }
        }
    }

    fileprivate func handle(resize size: PixelSize, screens list: [RemoteScreen], generation gen: Int) {
        guard gen == generation else { return }
        remoteSize = size
        screens = list
        if let selected = selectedScreenID, !list.contains(where: { $0.id == selected }) { selectedScreenID = nil }
    }

    fileprivate func handle(cursor image: CursorImage?, generation gen: Int) {
        guard gen == generation else { return }
        cursor = image
    }

    fileprivate func handle(clipboard text: String, generation gen: Int) {
        guard gen == generation, computer.options.shareClipboard else { return }
        let pb = NSPasteboard.general
        if pb.string(forType: .string) == text { return }
        pb.clearContents()
        pb.setString(text, forType: .string)
        lastPasteboardChange = pb.changeCount
    }

    fileprivate func handle(capabilities caps: SessionCapabilities, generation gen: Int) {
        guard gen == generation else { return }
        capabilities = caps
        translator.target = Self.keyTarget(for: computer, apple: caps.isAppleScreenSharing)
        if caps.canResizeDesktop, scaling == .resizeRemote { requestRemoteResize() }
    }

    fileprivate func handle(challenge: SessionChallenge, generation gen: Int, reply: @escaping (ChallengeAnswer) -> Void) {
        guard gen == generation, !userStopped else { return reply(.cancel) }
        pending?.reply(.cancel)
        pending = PendingChallenge(challenge: challenge, reply: { [weak self] answer in
            if case let .credentials(c, remember) = answer {
                self?.sessionCredentials = c
                self?.rememberCredentials = remember
            }
            reply(answer)
        })
    }

    func answer(_ answer: ChallengeAnswer) {
        guard let p = pending else { return }
        pending = nil
        p.reply(answer)
        if case .cancel = answer, case .credentials = p.challenge {
            if isEnded == false, phase != .connected { phase = .ended(.credentialsRequired) }
        }
    }

    /// After a rejected password: ask again, then reconnect with the new answer.
    private func askForCredentials(failedBefore: Bool, message: String?) {
        let needsUser = computer.remoteProtocol == .rdp || computer.system == .mac
        pending = PendingChallenge(challenge: .credentials(needsUsername: needsUser, needsDomain: computer.remoteProtocol == .rdp, failedBefore: failedBefore),
                                   reply: { [weak self] answer in
            guard let self else { return }
            if case let .credentials(c, remember) = answer {
                self.sessionCredentials = c
                self.rememberCredentials = remember
                self.phase = .connecting
                self.connect(reconnectReason: nil)
            } else {
                self.phase = .ended(.authenticationFailed(nil))
            }
        })
    }

    // MARK: Input

    var acceptsInput: Bool { phase == .connected && !computer.options.viewOnly }

    func send(_ input: KeyInput) {
        guard acceptsInput else { return }
        let actions = translator.translate(input)
        if !actions.isEmpty { session?.send(keys: actions) }
    }

    func send(_ combination: SpecialCombination) {
        guard acceptsInput else { return }
        session?.send(keys: translator.combination(combination.keys(appleServer: capabilities.isAppleScreenSharing)))
    }

    func releaseKeys() {
        let actions = translator.releaseAll()
        if !actions.isEmpty { session?.send(keys: actions) }
    }

    private func releaseKeysLocally() { _ = translator.releaseAll() }

    func pointer(x: Int, y: Int, buttons: PointerButtons) {
        guard acceptsInput else { return }
        session?.sendPointer(x: x, y: y, buttons: buttons)
    }

    func scroll(x: Int, y: Int, dx: Double, dy: Double, buttons: PointerButtons) {
        guard acceptsInput else { return }
        session?.sendScroll(x: x, y: y, deltaX: dx, deltaY: dy, buttons: buttons)
    }

    /// Sends the Mac's clipboard when it changed since we last looked (called when the window becomes key).
    func pushClipboardIfChanged(force: Bool = false) {
        guard computer.options.shareClipboard, phase == .connected else { return }
        let pb = NSPasteboard.general
        guard force || pb.changeCount != lastPasteboardChange else { return }
        lastPasteboardChange = pb.changeCount
        if let text = pb.string(forType: .string), !text.isEmpty { session?.sendClipboard(text: text) }
    }

    /// Types the clipboard text as keystrokes (for login screens and apps that ignore the shared clipboard).
    func typeClipboard() {
        guard acceptsInput, let text = NSPasteboard.general.string(forType: .string) else { return }
        let target = translator.target
        var actions: [KeyAction] = []
        for scalar in text.prefix(4000).unicodeScalars {
            if scalar == "\n" || scalar == "\r" {
                let key = KeyTable.special[MacKey.returnKey]!
                actions += [press(key, target), press(key, target).released]
                continue
            }
            switch target.wire {
            case .vnc:
                if let sym = Keysym.forCharacter(scalar) { actions += [.keysym(sym, down: true), .keysym(sym, down: false)] }
            case .rdp:
                for unit in String(scalar).utf16 { actions += [.unicode(unit, down: true), .unicode(unit, down: false)] }
            }
        }
        session?.send(keys: actions)
    }

    private func press(_ key: PCKey, _ target: KeyTarget) -> KeyAction {
        if case .rdp = target.wire { return .scancode(key.scancode, extended: key.extended, down: true) }
        return .keysym(key.keysym, down: true, scancode: key.scancode)
    }

    // MARK: Display

    /// The part of the framebuffer shown.
    var sourceRect: PixelRect {
        if let id = selectedScreenID, let s = screens.first(where: { $0.id == id }) { return s.rect }
        return PixelRect(x: 0, y: 0, width: remoteSize.width, height: remoteSize.height)
    }

    func viewDidResize(to size: CGSize, scale: CGFloat) {
        let changed = abs(size.width - viewSize.width) > 0.5 || abs(size.height - viewSize.height) > 0.5 || scale != backingScale
        viewSize = size
        backingScale = scale
        if changed, scaling == .resizeRemote { requestRemoteResize() }
    }

    /// Asks the remote desktop to match the window, once the window stops changing.
    func requestRemoteResize() {
        resizeTask?.cancel()
        guard phase == .connected, capabilities.canResizeDesktop else { return }
        resizeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, !Task.isCancelled else { return }
            let v = Viewport(viewSize: self.viewSize, backingScale: self.backingScale, source: self.sourceRect, mode: .resizeRemote)
            let size = v.desiredRemoteSize(retina: self.computer.options.retinaResolution)
            if size != self.remoteSize { self.session?.requestDesktopSize(size, scale: self.backingScale) }
        }
    }

    func refresh() { session?.refresh() }

    // MARK: Screenshots

    private func scheduleScreenshot(after delay: Duration) {
        screenshotTask?.cancel()
        screenshotTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled else { return }
            self.saveScreenshot()
            // Keep the library's picture fresh while the session stays open.
            self.scheduleScreenshot(after: .seconds(120))
        }
    }

    func saveScreenshot() {
        guard let model, model.preferences.saveScreenshots, everConnected, let fb = framebuffer,
              let snap = fb.snapshot(of: sourceRect.isEmpty ? nil : sourceRect) else { return }
        let id = computer.id
        model.screenshots.save(snap.data, size: snap.size, for: id) { [weak model] in
            MainActor.assumeIsolated { model?.screenshotSaved(for: id) }
        }
    }

    // MARK: Helpers

    static func currentKeyboardLayoutID() -> UInt32 {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return 0x0409 }
        let id = Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
        return KeyboardLayouts.windowsLayoutID(forInputSource: id)
    }

    fileprivate func framebufferChangedOnMain() {
        onFrame?()
    }

    #if DEBUG
    /// Screenshots only: show the controls as they look while connected.
    func debugShowAsConnected() {
        phase = .connected
        capabilities = SessionCapabilities(canResizeDesktop: true, hasAudio: true, hasClipboard: true, verifiesIdentity: true, isEncrypted: true)
        screens = [RemoteScreen(id: 1, rect: PixelRect(x: 0, y: 0, width: 2560, height: 1440)), RemoteScreen(id: 2, rect: PixelRect(x: 2560, y: 0, width: 1920, height: 1080))]
    }
    #endif

    /// Set by the session view: wakes the renderer when new pixels arrive.
    var onFrame: (() -> Void)?
}

/// Forwards session events (which arrive on protocol threads) to the controller on the main thread, in order,
/// ignoring events from replaced connections.
final class SessionDelegateProxy: RemoteSessionDelegate, @unchecked Sendable {
    private weak var controller: SessionController?
    private let generation: Int
    private let frameLock = NSLock()
    private var framePending = false

    init(controller: SessionController, generation: Int) {
        self.controller = controller
        self.generation = generation
    }

    private func main(_ body: @escaping @MainActor (SessionController) -> Void) {
        DispatchQueue.main.async { [weak controller] in
            MainActor.assumeIsolated {
                if let controller { body(controller) }
            }
        }
    }

    func session(stateChanged state: SessionState) { let g = generation; main { $0.handle(state: state, generation: g) } }
    func session(desktopResized size: PixelSize, screens: [RemoteScreen]) { let g = generation; main { $0.handle(resize: size, screens: screens, generation: g) } }
    func session(cursorChanged cursor: CursorImage?) { let g = generation; main { $0.handle(cursor: cursor, generation: g) } }
    func session(clipboardText text: String) { let g = generation; main { $0.handle(clipboard: text, generation: g) } }
    func session(capabilitiesChanged capabilities: SessionCapabilities) { let g = generation; main { $0.handle(capabilities: capabilities, generation: g) } }
    func sessionBell() { DispatchQueue.main.async { NSSound.beep() } }

    func session(challenge: SessionChallenge) async -> ChallengeAnswer {
        let g = generation
        return await withCheckedContinuation { cont in
            DispatchQueue.main.async { [weak controller] in
                MainActor.assumeIsolated {
                    guard let controller else { return cont.resume(returning: .cancel) }
                    controller.handle(challenge: challenge, generation: g) { cont.resume(returning: $0) }
                }
            }
        }
    }

    /// Coalesces frame notifications: at most one pending wake-up for the renderer.
    func framebufferChanged() {
        let schedule: Bool = frameLock.withLock {
            if framePending { return false }
            framePending = true
            return true
        }
        guard schedule else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.frameLock.withLock { self.framePending = false }
            MainActor.assumeIsolated { self.controller?.framebufferChangedOnMain() }
        }
    }
}
