import CoreGraphics
import Foundation

/// How the remote screen maps onto the session window. Pure math, shared by drawing and input, so a click
/// always lands on the remote pixel that's drawn under the pointer.
///
/// View coordinates are points with the origin at the top left.
public struct Viewport: Equatable, Sendable {
    /// The session view's size in points.
    public var viewSize: CGSize
    /// Screen pixels per point (2 on Retina displays).
    public var backingScale: CGFloat
    /// The part of the remote framebuffer shown: one display, or all of them.
    public var source: PixelRect
    public var mode: ScalingMode
    /// Local zoom from pinching (1 = no zoom).
    public var zoom: CGFloat = 1
    /// How far the content is scrolled, in points, when it's larger than the view.
    public var pan: CGPoint = .zero

    public static let maximumZoom: CGFloat = 8

    public init(viewSize: CGSize, backingScale: CGFloat, source: PixelRect, mode: ScalingMode, zoom: CGFloat = 1, pan: CGPoint = .zero) {
        self.viewSize = viewSize
        self.backingScale = max(1, backingScale)
        self.source = source
        self.mode = mode
        self.zoom = zoom
        self.pan = pan
    }

    /// Points per remote pixel before zooming.
    public var baseScale: CGFloat {
        guard source.width > 0, source.height > 0, viewSize.width > 0, viewSize.height > 0 else { return 1 }
        switch mode {
        case .actualSize:
            return 1 / backingScale
        case .fit:
            return min(viewSize.width / CGFloat(source.width), viewSize.height / CGFloat(source.height))
        case .resizeRemote:
            // The remote desktop follows the window. Until it has, fit what's there; once it matches, this is 1:1.
            let fit = min(viewSize.width / CGFloat(source.width), viewSize.height / CGFloat(source.height))
            let native = 1 / backingScale
            return abs(fit - native) < 0.02 * native ? native : min(fit, max(native, fit))
        }
    }

    /// Points per remote pixel, zoom included.
    public var scale: CGFloat { baseScale * zoom }

    /// Screen pixels per remote pixel. Whole numbers draw pixel for pixel (no smoothing).
    public var devicePixelsPerRemotePixel: CGFloat { scale * backingScale }

    public var isPixelExact: Bool {
        let d = devicePixelsPerRemotePixel
        return abs(d - d.rounded()) < 0.001 && d >= 1
    }

    public var contentSize: CGSize {
        CGSize(width: CGFloat(source.width) * scale, height: CGFloat(source.height) * scale)
    }

    /// Where the remote picture is drawn, in view points. Centred when smaller than the view, otherwise offset
    /// by the pan. Snapped to whole screen pixels so pixel-exact modes stay sharp.
    public var contentRect: CGRect {
        let size = contentSize
        var x = size.width <= viewSize.width ? (viewSize.width - size.width) / 2 : -clampedPan.x
        var y = size.height <= viewSize.height ? (viewSize.height - size.height) / 2 : -clampedPan.y
        x = (x * backingScale).rounded() / backingScale
        y = (y * backingScale).rounded() / backingScale
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    public var maximumPan: CGPoint {
        let size = contentSize
        return CGPoint(x: max(0, size.width - viewSize.width), y: max(0, size.height - viewSize.height))
    }

    public var clampedPan: CGPoint {
        let m = maximumPan
        return CGPoint(x: min(max(0, pan.x), m.x), y: min(max(0, pan.y), m.y))
    }

    public var canPan: Bool { maximumPan.x > 0 || maximumPan.y > 0 }

    /// The remote framebuffer pixel under a point in the view, clamped to the shown source.
    public func remotePixel(at point: CGPoint) -> (x: Int, y: Int) {
        let r = contentRect
        let s = scale
        guard s > 0 else { return (source.x, source.y) }
        let px = Int(((point.x - r.minX) / s).rounded(.down))
        let py = Int(((point.y - r.minY) / s).rounded(.down))
        return (source.x + min(max(0, px), source.width - 1), source.y + min(max(0, py), source.height - 1))
    }

    /// The view point at the centre of a remote pixel.
    public func viewPoint(forRemote x: Int, _ y: Int) -> CGPoint {
        let r = contentRect
        return CGPoint(x: r.minX + (CGFloat(x - source.x) + 0.5) * scale, y: r.minY + (CGFloat(y - source.y) + 0.5) * scale)
    }

    /// Pans so the pointer can reach every edge: near an edge of the view, the content slides under it.
    /// Returns true when the pan changed.
    @discardableResult
    public mutating func followPointer(_ point: CGPoint, edge: CGFloat = 24, step: CGFloat = 18) -> Bool {
        guard canPan else { return false }
        var p = clampedPan
        let before = p
        let m = maximumPan
        if point.x < edge { p.x -= step } else if point.x > viewSize.width - edge { p.x += step }
        if point.y < edge { p.y -= step } else if point.y > viewSize.height - edge { p.y += step }
        p.x = min(max(0, p.x), m.x)
        p.y = min(max(0, p.y), m.y)
        pan = p
        return p != before
    }

    /// Zooms by `factor` keeping the remote pixel under `anchor` where it is.
    public mutating func zoom(by factor: CGFloat, around anchor: CGPoint) {
        let oldRect = contentRect
        let oldScale = scale
        let newZoom = min(max(1, zoom * factor), Self.maximumZoom)
        guard newZoom != zoom, oldScale > 0 else { return }
        let contentX = (anchor.x - oldRect.minX) / oldScale, contentY = (anchor.y - oldRect.minY) / oldScale
        zoom = newZoom
        let s = scale
        pan = CGPoint(x: contentX * s - anchor.x, y: contentY * s - anchor.y)
        pan = clampedPan
    }

    /// The remote desktop size to ask for so it fills the view (Resize Remote to Window).
    public func desiredRemoteSize(retina: Bool) -> PixelSize {
        let factor = retina ? backingScale : 1
        var w = Int((viewSize.width * factor).rounded(.down))
        var h = Int((viewSize.height * factor).rounded(.down))
        w -= w % 2
        h -= h % 2
        return PixelSize(width: max(640, min(w, 8192)), height: max(480, min(h, 8192)))
    }
}
