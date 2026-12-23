import FarscreenCore
import Metal
import QuartzCore

/// Draws the remote framebuffer with Metal. Only the changed regions are copied into the texture; the quad is
/// drawn with pixel-exact sampling at whole-number scales and a small box filter when shrinking, so text stays
/// sharp on Retina displays.
@MainActor
final class MetalRenderer {
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let nearest: MTLSamplerState
    private let linear: MTLSamplerState
    private var texture: MTLTexture?
    private var textureGeneration = -1
    private weak var textureSource: Framebuffer?
    var hasPicture: Bool { texture != nil }

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        do {
            let library = try device.makeLibrary(source: Self.shaderSource, options: nil)
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = library.makeFunction(name: "screen_vertex")
            desc.fragmentFunction = library.makeFunction(name: "screen_fragment")
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipeline = try device.makeRenderPipelineState(descriptor: desc)
        } catch {
            return nil
        }
        let s = MTLSamplerDescriptor()
        s.minFilter = .nearest
        s.magFilter = .nearest
        s.sAddressMode = .clampToEdge
        s.tAddressMode = .clampToEdge
        guard let n = device.makeSamplerState(descriptor: s) else { return nil }
        nearest = n
        s.minFilter = .linear
        s.magFilter = .linear
        guard let l = device.makeSamplerState(descriptor: s) else { return nil }
        linear = l
    }

    /// Copies what changed in `framebuffer` into the texture. Returns true when there was something new.
    @discardableResult
    func upload(from framebuffer: Framebuffer) -> Bool {
        if textureSource !== framebuffer {
            textureSource = framebuffer
            textureGeneration = -1
        }
        return framebuffer.drain { pixels, bytesPerRow, size, generation, dirty in
            if generation != textureGeneration || texture == nil || texture!.width != size.width || texture!.height != size.height {
                let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: size.width, height: size.height, mipmapped: false)
                desc.usage = [.shaderRead]
                desc.storageMode = .shared
                texture = device.makeTexture(descriptor: desc)
                textureGeneration = generation
                texture?.replace(region: MTLRegionMake2D(0, 0, size.width, size.height), mipmapLevel: 0, withBytes: pixels, bytesPerRow: bytesPerRow)
                return
            }
            for r in dirty {
                texture?.replace(region: MTLRegionMake2D(r.x, r.y, r.width, r.height), mipmapLevel: 0,
                                 withBytes: pixels + r.y * bytesPerRow + r.x * 4, bytesPerRow: bytesPerRow)
            }
        }
    }

    struct Uniforms {
        var destination: SIMD4<Float> // x, y, w, h in clip space
        var source: SIMD4<Float>      // u, v, w, h in texture coordinates
        var texelStep: SIMD2<Float>   // one texel in uv
        var taps: Int32               // box filter taps per axis (1 = single sample)
        var dim: Float                // 0…1 darkening while reconnecting
    }

    /// Draws into the layer. `viewport` gives where; `dim` darkens the picture under an overlay.
    func draw(in layer: CAMetalLayer, viewport: Viewport, dim: Float, background: MTLClearColor) {
        guard let drawable = layer.nextDrawable(), let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = background
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        if let texture, viewport.viewSize.width > 0, viewport.viewSize.height > 0 {
            let rect = viewport.contentRect
            let vw = Float(viewport.viewSize.width), vh = Float(viewport.viewSize.height)
            let x0 = Float(rect.minX) / vw * 2 - 1, x1 = Float(rect.maxX) / vw * 2 - 1
            let y0 = 1 - Float(rect.minY) / vh * 2, y1 = 1 - Float(rect.maxY) / vh * 2
            let tw = Float(texture.width), th = Float(texture.height)
            let src = viewport.source
            let ratio = Float(1 / max(viewport.devicePixelsPerRemotePixel, 0.0001))
            var u = Uniforms(
                destination: SIMD4(x0, y0, x1 - x0, y1 - y0),
                source: SIMD4(Float(src.x) / tw, Float(src.y) / th, Float(src.width) / tw, Float(src.height) / th),
                texelStep: SIMD2(1 / tw, 1 / th),
                taps: ratio > 1.05 ? Int32(min(4, ceil(ratio))) : 1,
                dim: dim
            )
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.setFragmentSamplerState(viewport.isPixelExact ? nearest : linear, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    func reset() {
        texture = nil
        textureSource = nil
    }

    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float4 destination;
        float4 source;
        float2 texelStep;
        int taps;
        float dim;
    };

    struct VOut {
        float4 position [[position]];
        float2 uv;
    };

    vertex VOut screen_vertex(uint vid [[vertex_id]], constant Uniforms &u [[buffer(0)]]) {
        float2 corner = float2(vid & 1, vid >> 1);
        VOut out;
        out.position = float4(u.destination.xy + corner * u.destination.zw, 0, 1);
        out.uv = u.source.xy + corner * u.source.zw;
        return out;
    }

    fragment float4 screen_fragment(VOut in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                                    texture2d<float> tex [[texture(0)]], sampler s [[sampler(0)]]) {
        float3 color;
        if (u.taps <= 1) {
            color = tex.sample(s, in.uv).rgb;
        } else {
            // Shrinking: average a small grid of samples across the footprint of one screen pixel.
            float2 footprint = u.texelStep * float(u.taps);
            float3 sum = 0;
            for (int y = 0; y < u.taps; y++) {
                for (int x = 0; x < u.taps; x++) {
                    float2 offset = (float2(x, y) + 0.5) / float(u.taps) - 0.5;
                    sum += tex.sample(s, in.uv + offset * footprint).rgb;
                }
            }
            color = sum / float(u.taps * u.taps);
        }
        return float4(color * (1.0 - u.dim), 1.0);
    }
    """
}
