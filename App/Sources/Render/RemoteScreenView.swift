import AppKit
import FarscreenCore
import QuartzCore
import SwiftUI

/// The remote screen: a layer-backed view drawn with Metal, and the keyboard, pointer and trackpad input that
/// goes back. Drawing runs from the display link only when something changed; input goes straight to the
/// session, never waiting for drawing.
final class RemoteScreenView: NSView, CALayerDelegate {
    var controller: SessionController? {
        didSet { attach() }
    }
    var pinchToZoom = true
    private let renderer = MetalRenderer()
    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }
    private var displayLink: CADisplayLink?
    private var needsFrame = true
    private var viewport = Viewport(viewSize: .zero, backingScale: 2, source: PixelRect(x: 0, y: 0, width: 1, height: 1), mode: .fit)
    private var buttons: PointerButtons = []
    private var lastPointer: (x: Int, y: Int) = (0, 0)
    private var trackingArea: NSTrackingArea?
    private var remoteCursor: NSCursor?
    private var lastCursorImage: CursorImage?
    private var lastScale: CGFloat = 0
    var dim: Float = 0 {
        didSet { if dim != oldValue { setNeedsFrame() } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Remote screen")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func makeBackingLayer() -> CALayer {
        let layer = CAMetalLayer()
        layer.device = renderer?.device
        layer.pixelFormat = .bgra8Unorm
        layer.framebufferOnly = true
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.isOpaque = true
        layer.backgroundColor = Palette.letterbox.cgColor
        layer.maximumDrawableCount = 3
        layer.displaySyncEnabled = true
        return layer
    }

    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func attach() {
        controller?.onFrame = { [weak self] in self?.setNeedsFrame() }
        renderer?.reset()
        setNeedsFrame()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        displayLink?.invalidate()
        displayLink = nil
        guard window != nil else { return }
        let link = displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
        updateBacking()
        window?.makeFirstResponder(self)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateBacking()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateBacking()
    }

    private func updateBacking() {
        let scale = window?.backingScaleFactor ?? 2
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(width: max(1, bounds.width * scale), height: max(1, bounds.height * scale))
        controller?.viewDidResize(to: bounds.size, scale: scale)
        if scale != lastScale {
            lastScale = scale
            updateCursor()
        }
        setNeedsFrame()
    }

    func setNeedsFrame() {
        needsFrame = true
        displayLink?.isPaused = false
    }

    // MARK: Drawing

    @objc private func step(_ link: CADisplayLink) {
        guard let controller, let renderer else {
            link.isPaused = true
            return
        }
        var changed = needsFrame
        if let fb = controller.framebuffer, renderer.upload(from: fb) { changed = true }
        updateViewport()
        guard changed else {
            link.isPaused = true
            return
        }
        needsFrame = false
        let bg = Palette.letterbox.usingColorSpace(.sRGB) ?? .black
        renderer.draw(in: metalLayer, viewport: viewport, dim: dim,
                      background: MTLClearColor(red: bg.redComponent, green: bg.greenComponent, blue: bg.blueComponent, alpha: 1))
        if lastCursorImage != controller.cursor { updateCursor() }
    }

    private func updateViewport() {
        guard let controller else { return }
        var v = viewport
        v.viewSize = bounds.size
        v.backingScale = window?.backingScaleFactor ?? 2
        let src = controller.sourceRect
        if src.width > 0 { v.source = src }
        if v.mode != controller.scaling {
            v.mode = controller.scaling
            v.zoom = 1
            v.pan = .zero
        }
        if v != viewport {
            viewport = v
            needsFrame = true
        }
    }

    // MARK: Cursor

    private func updateCursor() {
        lastCursorImage = controller?.cursor
        guard let image = lastCursorImage, image.width > 0 else {
            remoteCursor = nil
            window?.invalidateCursorRects(for: self)
            return
        }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: image.width, pixelsHigh: image.height, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bitmapFormat: [.alphaNonpremultiplied], bytesPerRow: image.width * 4, bitsPerPixel: 32)!
        image.rgba.withUnsafeBytes { src in rep.bitmapData!.update(from: src.bindMemory(to: UInt8.self).baseAddress!, count: image.rgba.count) }
        // The pointer is drawn at the remote picture's scale, so it matches what's under it.
        let scale = max(0.5, viewport.scale)
        let size = NSSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        rep.size = size
        let ns = NSImage(size: size)
        ns.addRepresentation(rep)
        remoteCursor = NSCursor(image: ns, hotSpot: NSPoint(x: CGFloat(image.hotX) * scale, y: CGFloat(image.hotY) * scale))
        window?.invalidateCursorRects(for: self)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: remoteCursor ?? .arrow)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect, .cursorUpdate],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func cursorUpdate(with event: NSEvent) {
        (remoteCursor ?? .arrow).set()
    }

    // MARK: Pointer

    private func viewPoint(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x, y: bounds.height - p.y)
    }

    private func sendPointer(_ event: NSEvent) {
        let point = viewPoint(event)
        if viewport.mode == .actualSize || viewport.zoom > 1, viewport.followPointer(point) { setNeedsFrame() }
        let r = viewport.remotePixel(at: point)
        lastPointer = r
        controller?.pointer(x: r.x, y: r.y, buttons: buttons)
    }

    override func mouseMoved(with event: NSEvent) { sendPointer(event) }
    override func mouseDragged(with event: NSEvent) { sendPointer(event) }
    override func rightMouseDragged(with event: NSEvent) { sendPointer(event) }
    override func otherMouseDragged(with event: NSEvent) { sendPointer(event) }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        // Control-click stays a control-click on the remote computer; the trackpad's secondary click is a right click.
        buttons.insert(.left)
        sendPointer(event)
    }

    override func mouseUp(with event: NSEvent) {
        buttons.remove(.left)
        sendPointer(event)
    }

    override func rightMouseDown(with event: NSEvent) {
        buttons.insert(.right)
        sendPointer(event)
    }

    override func rightMouseUp(with event: NSEvent) {
        buttons.remove(.right)
        sendPointer(event)
    }

    override func otherMouseDown(with event: NSEvent) {
        buttons.insert(event.buttonNumber == 2 ? .middle : .back)
        sendPointer(event)
    }

    override func otherMouseUp(with event: NSEvent) {
        buttons.remove(event.buttonNumber == 2 ? .middle : .back)
        sendPointer(event)
    }

    override func scrollWheel(with event: NSEvent) {
        let point = viewPoint(event)
        let r = viewport.remotePixel(at: point)
        // Lines for the remote wheel: trackpads report points, wheels report lines.
        let divisor: CGFloat = event.hasPreciseScrollingDeltas ? 14 : 1
        let dy = -event.scrollingDeltaY / divisor
        let dx = -event.scrollingDeltaX / divisor
        controller?.scroll(x: r.x, y: r.y, dx: dx, dy: dy, buttons: buttons)
    }

    override func magnify(with event: NSEvent) {
        guard pinchToZoom else { return }
        viewport.zoom(by: 1 + event.magnification, around: viewPoint(event))
        updateCursor()
        setNeedsFrame()
    }

    override func smartMagnify(with event: NSEvent) {
        guard pinchToZoom else { return }
        if viewport.zoom > 1 {
            viewport.zoom = 1
            viewport.pan = .zero
        } else {
            viewport.zoom(by: 2, around: viewPoint(event))
        }
        updateCursor()
        setNeedsFrame()
    }

    func resetZoom() {
        viewport.zoom = 1
        viewport.pan = .zero
        updateCursor()
        setNeedsFrame()
    }

    var zoom: CGFloat { viewport.zoom }

    // MARK: Keyboard

    /// Shortcuts that always stay with this Mac, even while capturing.
    private func isReserved(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        // ⌃⌘F: leave full screen (the way back when everything else goes to the remote computer).
        if flags.contains([.command, .control]), key == "f" { return true }
        return false
    }

    /// Mac shortcuts the app keeps in a window (not full screen with capture on).
    private func isLocalShortcut(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard flags.contains(.command) else { return false }
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if flags == .command, ["q", "w", "h", "m", ",", "`", "1", "2", "3", "0", "+", "=", "-"].contains(key) { return true }
        if flags == [.command, .option], ["h", "w", "m"].contains(key) { return true }
        if flags == [.command, .shift], ["k"].contains(key) { return true }
        return false
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, let controller, controller.acceptsInput else { return super.performKeyEquivalent(with: event) }
        if isReserved(event) { return super.performKeyEquivalent(with: event) }
        if !controller.capturingShortcuts && isLocalShortcut(event) { return super.performKeyEquivalent(with: event) }
        // Everything else (⌘C, ⌘V, ⌘Z, ⌘S…) goes to the remote computer, as a press and a release.
        if event.charactersIgnoringModifiers?.lowercased() == "v" { controller.pushClipboardIfChanged() }
        keyDown(with: event)
        let up = NSEvent.keyEvent(with: .keyUp, location: event.locationInWindow, modifierFlags: event.modifierFlags, timestamp: event.timestamp,
                                  windowNumber: event.windowNumber, context: nil, characters: event.characters ?? "",
                                  charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "", isARepeat: false, keyCode: event.keyCode)
        if let up { keyUp(with: up) }
        return true
    }

    override func keyDown(with event: NSEvent) {
        controller?.send(Self.input(from: event, kind: .down(isRepeat: event.isARepeat)))
    }

    override func keyUp(with event: NSEvent) {
        controller?.send(Self.input(from: event, kind: .up))
    }

    override func flagsChanged(with event: NSEvent) {
        let code = event.keyCode
        let flags = event.modifierFlags
        let down: Bool
        switch code {
        case MacKey.shift: down = flags.rawValue & 0x02 != 0
        case MacKey.rightShift: down = flags.rawValue & 0x04 != 0
        case MacKey.control: down = flags.rawValue & 0x01 != 0
        case MacKey.rightControl: down = flags.rawValue & 0x2000 != 0
        case MacKey.option: down = flags.rawValue & 0x20 != 0
        case MacKey.rightOption: down = flags.rawValue & 0x40 != 0
        case MacKey.command: down = flags.rawValue & 0x08 != 0
        case MacKey.rightCommand: down = flags.rawValue & 0x10 != 0
        case MacKey.capsLock: down = flags.contains(.capsLock)
        default: return
        }
        controller?.send(KeyInput(keyCode: code, kind: .modifier(down: down), modifiers: Self.modifiers(flags)))
    }

    override func resignFirstResponder() -> Bool {
        controller?.releaseKeys()
        return super.resignFirstResponder()
    }

    static func modifiers(_ flags: NSEvent.ModifierFlags) -> KeyModifiers {
        var m: KeyModifiers = []
        if flags.contains(.shift) { m.insert(.shift) }
        if flags.contains(.control) { m.insert(.control) }
        if flags.contains(.option) { m.insert(.option) }
        if flags.contains(.command) { m.insert(.command) }
        if flags.contains(.capsLock) { m.insert(.capsLock) }
        if flags.contains(.function) { m.insert(.function) }
        return m
    }

    static func input(from event: NSEvent, kind: KeyInput.Kind) -> KeyInput {
        KeyInput(keyCode: event.keyCode, kind: kind, characters: event.characters ?? "",
                 baseCharacters: event.charactersIgnoringModifiers ?? "", modifiers: modifiers(event.modifierFlags))
    }
}

/// SwiftUI wrapper.
struct RemoteScreenRepresentable: NSViewRepresentable {
    let controller: SessionController
    var pinchToZoom: Bool
    var dim: Float
    var zoomResetToken: Int

    final class Coordinator {
        var zoomResetToken = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> RemoteScreenView {
        let view = RemoteScreenView(frame: .zero)
        view.controller = controller
        view.pinchToZoom = pinchToZoom
        return view
    }

    func updateNSView(_ view: RemoteScreenView, context: Context) {
        if view.controller !== controller { view.controller = controller }
        view.pinchToZoom = pinchToZoom
        view.dim = dim
        _ = controller.framebufferRevision
        if context.coordinator.zoomResetToken != zoomResetToken {
            context.coordinator.zoomResetToken = zoomResetToken
            view.resetZoom()
        }
        view.setNeedsFrame()
    }
}
