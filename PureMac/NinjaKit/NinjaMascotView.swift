import SwiftUI
import MetalKit
import simd
import QuartzCore

// MARK: - Ninja mascot renderer (Metal)
//
// Renders the 3D ninja from Resources/NinjaMascot.glb for the Smart Scan
// hero, recoloured into the violet/magenta Smart Scan palette. The model is
// lit with a soft neutral key light, a violet fill, a magenta back rim and
// an additive Fresnel rim so the dark cloak and indigo hat read cleanly on
// the mesh-gradient canvas. Each frame the renderer reads the real pointer
// location in window coordinates and steers both eyes toward it (exponential
// smoothing, clamped to a subtle range), while the whole figure follows with
// a slower, very subtle yaw/pitch turn (≈6° / ≈1.8°). All new code lives in
// NinjaKit/.

struct NinjaMascotView: NSViewRepresentable {
    var animates: Bool = true

    func makeCoordinator() -> Coordinator {
        Coordinator(animates: animates)
    }

    func makeNSView(context: Context) -> MTKView {
        let view = NinjaMascotMTKView(frame: .zero, device: NinjaMascotRenderer.preferredDevice())
        let sampleCount = view.device.map { $0.supportsTextureSampleCount(4) ? 4 : 1 } ?? 1
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.wantsLayer = true
        view.layer?.isOpaque = false
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 60
        view.autoResizeDrawable = true
        view.enableSetNeedsDisplay = !animates
        view.isPaused = !animates
        context.coordinator.attach(to: view, sampleCount: sampleCount)
        return view
    }

    func updateNSView(_ view: MTKView, context: Context) {
        context.coordinator.setAnimating(animates)
    }

    static func dismantleNSView(_ nsView: MTKView, coordinator: Coordinator) {
        coordinator.detach()
        nsView.delegate = nil
        nsView.isPaused = true
    }

    final class Coordinator {
        private var animates: Bool
        private var renderer: NinjaMascotRenderer?
        private weak var view: MTKView?

        init(animates: Bool) {
            self.animates = animates
        }

        func attach(to view: MTKView, sampleCount: Int) {
            self.view = view
            guard let device = view.device else {
                NSLog("[NinjaMascot] No Metal device available")
                return
            }
            guard let asset = NinjaMascotAsset.shared,
                  let renderer = NinjaMascotRenderer.make(device: device, asset: asset, sampleCount: sampleCount) else {
                return
            }
            self.renderer = renderer
            renderer.view = view
            renderer.animates = animates
            view.delegate = renderer
            view.isPaused = !animates
            view.enableSetNeedsDisplay = !animates
            if !animates {
                DispatchQueue.main.async { [weak view] in view?.needsDisplay = true }
            }
        }

        func setAnimating(_ on: Bool) {
            guard on != animates else { return }
            animates = on
            renderer?.animates = on
            renderer?.resetClock()
            guard let view else { return }
            view.isPaused = !on
            view.enableSetNeedsDisplay = !on
            if !on {
                DispatchQueue.main.async { [weak view] in view?.needsDisplay = true }
            }
        }

        func detach() {
            renderer?.animates = false
            renderer?.view = nil
            renderer = nil
            view = nil
        }
    }
}

/// Transparent MTKView: the SwiftUI palette behind it shows through the
/// cleared pixels, while rendered mascot pixels composite on top.
private final class NinjaMascotMTKView: MTKView {
    override var isOpaque: Bool { false }
}

// MARK: - Uniforms (layout matches NinjaUniforms in the shader)

private struct NinjaMascotUniforms {
    var viewProjection: simd_float4x4
    var cameraPosition: SIMD4<Float>
    var partOffset: SIMD4<Float>
    /// x = yaw (radians, + turns toward +X / viewer's right), y = pitch (radians, + tilts nose down)
    var turn: SIMD4<Float>
    var keyDir: SIMD4<Float>
    var fillDir: SIMD4<Float>
    var backDir: SIMD4<Float>
    var topDir: SIMD4<Float>
    var keyColor: SIMD4<Float>
    var fillColor: SIMD4<Float>
    var backColor: SIMD4<Float>
    var rimColor: SIMD4<Float>
    var rimWarm: SIMD4<Float>
    var ambTop: SIMD4<Float>
    var ambBottom: SIMD4<Float>
}

// MARK: - Renderer

final class NinjaMascotRenderer: NSObject, MTKViewDelegate {
    static func preferredDevice() -> MTLDevice? {
        MTLCopyAllDevices().first ?? MTLCreateSystemDefaultDevice()
    }

    var animates: Bool = true
    weak var view: MTKView?

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let compositePipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let sampleCount: Int
    private let asset: NinjaMascotAsset
    private let bodyMesh: GPUMesh
    private let leftRing: GPUMesh
    private let leftPupil: GPUMesh
    private let rightRing: GPUMesh
    private let rightPupil: GPUMesh

    private var msaaColorTexture: MTLTexture?
    private var depthTexture: MTLTexture?
    private var resolveTexture: MTLTexture?
    private var targetWidth = 0
    private var targetHeight = 0

    private var lastTime: CFTimeInterval?
    private var currentLook = SIMD2<Float>.zero
    private var targetLook = SIMD2<Float>.zero
    /// Slower companion to `currentLook`: the eyes lead, the whole figure
    /// follows a beat later with a very subtle turn toward the cursor.
    private var turnLook = SIMD2<Float>.zero
    private var fitAspect: Float = 0
    private var fitDistance: Float = 0

    /// Maximum eye travel in normalised model units (model height = 2).
    /// Subtle: about a third of an eye radius at full deflection.
    private let maxGazeX: Float = 0.030
    private let maxGazeY: Float = 0.021
    /// The coloured rim lags the pupil a little so it never uncovers the socket.
    private let ringFollow: Float = 0.62
    /// Whole-figure turn toward the pointer: subtle, just enough to feel like
    /// the ninja is leaning in to watch (≈6° yaw, ≈1.8° pitch at full deflection).
    private let maxTurnYaw: Float = 0.105
    private let maxTurnPitch: Float = 0.032

    private struct GPUMesh {
        let vertex: MTLBuffer
        let index: MTLBuffer
        let indexCount: Int
    }

    private init(device: MTLDevice, queue: MTLCommandQueue, pipeline: MTLRenderPipelineState,
                 compositePipeline: MTLRenderPipelineState, depthState: MTLDepthStencilState,
                 sampleCount: Int, asset: NinjaMascotAsset, body: GPUMesh, leftRing: GPUMesh,
                 leftPupil: GPUMesh, rightRing: GPUMesh, rightPupil: GPUMesh) {
        self.device = device
        self.commandQueue = queue
        self.pipeline = pipeline
        self.compositePipeline = compositePipeline
        self.depthState = depthState
        self.sampleCount = sampleCount
        self.asset = asset
        self.bodyMesh = body
        self.leftRing = leftRing
        self.leftPupil = leftPupil
        self.rightRing = rightRing
        self.rightPupil = rightPupil
        super.init()
    }

    static func make(device: MTLDevice, asset: NinjaMascotAsset, sampleCount: Int) -> NinjaMascotRenderer? {
        guard let queue = device.makeCommandQueue() else {
            NSLog("[NinjaMascot] Could not create Metal command queue")
            return nil
        }
        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: shaderSource, options: nil)
        } catch {
            NSLog("[NinjaMascot] Shader compilation failed: \(error)")
            return nil
        }
        guard let vertexFn = library.makeFunction(name: "ninjaMascotVertex"),
              let fragmentFn = library.makeFunction(name: "ninjaMascotFragment"),
              let compositeVertexFn = library.makeFunction(name: "ninjaCompositeVertex"),
              let compositeFragmentFn = library.makeFunction(name: "ninjaCompositeFragment") else {
            NSLog("[NinjaMascot] Shader functions missing")
            return nil
        }

        let sceneDesc = MTLRenderPipelineDescriptor()
        sceneDesc.vertexFunction = vertexFn
        sceneDesc.fragmentFunction = fragmentFn
        sceneDesc.rasterSampleCount = sampleCount
        sceneDesc.colorAttachments[0].pixelFormat = .rgba16Float
        sceneDesc.depthAttachmentPixelFormat = .depth32Float
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: sceneDesc) else {
            NSLog("[NinjaMascot] Scene pipeline creation failed")
            return nil
        }

        let compositeDesc = MTLRenderPipelineDescriptor()
        compositeDesc.vertexFunction = compositeVertexFn
        compositeDesc.fragmentFunction = compositeFragmentFn
        compositeDesc.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let compositePipeline = try? device.makeRenderPipelineState(descriptor: compositeDesc) else {
            NSLog("[NinjaMascot] Composite pipeline creation failed")
            return nil
        }

        let depthDesc = MTLDepthStencilDescriptor()
        depthDesc.depthCompareFunction = .less
        depthDesc.isDepthWriteEnabled = true
        guard let depthState = device.makeDepthStencilState(descriptor: depthDesc) else { return nil }

        guard let body = makeGPUMesh(asset.body, device: device),
              let leftRing = makeGPUMesh(asset.leftEyeRing, device: device),
              let leftPupil = makeGPUMesh(asset.leftEyePupil, device: device),
              let rightRing = makeGPUMesh(asset.rightEyeRing, device: device),
              let rightPupil = makeGPUMesh(asset.rightEyePupil, device: device) else {
            NSLog("[NinjaMascot] Could not upload mascot geometry")
            return nil
        }

        return NinjaMascotRenderer(
            device: device, queue: queue, pipeline: pipeline, compositePipeline: compositePipeline,
            depthState: depthState, sampleCount: sampleCount, asset: asset, body: body,
            leftRing: leftRing, leftPupil: leftPupil, rightRing: rightRing, rightPupil: rightPupil
        )
    }

    private static func makeGPUMesh(_ mesh: NinjaMascotMesh, device: MTLDevice) -> GPUMesh? {
        guard !mesh.vertices.isEmpty, !mesh.indices.isEmpty else { return nil }
        let vertexLength = mesh.vertices.count * MemoryLayout<NinjaMascotVertex>.stride
        let indexLength = mesh.indices.count * MemoryLayout<UInt32>.stride
        guard let vertex = mesh.vertices.withUnsafeBytes({ raw -> MTLBuffer? in
            guard let base = raw.baseAddress else { return nil }
            return device.makeBuffer(bytes: base, length: vertexLength, options: .storageModeShared)
        }), let index = mesh.indices.withUnsafeBytes({ raw -> MTLBuffer? in
            guard let base = raw.baseAddress else { return nil }
            return device.makeBuffer(bytes: base, length: indexLength, options: .storageModeShared)
        }) else { return nil }
        return GPUMesh(vertex: vertex, index: index, indexCount: mesh.indices.count)
    }

    func resetClock() {
        lastTime = nil
        if !animates {
            currentLook = .zero
            targetLook = .zero
            turnLook = .zero
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        if !animates { view.needsDisplay = true }
    }

    // MARK: Targets

    private func ensureTargets(width: Int, height: Int) -> Bool {
        if targetWidth == width, targetHeight == height, resolveTexture != nil, depthTexture != nil,
           sampleCount == 1 || msaaColorTexture != nil {
            return true
        }
        let resolveDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false
        )
        resolveDesc.usage = [.renderTarget, .shaderRead]
        resolveDesc.storageMode = .private
        guard let resolve = device.makeTexture(descriptor: resolveDesc) else { return false }

        let depthDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .depth32Float, width: width, height: height, mipmapped: false
        )
        depthDesc.usage = [.renderTarget]
        depthDesc.storageMode = .private
        if sampleCount > 1 {
            depthDesc.textureType = .type2DMultisample
            depthDesc.sampleCount = sampleCount
        }
        guard let depth = device.makeTexture(descriptor: depthDesc) else { return false }

        var msaa: MTLTexture?
        if sampleCount > 1 {
            let msaaDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false
            )
            msaaDesc.textureType = .type2DMultisample
            msaaDesc.sampleCount = sampleCount
            msaaDesc.usage = [.renderTarget]
            msaaDesc.storageMode = .private
            guard let texture = device.makeTexture(descriptor: msaaDesc) else { return false }
            msaa = texture
        }

        resolveTexture = resolve
        depthTexture = depth
        msaaColorTexture = msaa
        targetWidth = width
        targetHeight = height
        return true
    }

    // MARK: Cursor tracking

    /// Direction from the mascot to the pointer in view space, clamped to
    /// the unit disc: +x = look right, +y = look up. Uses the real pointer
    /// location in window space, so the eyes keep following the cursor even
    /// when it leaves the mascot frame (and clamp at full deflection).
    private func cursorLookTarget(in view: MTKView) -> SIMD2<Float> {
        guard let window = view.window, window.isVisible,
              window.occlusionState.contains(.visible) else { return .zero }
        let mouse = NSEvent.mouseLocation
        let windowPoint = window.convertPoint(fromScreen: mouse)
        let local = view.convert(windowPoint, from: nil)
        let bounds = view.bounds
        guard bounds.width > 1, bounds.height > 1 else { return .zero }

        let refX = max(bounds.width * 0.62, 250)
        let refY = max(bounds.height * 0.60, 235)
        var v = SIMD2<Float>(
            Float((local.x - bounds.midX) / refX),
            Float((local.y - bounds.midY) / refY)
        )
        v.x = max(-1, min(1, v.x))
        v.y = max(-1, min(1, v.y))
        let length = simd_length(v)
        if length > 1 { v /= length }
        return v
    }

    // MARK: Draw

    func draw(in view: MTKView) {
        guard view.bounds.width > 1, view.bounds.height > 1,
              let drawable = view.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        let drawableSize = view.drawableSize
        let width = Int(max(1, drawableSize.width.rounded()))
        let height = Int(max(1, drawableSize.height.rounded()))
        guard ensureTargets(width: width, height: height),
              let resolve = resolveTexture, let depth = depthTexture else { return }
        let sceneColor = sampleCount > 1 ? msaaColorTexture : resolve
        guard let sceneColor else { return }

        let now = CACurrentMediaTime()
        let dt: Float
        if let lastTime {
            dt = Float(min(0.05, max(1.0 / 240.0, now - lastTime)))
        } else {
            dt = 1.0 / 60.0
        }
        lastTime = now

        if animates {
            targetLook = cursorLookTarget(in: view)
            let response = 1 - exp(-dt * 9.0)
            currentLook += (targetLook - currentLook) * response
            let turnResponse = 1 - exp(-dt * 4.2)
            turnLook += (currentLook - turnLook) * turnResponse
        } else {
            targetLook = .zero
            currentLook = .zero
            turnLook = .zero
        }

        // Camera: fixed front view with a slight downward tilt so the top of
        // the hat reads; distance is solved from the actual mascot vertices
        // so the figure fills any viewport aspect without cropping.
        let aspect = Float(width) / Float(height)
        let fovY: Float = 24 * .pi / 180
        let tanHalf = tan(fovY * 0.5)
        let target = SIMD3<Float>(0, 0, 0)
        let towardCamera = simd_normalize(SIMD3<Float>(0, 0.13, 1))
        let forward = -towardCamera
        let worldUp = SIMD3<Float>(0, 1, 0)
        let right = simd_normalize(simd_cross(forward, worldUp))
        let up = simd_cross(right, forward)
        if abs(fitAspect - aspect) > 0.001 {
            fitAspect = aspect
            fitDistance = fittedDistance(aspect: aspect, right: right, up: up, forward: forward, tanHalf: tanHalf)
        }
        let distance = fitDistance
        let eye = target - forward * distance
        let viewMatrix = lookAt(eye: eye, target: target, up: worldUp)
        let projection = perspective(fovY: fovY, aspect: aspect,
                                     near: max(0.05, distance - 2.2), far: distance + 2.2)
        let viewProjection = projection * viewMatrix

        func camDir(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> {
            simd_normalize(right * x + up * y + towardCamera * z)
        }
        func vec4(_ v: SIMD3<Float>) -> SIMD4<Float> {
            SIMD4<Float>(v.x, v.y, v.z, 0)
        }

        var uniforms = NinjaMascotUniforms(
            viewProjection: viewProjection,
            cameraPosition: SIMD4<Float>(eye.x, eye.y, eye.z, 1),
            partOffset: .zero,
            turn: SIMD4<Float>(turnLook.x * maxTurnYaw, -turnLook.y * maxTurnPitch, 0, 0),
            keyDir: vec4(camDir(-0.55, 0.72, 0.62)),
            fillDir: vec4(camDir(0.85, 0.15, 0.50)),
            backDir: vec4(camDir(0.10, 0.90, -0.50)),
            topDir: vec4(camDir(0.00, 0.90, 0.30)),
            keyColor: vec4(SIMD3<Float>(0.98, 0.95, 0.94) * 2.6),
            fillColor: vec4(SIMD3<Float>(0.62, 0.40, 1.00) * 1.3),
            backColor: vec4(SIMD3<Float>(1.00, 0.45, 0.85) * 1.5),
            rimColor: vec4(SIMD3<Float>(1.00, 0.55, 0.95) * 1.15 * 0.9),
            rimWarm: vec4(SIMD3<Float>(0.86, 0.76, 1.00) * 0.55 * 0.7),
            ambTop: vec4(SIMD3<Float>(0.30, 0.22, 0.50)),
            ambBottom: vec4(SIMD3<Float>(0.10, 0.06, 0.20))
        )

        let gaze = SIMD3<Float>(currentLook.x * maxGazeX, currentLook.y * maxGazeY, 0)
        let ringGaze = gaze * ringFollow
        let draws: [(GPUMesh, SIMD3<Float>)] = [
            (bodyMesh, .zero),
            (leftRing, ringGaze),
            (leftPupil, gaze),
            (rightRing, ringGaze),
            (rightPupil, gaze)
        ]

        // Scene pass → HDR (multisampled, resolved when MSAA is on).
        let scenePass = MTLRenderPassDescriptor()
        scenePass.colorAttachments[0].texture = sceneColor
        scenePass.colorAttachments[0].loadAction = .clear
        scenePass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        if sampleCount > 1 {
            scenePass.colorAttachments[0].storeAction = .multisampleResolve
            scenePass.colorAttachments[0].resolveTexture = resolve
        } else {
            scenePass.colorAttachments[0].storeAction = .store
        }
        scenePass.depthAttachment.texture = depth
        scenePass.depthAttachment.loadAction = .clear
        scenePass.depthAttachment.clearDepth = 1.0
        scenePass.depthAttachment.storeAction = .dontCare

        guard let sceneEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: scenePass) else { return }
        sceneEncoder.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(width), height: Double(height), znear: 0, zfar: 1))
        sceneEncoder.setRenderPipelineState(pipeline)
        sceneEncoder.setDepthStencilState(depthState)
        sceneEncoder.setCullMode(.none)

        let uniformLength = MemoryLayout<NinjaMascotUniforms>.stride
        for (mesh, offset) in draws {
            uniforms.partOffset = SIMD4<Float>(offset.x, offset.y, offset.z, 0)
            sceneEncoder.setVertexBuffer(mesh.vertex, offset: 0, index: 0)
            sceneEncoder.setVertexBytes(&uniforms, length: uniformLength, index: 1)
            sceneEncoder.setFragmentBytes(&uniforms, length: uniformLength, index: 1)
            sceneEncoder.drawIndexedPrimitives(
                type: .triangle, indexCount: mesh.indexCount, indexType: .uint32,
                indexBuffer: mesh.index, indexBufferOffset: 0
            )
        }
        sceneEncoder.endEncoding()

        // Composite pass → drawable, premultiplying RGB by coverage so the
        // resolved silhouette edges blend cleanly over the SwiftUI canvas.
        let compositePass = MTLRenderPassDescriptor()
        compositePass.colorAttachments[0].texture = drawable.texture
        compositePass.colorAttachments[0].loadAction = .dontCare
        compositePass.colorAttachments[0].storeAction = .store
        guard let compositeEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: compositePass) else { return }
        compositeEncoder.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(width), height: Double(height), znear: 0, zfar: 1))
        compositeEncoder.setRenderPipelineState(compositePipeline)
        compositeEncoder.setFragmentTexture(resolve, index: 0)
        compositeEncoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        compositeEncoder.endEncoding()

        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    /// Smallest camera distance at which every vertex of the mascot fits
    /// inside the frame for the given aspect (cached per aspect).
    private func fittedDistance(aspect: Float, right: SIMD3<Float>, up: SIMD3<Float>,
                                forward: SIMD3<Float>, tanHalf: Float) -> Float {
        let margin: Float = 0.90
        var distance: Float = 0.2
        let xScale = 1 / (tanHalf * aspect * margin)
        let yScale = 1 / (tanHalf * margin)
        func consider(_ vertices: [NinjaMascotVertex]) {
            for vertex in vertices {
                let p = vertex.position
                let x = abs(simd_dot(p, right))
                let y = abs(simd_dot(p, up))
                let zRel = simd_dot(p, forward)
                distance = max(distance, x * xScale - zRel)
                distance = max(distance, y * yScale - zRel)
            }
        }
        consider(asset.body.vertices)
        consider(asset.leftEyeRing.vertices)
        consider(asset.leftEyePupil.vertices)
        consider(asset.rightEyeRing.vertices)
        consider(asset.rightEyePupil.vertices)
        return distance
    }

    private func perspective(fovY: Float, aspect: Float, near: Float, far: Float) -> simd_float4x4 {
        let ys = 1 / tan(fovY * 0.5)
        let xs = ys / max(aspect, 0.001)
        let zs = far / (near - far)
        return simd_float4x4(columns: (
            SIMD4<Float>(xs, 0, 0, 0),
            SIMD4<Float>(0, ys, 0, 0),
            SIMD4<Float>(0, 0, zs, -1),
            SIMD4<Float>(0, 0, near * zs, 0)
        ))
    }

    private func lookAt(eye: SIMD3<Float>, target: SIMD3<Float>, up: SIMD3<Float>) -> simd_float4x4 {
        let f = simd_normalize(target - eye)
        let r = simd_normalize(simd_cross(f, up))
        let u = simd_cross(r, f)
        return simd_float4x4(columns: (
            SIMD4<Float>(r.x, u.x, -f.x, 0),
            SIMD4<Float>(r.y, u.y, -f.y, 0),
            SIMD4<Float>(r.z, u.z, -f.z, 0),
            SIMD4<Float>(-simd_dot(r, eye), -simd_dot(u, eye), simd_dot(f, eye), 1)
        ))
    }

    // MARK: Shaders (compiled at runtime like NinjaCrystalOrb)

    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct NinjaVIn {
        float3 position;
        float3 normal;
        float4 baseColor;   // linear rgb + roughness
        float4 params;      // x metallic, y kind (0 body, 1 eye rim, 2 pupil)
    };

    struct NinjaVOut {
        float4 position [[position]];
        float3 worldPos;
        float3 worldNormal;
        float4 baseColor;
        float4 params;
    };

    struct NinjaUniforms {
        float4x4 viewProjection;
        float4 cameraPosition;
        float4 partOffset;
        float4 turn;
        float4 keyDir;
        float4 fillDir;
        float4 backDir;
        float4 topDir;
        float4 keyColor;
        float4 fillColor;
        float4 backColor;
        float4 rimColor;
        float4 rimWarm;
        float4 ambTop;
        float4 ambBottom;
    };

    vertex NinjaVOut ninjaMascotVertex(uint vid [[vertex_id]],
                                       device const NinjaVIn *verts [[buffer(0)]],
                                       constant NinjaUniforms &u [[buffer(1)]]) {
        NinjaVIn v = verts[vid];
        float3 local = v.position + u.partOffset.xyz;

        // Subtle whole-figure turn toward the cursor: yaw about the vertical
        // axis then pitch, pivoting around the neck so the body leans with it.
        float3 pivot = float3(0.0, 0.08, 0.0);
        float3 q = local - pivot;
        float yaw = u.turn.x;
        float pitch = u.turn.y;
        float cy = cos(yaw), sy = sin(yaw);
        float3 rotatedPos = float3(cy * q.x + sy * q.z, q.y, -sy * q.x + cy * q.z);
        float3 rotatedNormal = float3(cy * v.normal.x + sy * v.normal.z, v.normal.y, -sy * v.normal.x + cy * v.normal.z);
        float cp = cos(pitch), sp = sin(pitch);
        rotatedPos = float3(rotatedPos.x, cp * rotatedPos.y - sp * rotatedPos.z, sp * rotatedPos.y + cp * rotatedPos.z);
        rotatedNormal = float3(rotatedNormal.x, cp * rotatedNormal.y - sp * rotatedNormal.z, sp * rotatedNormal.y + cp * rotatedNormal.z);
        float3 wp = rotatedPos + pivot;

        NinjaVOut o;
        o.position = u.viewProjection * float4(wp, 1.0);
        o.worldPos = wp;
        o.worldNormal = rotatedNormal;
        o.baseColor = v.baseColor;
        o.params = v.params;
        return o;
    }

    fragment float4 ninjaMascotFragment(NinjaVOut in [[stage_in]],
                                        constant NinjaUniforms &u [[buffer(1)]]) {
        float3 N = normalize(in.worldNormal);
        float3 V = normalize(u.cameraPosition.xyz - in.worldPos);
        if (dot(N, V) < 0.0) { N = -N; }

        // Colours arrive already remapped to the Smart Scan violet/magenta
        // colourway by NinjaMascotPalette (see NinjaMascotModel.swift).
        float3 base = in.baseColor.rgb;
        float rough = clamp(in.baseColor.a, 0.045, 1.0);
        float metal = clamp(in.params.x, 0.0, 1.0);

        float3 col = base * mix(u.ambBottom.rgb, u.ambTop.rgb, N.y * 0.5 + 0.5);
        float ndv = max(dot(N, V), 1e-4);
        float a = rough * rough;
        float a2 = a * a;
        float sV = ndv + sqrt(a2 + (1.0 - a2) * ndv * ndv);

        float3 dirs[3] = { u.keyDir.xyz, u.fillDir.xyz, u.backDir.xyz };
        float3 cols[3] = { u.keyColor.rgb, u.fillColor.rgb, u.backColor.rgb };
        for (int i = 0; i < 3; ++i) {
            float3 L = dirs[i];
            float3 C = cols[i];
            float ndl = max(dot(N, L), 0.0);
            if (ndl <= 0.0) { continue; }
            col += base * (1.0 - metal) * C * ndl * 0.9;
            float3 H = normalize(L + V);
            float ndh = max(dot(N, H), 0.0);
            float vdh = max(dot(V, H), 0.0);
            float d = ndh * ndh * (a2 - 1.0) + 1.0;
            float D = a2 / (3.14159265 * d * d);
            float sL = ndl + sqrt(a2 + (1.0 - a2) * ndl * ndl);
            float3 F0 = mix(float3(0.04), base, metal);
            float3 F = F0 + (1.0 - F0) * pow(1.0 - vdh, 5.0);
            col += C * F * (D / (sL * sV)) * ndl * 0.65;
        }

        // Fresnel rim so the dark cloak separates from the purple canvas.
        float fres = 1.0 - ndv;
        col += u.rimColor.rgb * pow(fres, 3.0) * (0.55 + 0.9 * max(dot(N, u.keyDir.xyz), 0.0));
        col += u.rimWarm.rgb * pow(fres, 4.0) * max(dot(N, u.topDir.xyz), 0.0);

        float peak = max(col.r, max(col.g, col.b));
        col = col * (2.2 / (2.2 + peak)) * 1.15;
        col = clamp(col, 0.0, 1.0);
        float3 srgb = mix(col * 12.92, 1.055 * pow(col, float3(1.0 / 2.4)) - 0.055, step(float3(0.0031308), col));
        return float4(srgb, 1.0);
    }

    struct NinjaCompositeOut {
        float4 position [[position]];
    };

    vertex NinjaCompositeOut ninjaCompositeVertex(uint vid [[vertex_id]]) {
        float2 pos = float2(float((vid << 1) & 2), float(vid & 2));
        NinjaCompositeOut o;
        o.position = float4(pos.x * 2.0 - 1.0, 1.0 - pos.y * 2.0, 0.0, 1.0);
        return o;
    }

    fragment float4 ninjaCompositeFragment(NinjaCompositeOut in [[stage_in]],
                                           texture2d<float> sceneTex [[texture(0)]]) {
        uint2 px = uint2(in.position.xy);
        px = min(px, uint2(sceneTex.get_width() - 1, sceneTex.get_height() - 1));
        float4 c = sceneTex.read(px);
        return float4(c.rgb * c.a, c.a);
    }
    """
}

// MARK: - Smart Scan hero stage

/// Smart Scan hero artwork: the live 3D ninja mascot on a soft violet halo
/// with a contact shadow anchoring it to the page.
struct NinjaMascotStage: View {
    var animates: Bool = true

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            ZStack {
                // Soft halo behind the figure so the cloak separates from
                // the canvas without a hard card edge.
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(ninjaHex: 0xC084FC, alpha: 0.26),
                                Color(ninjaHex: 0x7C3AED, alpha: 0.10),
                                .clear
                            ],
                            center: .center,
                            startRadius: 0,
                            endRadius: width * 0.56
                        )
                    )
                    .frame(width: width * 1.06, height: width * 0.96)
                    .blur(radius: 16)
                    .position(x: width * 0.5, y: height * 0.47)

                // Contact shadow under the figure (feet sit at 95% height
                // with the renderer's 0.90 fit margin).
                Ellipse()
                    .fill(Color.black.opacity(0.34))
                    .frame(width: width * 0.44, height: height * 0.055)
                    .blur(radius: 13)
                    .position(x: width * 0.5, y: height * 0.952)

                NinjaMascotView(animates: animates)
                    .frame(width: width, height: height)
            }
            .frame(width: width, height: height)
        }
        .accessibilityHidden(true)
    }
}
