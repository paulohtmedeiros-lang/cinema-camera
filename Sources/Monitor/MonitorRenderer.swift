import MetalKit
import SwiftUI
import CoreVideo

// Monitor em Metal: desenha o último quadro da câmera com look, zebra e peaking.
// Os quadros chegam pela fila de captura; o desenho acontece no ritmo da tela.

struct MonitorUniforms {
    var peakColor = SIMD4<Float>(1, 0.16, 0.12, 1)
    var scale = SIMD2<Float>(1, 1)
    var texel = SIMD2<Float>(0.001, 0.001)
    var lutMix: Float = 0
    var peakThreshold: Float = 0.24
    var zebraThreshold: Float = 0.95
    var time: Float = 0
    var flags: UInt32 = 0
    var lutSize: Float = 2
    var pad = SIMD2<Float>(0, 0)
}

struct MonitorSettings {
    var peaking = false
    var peakColor = SIMD4<Float>(1, 0.16, 0.12, 1)
    var peakThreshold: Float = 0.24
    var zebra = false
    var zebraThreshold: Float = 0.95
    var mirror = false
    var lutMix: Float = 0
    var falseColor = false
    var desqueeze: Float = 1
}

final class MonitorRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private var cache: CVMetalTextureCache?
    private let lock = NSLock()
    private var latest: CVPixelBuffer?
    private var lutTexture: MTLTexture?
    private var lutSize: Float = 2
    private var hasLUT = false
    private let start = CACurrentMediaTime()
    var settings = MonitorSettings() { didSet { dirty = true } }
    private var frameID = 0
    private var drawnID = -1
    private var dirty = true

    static func make() -> MonitorRenderer? {
        guard let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue(), let lib = dev.makeDefaultLibrary() else { return nil }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = lib.makeFunction(name: "monitorVertex")
        desc.fragmentFunction = lib.makeFunction(name: "monitorFragment")
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let p = try? dev.makeRenderPipelineState(descriptor: desc) else { return nil }
        return MonitorRenderer(device: dev, queue: q, pipeline: p)
    }

    private init(device: MTLDevice, queue: MTLCommandQueue, pipeline: MTLRenderPipelineState) {
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
        super.init()
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        setLUT(nil)
    }

    func push(_ pb: CVPixelBuffer) {
        lock.lock()
        latest = pb
        frameID &+= 1
        lock.unlock()
    }

    func setLUT(_ lut: LUTData?) {
        let l = lut ?? LUTData(size: 2, data: [0, 0, 0, 1, 1, 0, 0, 1, 0, 1, 0, 1, 1, 1, 0, 1, 0, 0, 1, 1, 1, 0, 1, 1, 0, 1, 1, 1, 1, 1, 1, 1])
        let d = MTLTextureDescriptor()
        d.textureType = .type3D
        d.pixelFormat = .rgba16Float
        d.width = l.size
        d.height = l.size
        d.depth = l.size
        d.usage = .shaderRead
        guard let tex = device.makeTexture(descriptor: d) else { return }
        let half = l.data.map { Float16($0) }
        half.withUnsafeBytes { raw in
            tex.replace(region: MTLRegionMake3D(0, 0, 0, l.size, l.size, l.size), mipmapLevel: 0, slice: 0,
                        withBytes: raw.baseAddress!, bytesPerRow: l.size * 8, bytesPerImage: l.size * l.size * 8)
        }
        lock.lock()
        lutTexture = tex
        lutSize = Float(l.size)
        hasLUT = lut != nil
        lock.unlock()
        dirty = true
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        lock.lock()
        let pb = latest
        let lutTex = lutTexture
        let lSize = lutSize
        let useLUT = hasLUT
        let fid = frameID
        lock.unlock()
        // só redesenha quando chega quadro novo ou um ajuste muda (economiza bateria e calor)
        if fid == drawnID && !dirty { return }
        drawnID = fid
        dirty = false
        guard let pb, let cache, let lutTex,
              let drawable = view.currentDrawable, let pass = view.currentRenderPassDescriptor,
              let cmd = queue.makeCommandBuffer() else { return }
        let w = CVPixelBufferGetWidth(pb)
        let h = CVPixelBufferGetHeight(pb)
        var cvTex: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, pb, nil, .bgra8Unorm, w, h, 0, &cvTex)
        guard let cvTex, let tex = CVMetalTextureGetTexture(cvTex) else { return }

        let ds = view.drawableSize
        guard ds.width > 1, ds.height > 1 else { return }
        let viewAspect = Float(ds.width / max(ds.height, 1))
        let bufAspect = Float(w) / Float(max(h, 1)) * max(settings.desqueeze, 1)
        var u = MonitorUniforms()
        if bufAspect > viewAspect {
            u.scale = SIMD2<Float>(1, viewAspect / bufAspect)
        } else {
            u.scale = SIMD2<Float>(bufAspect / viewAspect, 1)
        }
        let shownW = Float(ds.width) * u.scale.x
        let shownH = Float(ds.height) * u.scale.y
        u.texel = SIMD2<Float>(max(1 / Float(w), 1 / max(shownW, 1)), max(1 / Float(h), 1 / max(shownH, 1)))
        let s = settings
        u.lutMix = useLUT ? s.lutMix : 0
        u.lutSize = lSize
        u.peakColor = s.peakColor
        u.peakThreshold = s.peakThreshold
        u.zebraThreshold = s.zebraThreshold
        u.time = Float(CACurrentMediaTime() - start)
        u.flags = (s.peaking ? 1 : 0) | (s.zebra ? 2 : 0) | (s.mirror ? 4 : 0) | (s.falseColor ? 8 : 0)

        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        pass.colorAttachments[0].loadAction = .clear
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }
        enc.setRenderPipelineState(pipeline)
        enc.setVertexBytes(&u, length: MemoryLayout<MonitorUniforms>.stride, index: 0)
        enc.setFragmentBytes(&u, length: MemoryLayout<MonitorUniforms>.stride, index: 0)
        enc.setFragmentTexture(tex, index: 0)
        enc.setFragmentTexture(lutTex, index: 1)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }
}

struct MonitorView: UIViewRepresentable {
    let renderer: MonitorRenderer

    func makeUIView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: renderer.device)
        v.colorPixelFormat = .bgra8Unorm
        v.framebufferOnly = true
        v.preferredFramesPerSecond = 60
        v.enableSetNeedsDisplay = false
        v.isPaused = false
        v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        v.backgroundColor = .black
        v.isUserInteractionEnabled = false // toques vão para os gestos da tela (foco, zoom)
        v.delegate = renderer
        return v
    }

    func updateUIView(_ uiView: MTKView, context: Context) {}
}
