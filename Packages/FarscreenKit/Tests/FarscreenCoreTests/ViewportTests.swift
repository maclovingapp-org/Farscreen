@testable import FarscreenCore
import CoreGraphics
import Testing

struct ViewportTests {
    let full = PixelRect(x: 0, y: 0, width: 2560, height: 1440)

    @Test func fitCentresAndScales() {
        let v = Viewport(viewSize: CGSize(width: 1280, height: 800), backingScale: 2, source: full, mode: .fit)
        #expect(v.scale == 0.5)
        #expect(v.contentRect == CGRect(x: 0, y: 40, width: 1280, height: 720))
        #expect(v.isPixelExact) // 0.5 pt × 2 = one screen pixel per remote pixel
    }

    @Test func actualSizeIsOneScreenPixelPerRemotePixel() {
        let v = Viewport(viewSize: CGSize(width: 1000, height: 600), backingScale: 2, source: full, mode: .actualSize)
        #expect(v.devicePixelsPerRemotePixel == 1)
        #expect(v.contentSize == CGSize(width: 1280, height: 720))
        #expect(v.canPan)
        #expect(v.maximumPan == CGPoint(x: 280, y: 120))
    }

    @Test func pointerMapsToTheDrawnPixel() {
        let v = Viewport(viewSize: CGSize(width: 1280, height: 800), backingScale: 2, source: full, mode: .fit)
        #expect(v.remotePixel(at: CGPoint(x: 0, y: 40)) == (0, 0))
        #expect(v.remotePixel(at: CGPoint(x: 1279.9, y: 759.9)) == (2559, 1439))
        #expect(v.remotePixel(at: CGPoint(x: -50, y: -50)) == (0, 0)) // letterbox clamps
        let p = v.viewPoint(forRemote: 1000, 500)
        #expect(v.remotePixel(at: p) == (1000, 500))
    }

    @Test func oneDisplayOfSeveral() {
        let second = PixelRect(x: 2560, y: 0, width: 1920, height: 1080)
        let v = Viewport(viewSize: CGSize(width: 960, height: 540), backingScale: 1, source: second, mode: .fit)
        #expect(v.remotePixel(at: CGPoint(x: 0, y: 0)) == (2560, 0))
        #expect(v.remotePixel(at: CGPoint(x: 959, y: 539)) == (4478, 1078))
    }

    @Test func edgePanningFollowsThePointer() {
        var v = Viewport(viewSize: CGSize(width: 1000, height: 600), backingScale: 2, source: full, mode: .actualSize)
        let moved = v.followPointer(CGPoint(x: 995, y: 300))
        #expect(moved)
        #expect(v.clampedPan.x > 0)
        for _ in 0..<100 { v.followPointer(CGPoint(x: 995, y: 595)) }
        #expect(v.clampedPan == v.maximumPan)
        let movedInMiddle = v.followPointer(CGPoint(x: 500, y: 300))
        #expect(!movedInMiddle)
    }

    @Test func pinchZoomKeepsTheAnchor() {
        var v = Viewport(viewSize: CGSize(width: 1280, height: 720), backingScale: 2, source: full, mode: .fit)
        let anchor = CGPoint(x: 400, y: 300)
        let before = v.remotePixel(at: anchor)
        v.zoom(by: 2, around: anchor)
        #expect(v.zoom == 2)
        let after = v.remotePixel(at: anchor)
        #expect(abs(after.x - before.x) <= 1 && abs(after.y - before.y) <= 1)
        v.zoom(by: 0.1, around: anchor)
        #expect(v.zoom == 1)
    }

    @Test func resizeRemoteAsksForTheWindowsPixels() {
        let v = Viewport(viewSize: CGSize(width: 1201, height: 801), backingScale: 2, source: full, mode: .resizeRemote)
        #expect(v.desiredRemoteSize(retina: true) == PixelSize(width: 2402, height: 1602))
        #expect(v.desiredRemoteSize(retina: false) == PixelSize(width: 1200, height: 800))
        let matched = Viewport(viewSize: CGSize(width: 1280, height: 720), backingScale: 2, source: full, mode: .resizeRemote)
        #expect(matched.isPixelExact)
    }
}
