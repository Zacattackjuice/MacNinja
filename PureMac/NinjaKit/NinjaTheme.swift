import AppKit
import MetalKit
import QuartzCore
import SwiftUI
import simd

// MARK: - MacNinja design tokens
//
// This file is the MacNinja reskin's single source of truth for colour,
// type and metrics. It is intentionally self-contained: upstream PureMac
// has no equivalent file, so future upstream updates cannot conflict here.
// See docs/MACNINJA-RESKIN.md for the merge strategy.

extension NSColor {
    convenience init(ninjaHex hex: UInt32, alpha: CGFloat = 1) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255
        let g = CGFloat((hex >> 8) & 0xFF) / 255
        let b = CGFloat(hex & 0xFF) / 255
        self.init(red: r, green: g, blue: b, alpha: alpha)
    }
}

extension Color {
    /// Fixed colour from a hex value (used by MacNinja's dark-only palette).
    init(ninjaHex hex: UInt32, alpha: Double = 1) {
        self.init(nsColor: NSColor(ninjaHex: hex, alpha: CGFloat(alpha)))
    }

    /// Appearance-adaptive colour (light value / dark value).
    static func ninja(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil, dynamicProvider: { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }))
    }

    static func ninja(lightHex: UInt32, darkHex: UInt32) -> Color {
        ninja(light: NSColor(ninjaHex: lightHex), dark: NSColor(ninjaHex: darkHex))
    }
}

enum NinjaTheme {
    // Brand (v2, from the MacNinja concept art): deep violet canvas with a
    // magenta-pink primary (the Scan button / mascot) and a mint reserved
    // for the storage bar. Light appearance is the same identity on a pale
    // lilac canvas so System/Light/Dark all stay coherent.
    static let accent = Color.ninja(lightHex: 0xC026D3, darkHex: 0xE879F9)
    static let accentBright = Color.ninja(lightHex: 0xD946EF, darkHex: 0xF0ABFC)
    static let accentDeep = Color.ninja(lightHex: 0xA21CAF, darkHex: 0xC026D3)
    /// Primary CTA gradient for the round Scan button — deepened
    /// magenta/violet glass.
    static var ctaGradient: [Color] { ctaGradient(for: accent) }

    /// Palette-matched glass gradient for the round Scan button: a lighter
    /// top-left highlight, the page hue in the middle, and a deeper shade at
    /// the bottom-right. Derived from the active page's icon hue so the
    /// button always matches the section canvas.
    static func ctaGradient(for tint: Color) -> [Color] {
        [blend(tint, with: .white, amount: 0.20),
         tint,
         blend(tint, with: .black, amount: 0.38)]
    }

    /// Deeper companion shade for glows/shadows under a palette-tinted CTA.
    static func ctaDeep(for tint: Color) -> Color {
        blend(tint, with: .black, amount: 0.42)
    }

    private static func blend(_ color: Color, with other: NSColor, amount: CGFloat) -> Color {
        let base = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(ninjaHex: 0xB81CA8)
        let target = other.usingColorSpace(.sRGB) ?? other
        return Color(nsColor: NSColor(
            red: base.redComponent + (target.redComponent - base.redComponent) * amount,
            green: base.greenComponent + (target.greenComponent - base.greenComponent) * amount,
            blue: base.blueComponent + (target.blueComponent - base.blueComponent) * amount,
            alpha: 1
        ))
    }
    /// Storage-bar mint (kept distinct from the magenta primary, as in the concept).
    static let mint = Color.ninja(lightHex: 0x0D9488, darkHex: 0x2DD4BF)
    /// Lavender for unselected sidebar labels/icons on the violet canvas.
    static let lavender = Color.ninja(lightHex: 0x6D28D9, darkHex: 0xC4B5FD)
    /// Standard neutral grey for dropdown/pop-up indicators app-wide.
    static let controlGrey = Color(ninjaHex: 0x9CA3AF)
    /// Neutral tone for inactive sidebar glyphs — deliberately colourless
    /// (tinted white on dark, deep violet-grey on light) so only the
    /// selected menu item carries a hue.
    static let sidebarNeutral = Color.ninja(
        light: NSColor(ninjaHex: 0x4C3D7A, alpha: 0.85),
        dark: NSColor(ninjaHex: 0xFFFFFF, alpha: 0.86)
    )

    // Deeper purple canvas (v3): a rich, dimmed
    // backdrop — a saturated violet top melting into near-black indigo,
    // instead of the brighter lilac-violet of v2.
    static let canvasTop = Color.ninja(lightHex: 0xE9E2FF, darkHex: 0x421283)
    static let canvasMid = Color.ninja(lightHex: 0xF4F0FF, darkHex: 0x2B0B5E)
    static let canvasBottom = Color.ninja(lightHex: 0xFDFCFF, darkHex: 0x13062C)
    /// Complementary lighter-violet wash that drifts across the canvas
    /// during the animation (adds the "moving light" feel).
    static let canvasAurora = Color.ninja(
        light: NSColor(ninjaHex: 0x7C3AED, alpha: 0.07),
        dark: NSColor(ninjaHex: 0x7C3AED, alpha: 0.22)
    )

    static let surface = Color.ninja(
        light: NSColor(ninjaHex: 0xFFFFFF, alpha: 0.66),
        dark: NSColor(ninjaHex: 0xFFFFFF, alpha: 0.11)
    )
    static let surfaceStrong = Color.ninja(
        light: NSColor(ninjaHex: 0xFFFFFF, alpha: 0.88),
        dark: NSColor(ninjaHex: 0xFFFFFF, alpha: 0.20)
    )
    static let hairline = Color.ninja(
        light: NSColor(ninjaHex: 0x000000, alpha: 0.10),
        dark: NSColor(ninjaHex: 0xFFFFFF, alpha: 0.22)
    )
    /// Specular glass border gradient — bright top-leading rim catching
    /// light, softening into a delicate bottom-trailing edge.
    static var glassBorder: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .white.opacity(0.42), location: 0.0),
                .init(color: .white.opacity(0.16), location: 0.42),
                .init(color: .white.opacity(0.08), location: 0.78),
                .init(color: .white.opacity(0.22), location: 1.0)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
    /// Frosted input-field fill that lets the section gradient show through
    /// (replaces the system's opaque grey controlBackgroundColor).
    static let fieldSurface = Color(ninjaHex: 0xFFFFFF, alpha: 0.12)
    /// Translucent bar/footer/header surface for the main window (replaces
    /// `.bar` materials that painted opaque grey strips over the gradient).
    static let barSurface = Color(ninjaHex: 0xFFFFFF, alpha: 0.09)
    static let glow = Color.ninja(
        light: NSColor(ninjaHex: 0xD946EF, alpha: 0.14),
        dark: NSColor(ninjaHex: 0xD946EF, alpha: 0.28)
    )

    static let radiusCard: CGFloat = 16
    static let radiusTile: CGFloat = 22
    static let radiusPill: CGFloat = 999
    /// Generous window radius: the main window itself is clipped
    /// to this continuous corner (see NinjaWindowChrome + MainWindow).
    static let radiusWindow: CGFloat = 26
    static let sidebarWidth: CGFloat = 258
    static let spacingTight: CGFloat = 8
    static let spacing: CGFloat = 14
    static let spacingLoose: CGFloat = 22
}

enum NinjaFont {
    static let display = Font.system(size: 40, weight: .medium)
    static let title = Font.system(size: 28, weight: .semibold)
    static let headline = Font.system(size: 17, weight: .semibold)
    static let body = Font.system(size: 13, weight: .regular)
    static let callout = Font.system(size: 12, weight: .regular)
    static let caption = Font.system(size: 11, weight: .regular)
    static let monoNumber = Font.system(size: 12, weight: .medium).monospacedDigit()
}

/// The main-window canvas:
/// a deep navy/indigo `floor` with a subtle diagonal lift, five huge soft
/// blobs (pink, violet, orchid, indigo) slowly orbiting across it on wide
/// ellipses, and sparse white dust motes drifting downward. Metal draws the
/// mesh at quarter resolution, runs a strong separable Gaussian blur, then
/// composites a full-window frosted-glass layer (soft translucency, gentle
/// sidebar shade + vignette, barely-there monochromatic grain, dust motes).
/// Palettes cross-fade on the GPU per section. Motion is slow and ambient
/// (11–17 s orbits) and pauses to a static frame under Reduce Motion, when
/// interface motion is off, or while the app is inactive.
struct NinjaCanvas: View {
    var palette: NinjaPalette = .brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.interfaceMotionEnabled) private var motionEnabled

    private var animates: Bool { motionEnabled && !reduceMotion }
    private static let canUseMetal: Bool = {
        NSClassFromString("XCTestCase") == nil && NinjaMeshCanvas.makeDevice() != nil
    }()

    var body: some View {
        ZStack {
            // Opaque dark base under the Metal view. The reskin's text and
            // glass tiers are tuned for a dark canvas, so the window must
            // never fall back to a transparent/white background while the
            // Metal layer is paused (animations off, Reduce Motion, inactive
            // app) or between drawable recreations.
            LinearGradient(
                colors: [palette.floor, palette.mid.opacity(0.85), palette.floor],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if Self.canUseMetal {
                NinjaMeshCanvas(palette: palette, animates: animates)
            } else {
                fallbackCanvas
            }
        }
        .ignoresSafeArea()
    }

    /// Pure-SwiftUI approximation of the mesh + frosted veil, used by tests
    /// and machines without a Metal device.
    private var fallbackCanvas: some View {
        GeometryReader { geometry in
            let w = geometry.size.width
            let h = geometry.size.height
            let r = max(w, h)
            ZStack {
                LinearGradient(
                    colors: [palette.floor, Color(meshRGB: palette.baseLiftRGB)],
                    startPoint: .bottomLeading,
                    endPoint: .topTrailing
                )
                blob(Color(meshRGB: palette.orbVioletRGB), x: 0.56, y: 0.30, radius: r * 0.44, opacity: 0.68)
                blob(Color(meshRGB: palette.orbOrchidRGB), x: 0.78, y: 0.76, radius: r * 0.36, opacity: 0.48)
                blob(Color(meshRGB: palette.orbPinkRGB), x: 0.32, y: 0.42, radius: r * 0.30, opacity: 0.34)
                blob(Color(meshRGB: palette.orbIndigoRGB), x: 0.72, y: 0.54, radius: r * 0.34, opacity: 0.32)
                blob(Color(meshRGB: palette.orbVioletRGB), x: 0.36, y: 0.84, radius: r * 0.28, opacity: 0.34)
                // Faint frosted veil + left sidebar shade for legibility.
                Color.white.opacity(0.012)
                LinearGradient(
                    colors: [palette.floor.opacity(0.30), .clear],
                    startPoint: .leading,
                    endPoint: UnitPoint(x: 0.26, y: 0.5)
                )
            }
            .frame(width: w, height: h)
        }
        .animation(animates ? .easeInOut(duration: 0.8) : nil, value: palette)
    }

    private func blob(_ color: Color, x: CGFloat, y: CGFloat, radius: CGFloat, opacity: Double) -> some View {
        RadialGradient(
            colors: [color.opacity(opacity), color.opacity(opacity * 0.45), .clear],
            center: UnitPoint(x: x, y: y),
            startRadius: 0,
            endRadius: radius
        )
    }
}

private extension Color {
    init(meshRGB v: SIMD3<Float>) {
        self.init(.sRGB, red: Double(v.x), green: Double(v.y), blue: Double(v.z), opacity: 1)
    }
}

// MARK: - Metal mesh-gradient canvas with frosted-glass overlay

private struct CanvasUniforms {
    var floor: SIMD4<Float>
    var top: SIMD4<Float>
    var mid: SIMD4<Float>
    var bottom: SIMD4<Float>
    var washA: SIMD4<Float>
    var washB: SIMD4<Float>
    var washC: SIMD4<Float>
    /// x = time (s), y = drawable width (px), z = drawable height (px), w = backing scale
    var params: SIMD4<Float>
}

private struct BlurUniforms {
    /// xy = blur axis step in UV units.
    var direction: SIMD4<Float>
}

/// MTKView subclass that asks the coordinator for one static frame whenever
/// the view is (re)attached, resized or unhidden while paused. Without this a
/// canvas launched with interface motion off never received its first drawable
/// and stayed transparent, leaving the reskin's white text invisible.
final class NinjaCanvasView: MTKView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        redrawWhenPaused()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        redrawWhenPaused()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        redrawWhenPaused()
    }

    override func layout() {
        super.layout()
        redrawWhenPaused()
    }

    fileprivate func redrawWhenPaused() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isPaused else { return }
            self.draw()
        }
    }
}

private struct NinjaMeshCanvas: NSViewRepresentable {
    var palette: NinjaPalette
    var animates: Bool

    static func makeDevice() -> MTLDevice? {
        MTLCopyAllDevices().first ?? MTLCreateSystemDefaultDevice()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(palette: palette, animates: animates)
    }

    func makeNSView(context: Context) -> NinjaCanvasView {
        let view = NinjaCanvasView()
        view.device = Self.makeDevice()
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0.03, green: 0.01, blue: 0.08, alpha: 1.0)
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 30
        view.enableSetNeedsDisplay = false
        view.isPaused = !animates || !(NSApp?.isActive ?? true)
        view.delegate = context.coordinator
        context.coordinator.attach(to: view)
        return view
    }

    func updateNSView(_ view: NinjaCanvasView, context: Context) {
        context.coordinator.update(palette: palette, animates: animates, view: view)
    }

    static func dismantleNSView(_ nsView: NinjaCanvasView, coordinator: Coordinator) {
        coordinator.detach()
        nsView.delegate = nil
        nsView.isPaused = true
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        private var meshPipeline: MTLRenderPipelineState?
        private var blurPipeline: MTLRenderPipelineState?
        private var compositePipeline: MTLRenderPipelineState?
        private var commandQueue: MTLCommandQueue?
        private weak var mtkView: MTKView?

        private var meshTexture: MTLTexture?
        private var blurTextureA: MTLTexture?
        private var blurTextureB: MTLTexture?
        private var lowWidth = 0
        private var lowHeight = 0

        private var targetPalette: NinjaPalette
        private var curFloor: SIMD3<Float>
        private var curTop: SIMD3<Float>
        private var curMid: SIMD3<Float>
        private var curBottom: SIMD3<Float>
        private var curWashA: SIMD3<Float>
        private var curWashB: SIMD3<Float>
        private var curWashC: SIMD3<Float>

        private var animates: Bool
        private var appActive = true
        private var hasDrawnStaticFrame = false
        private var observers: [NSObjectProtocol] = []
        private var elapsedTime: Float = 0.0 // opens on the balanced top-right-bright composition
        private var lastTimestamp: CFTimeInterval = CACurrentMediaTime()

        init(palette: NinjaPalette, animates: Bool) {
            self.targetPalette = palette
            self.curFloor = palette.floorRGB
            self.curTop = palette.topRGB
            self.curMid = palette.midRGB
            self.curBottom = palette.bottomRGB
            self.curWashA = palette.washARGB
            self.curWashB = palette.washBRGB
            self.curWashC = palette.washCRGB
            self.animates = animates
        }

        deinit {
            observers.forEach(NotificationCenter.default.removeObserver)
        }

        func attach(to view: MTKView) {
            self.mtkView = view
            guard let device = view.device else { return }
            self.commandQueue = device.makeCommandQueue()
            buildPipelines(device: device, drawableFormat: view.colorPixelFormat)

            appActive = NSApp?.isActive ?? true
            let center = NotificationCenter.default
            observers.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                self?.setAppActive(false)
            })
            observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                self?.setAppActive(true)
            })

            view.isPaused = !(animates && appActive)
            if view.isPaused {
                hasDrawnStaticFrame = false
                (view as? NinjaCanvasView)?.redrawWhenPaused()
                DispatchQueue.main.async { [weak view] in
                    guard let view, view.isPaused else { return }
                    view.draw()
                }
            }
        }

        func detach() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers.removeAll()
            mtkView = nil
        }

        private func setAppActive(_ active: Bool) {
            guard active != appActive else { return }
            appActive = active
            lastTimestamp = CACurrentMediaTime()
            guard let view = mtkView else { return }
            view.isPaused = !(animates && appActive)
            if view.isPaused {
                // Draw one static frame so a paused/occluded canvas repaints
                // as soon as the app returns (or immediately when motion is
                // disabled).
                hasDrawnStaticFrame = false
                DispatchQueue.main.async { [weak view] in
                    guard let view, view.isPaused else { return }
                    view.draw()
                }
            }
            if !animates {
                (view as? NinjaCanvasView)?.redrawWhenPaused()
            }
        }

        func update(palette: NinjaPalette, animates: Bool, view: MTKView) {
            let paletteChanged = palette != targetPalette
            let animChanged = animates != self.animates
            self.targetPalette = palette
            self.animates = animates

            if !animates {
                if paletteChanged {
                    snapToTargetPalette()
                }
                view.isPaused = true
                if paletteChanged || animChanged || !hasDrawnStaticFrame {
                    view.draw()
                    if !hasDrawnStaticFrame {
                        (view as? NinjaCanvasView)?.redrawWhenPaused()
                    }
                }
            } else {
                if animChanged {
                    lastTimestamp = CACurrentMediaTime()
                    hasDrawnStaticFrame = false
                }
                view.isPaused = !appActive
                if appActive {
                    view.setNeedsDisplay(view.bounds)
                }
            }
        }

        private func snapToTargetPalette() {
            curFloor = targetPalette.floorRGB
            curTop = targetPalette.topRGB
            curMid = targetPalette.midRGB
            curBottom = targetPalette.bottomRGB
            curWashA = targetPalette.washARGB
            curWashB = targetPalette.washBRGB
            curWashC = targetPalette.washCRGB
        }

        private func buildPipelines(device: MTLDevice, drawableFormat: MTLPixelFormat) {
            do {
                let library = try device.makeLibrary(source: Self.shaderSource, options: nil)
                func pipeline(vertex: String, fragment: String, format: MTLPixelFormat) -> MTLRenderPipelineState? {
                    let descriptor = MTLRenderPipelineDescriptor()
                    descriptor.vertexFunction = library.makeFunction(name: vertex)
                    descriptor.fragmentFunction = library.makeFunction(name: fragment)
                    descriptor.colorAttachments[0].pixelFormat = format
                    return try? device.makeRenderPipelineState(descriptor: descriptor)
                }
                meshPipeline = pipeline(vertex: "canvasVertex", fragment: "meshFragment", format: .rgba16Float)
                blurPipeline = pipeline(vertex: "canvasVertex", fragment: "blurFragment", format: .rgba16Float)
                compositePipeline = pipeline(vertex: "canvasVertex", fragment: "frostedFragment", format: drawableFormat)
            } catch {
                NSLog("[NinjaCanvas] Shader compilation failed: \(error)")
                meshPipeline = nil
                blurPipeline = nil
                compositePipeline = nil
            }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            hasDrawnStaticFrame = false
            if view.isPaused {
                view.draw()
            }
        }

        private func ensureTextures(device: MTLDevice, width: Int, height: Int) -> Bool {
            let lowW = max(1, width / 4)
            let lowH = max(1, height / 4)
            if lowWidth == lowW, lowHeight == lowH,
               meshTexture != nil, blurTextureA != nil, blurTextureB != nil {
                return true
            }
            func makeTexture() -> MTLTexture? {
                let desc = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .rgba16Float, width: lowW, height: lowH, mipmapped: false
                )
                desc.usage = [.renderTarget, .shaderRead]
                desc.storageMode = .private
                return device.makeTexture(descriptor: desc)
            }
            guard let mesh = makeTexture(), let a = makeTexture(), let b = makeTexture() else { return false }
            meshTexture = mesh
            blurTextureA = a
            blurTextureB = b
            lowWidth = lowW
            lowHeight = lowH
            return true
        }

        func draw(in view: MTKView) {
            guard let meshPipeline, let blurPipeline, let compositePipeline,
                  let commandQueue, let device = view.device,
                  let drawable = view.currentDrawable,
                  let commandBuffer = commandQueue.makeCommandBuffer() else { return }

            let drawableSize = view.drawableSize
            let width = Int(max(1, drawableSize.width.rounded()))
            let height = Int(max(1, drawableSize.height.rounded()))
            guard ensureTextures(device: device, width: width, height: height),
                  let meshTex = meshTexture, let texA = blurTextureA, let texB = blurTextureB else { return }

            let now = CACurrentMediaTime()
            let dt = Float(min(max(now - lastTimestamp, 0.0), 0.1))
            lastTimestamp = now

            if animates {
                elapsedTime += dt
                let blend = 1.0 - exp(-dt * 4.5)
                let response = SIMD3<Float>(repeating: blend)
                curFloor = simd_mix(curFloor, targetPalette.floorRGB, response)
                curTop = simd_mix(curTop, targetPalette.topRGB, response)
                curMid = simd_mix(curMid, targetPalette.midRGB, response)
                curBottom = simd_mix(curBottom, targetPalette.bottomRGB, response)
                curWashA = simd_mix(curWashA, targetPalette.washARGB, response)
                curWashB = simd_mix(curWashB, targetPalette.washBRGB, response)
                curWashC = simd_mix(curWashC, targetPalette.washCRGB, response)
            }

            let scale = Float(view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0)
            var uniforms = CanvasUniforms(
                floor: SIMD4<Float>(curFloor, 1.0),
                top: SIMD4<Float>(curTop, 1.0),
                mid: SIMD4<Float>(curMid, 1.0),
                bottom: SIMD4<Float>(curBottom, 1.0),
                washA: SIMD4<Float>(curWashA, 1.0),
                washB: SIMD4<Float>(curWashB, 1.0),
                washC: SIMD4<Float>(curWashC, 1.0),
                params: SIMD4<Float>(elapsedTime, Float(max(width, 1)), Float(max(height, 1)), max(scale, 1.0))
            )

            func encodePass(_ texture: MTLTexture, _ body: (MTLRenderCommandEncoder) -> Void) {
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = texture
                pass.colorAttachments[0].loadAction = .dontCare
                pass.colorAttachments[0].storeAction = .store
                guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
                encoder.setViewport(MTLViewport(originX: 0, originY: 0,
                                                width: Double(texture.width), height: Double(texture.height),
                                                znear: 0, zfar: 1))
                body(encoder)
                encoder.endEncoding()
            }

            // 1. Mesh gradient blobs → quarter-resolution HDR texture.
            encodePass(meshTex) { encoder in
                encoder.setRenderPipelineState(meshPipeline)
                encoder.setFragmentBytes(&uniforms, length: MemoryLayout<CanvasUniforms>.stride, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }

            // 2–3. Strong separable Gaussian blur: horizontal, then vertical.
            var blurH = BlurUniforms(direction: SIMD4<Float>(1.0 / Float(lowWidth), 0, 0, 0))
            var blurV = BlurUniforms(direction: SIMD4<Float>(0, 1.0 / Float(lowHeight), 0, 0))
            encodePass(texA) { encoder in
                encoder.setRenderPipelineState(blurPipeline)
                encoder.setFragmentBytes(&blurH, length: MemoryLayout<BlurUniforms>.stride, index: 0)
                encoder.setFragmentTexture(meshTex, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            encodePass(texB) { encoder in
                encoder.setRenderPipelineState(blurPipeline)
                encoder.setFragmentBytes(&blurV, length: MemoryLayout<BlurUniforms>.stride, index: 0)
                encoder.setFragmentTexture(texA, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }

            // 4. Frosted-glass composite straight into the MTKView drawable.
            let compositePass = MTLRenderPassDescriptor()
            compositePass.colorAttachments[0].texture = drawable.texture
            compositePass.colorAttachments[0].loadAction = .dontCare
            compositePass.colorAttachments[0].storeAction = .store
            if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: compositePass) {
                encoder.setViewport(MTLViewport(originX: 0, originY: 0,
                                                width: Double(width), height: Double(height),
                                                znear: 0, zfar: 1))
                encoder.setRenderPipelineState(compositePipeline)
                encoder.setFragmentBytes(&uniforms, length: MemoryLayout<CanvasUniforms>.stride, index: 0)
                encoder.setFragmentTexture(texB, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                encoder.endEncoding()
            }
            commandBuffer.present(drawable)
            commandBuffer.commit()
            if !animates {
                hasDrawnStaticFrame = true
            }
        }

        private static let shaderSource = """
        #include <metal_stdlib>
        using namespace metal;

        struct CanvasUniforms {
            float4 floor;
            float4 top;
            float4 mid;
            float4 bottom;
            float4 washA;
            float4 washB;
            float4 washC;
            float4 params; // x = time (s), y = width px, z = height px, w = scale
        };

        struct BlurUniforms {
            float4 direction; // xy = blur axis step in UV units
        };

        struct CanvasVertexOut {
            float4 position [[position]];
            float2 uv;
        };

        vertex CanvasVertexOut canvasVertex(uint vid [[vertex_id]]) {
            // Single oversized triangle covering NDC [-1, 1] with uv in [0, 1]
            // (top-left origin).
            float2 pos[3] = {
                float2(-1.0, -1.0),
                float2( 3.0, -1.0),
                float2(-1.0,  3.0)
            };
            CanvasVertexOut out;
            out.position = float4(pos[vid], 0.0, 1.0);
            float2 p = pos[vid] * 0.5 + 0.5;
            out.uv = float2(p.x, 1.0 - p.y);
            return out;
        }

        static inline float canvasHash(float2 p) {
            p = fract(p * float2(123.34, 456.21));
            p += dot(p, p + 45.32);
            return fract(p.x * p.y);
        }

        static inline float canvasWrap(float v, float m) {
            float r = fmod(v, m);
            return r < 0.0 ? r + m : r;
        }

        // Adds one huge soft gaussian blob whose centre orbits the canvas on a
        // wide ellipse (radii in canvas-height units).
        static inline float3 addOrb(float3 col, float2 p, float cxf, float cy,
                                    float rx, float ry, float omega, float phase,
                                    float t, float aspect, float radius, float strength,
                                    float3 orbColor) {
            float a = omega * t + phase;
            float2 c = float2(cxf * aspect + rx * cos(a), cy + ry * sin(a));
            float2 d = p - c;
            float w = clamp(exp(-dot(d, d) / (radius * radius)) * strength, 0.0, 0.93);
            return mix(col, orbColor, w);
        }

        // Pass 1 — Mesh: deep indigo floor + five huge soft
        // blobs orbiting on wide ellipses (~11–17 s periods) so bright pink /
        // violet regions sweep across the canvas while corners fall back to
        // the dark floor.
        fragment float4 meshFragment(CanvasVertexOut in [[stage_in]],
                                     constant CanvasUniforms& u [[buffer(0)]]) {
            float2 uv = in.uv;
            float t = u.params.x;
            float aspect = u.params.y / max(u.params.z, 1.0);

            // Deep floor with a gentle diagonal lift toward the top-right.
            float g = clamp((1.0 - uv.y) * 0.72 + uv.x * 0.36 - 0.10, 0.0, 1.0);
            float3 col = mix(u.floor.rgb, u.top.rgb * 0.42, pow(g, 1.25) * 0.85);

            float2 p = float2(uv.x * aspect, uv.y);
            // Saturated orb hues: violet is almost pure washB (keeps green low
            // indigo→orchid ramp); pink/orchid lean toward
            // washA for the magenta highlights around the hero.
            float3 cViolet = mix(u.washB.rgb, u.washA.rgb, 0.04);
            float3 cPink = mix(u.washA.rgb, u.washB.rgb, 0.32);
            float3 cOrchid = mix(u.washA.rgb, u.washB.rgb, 0.50);
            float3 cIndigo = u.washC.rgb;

            // 1. Main violet orbiter: top-right at t≈1 → sweeps across the top
            //    band right→left, then down the left side.
            col = addOrb(col, p, 0.50, 0.50, 0.62, 0.42, -0.40, -0.24, t, aspect, 0.48, 0.66, cViolet);
            // 2. Orchid runner along the bottom band, left→right.
            col = addOrb(col, p, 0.52, 0.58, 0.50, 0.34, -0.36,  3.00, t, aspect, 0.40, 0.46, cOrchid);
            // 3. Hot-pink accent around the hero area (left-centre).
            col = addOrb(col, p, 0.36, 0.40, 0.16, 0.16,  0.55,  0.80, t, aspect, 0.34, 0.28, cPink);
            // 4. Cool indigo accent drifting on the right.
            col = addOrb(col, p, 0.66, 0.52, 0.26, 0.30,  0.43,  2.20, t, aspect, 0.38, 0.30, cIndigo);
            // 5. Extra violet bloom hugging the upper-left / top edge.
            col = addOrb(col, p, 0.42, 0.30, 0.30, 0.14,  0.47,  4.00, t, aspect, 0.30, 0.34, cViolet);
            return float4(clamp(col, 0.0, 1.0), 1.0);
        }

        // Pass 2/3 — separable 17-tap Gaussian blur (sigma 4 texels at quarter
        // resolution): the strong backdrop softness of the frosted layer.
        fragment float4 blurFragment(CanvasVertexOut in [[stage_in]],
                                     constant BlurUniforms& b [[buffer(0)]],
                                     texture2d<float> source [[texture(0)]]) {
            constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
            float3 acc = float3(0.0);
            float total = 0.0;
            for (int i = -8; i <= 8; ++i) {
                float fi = float(i);
                float w = exp(-(fi * fi) / 32.0);
                acc += source.sample(s, in.uv + b.direction.xy * fi).rgb * w;
                total += w;
            }
            return float4(acc / total, 1.0);
        }

        // Pass 4 — full-window frosted-glass overlay + drifting dust motes.
        fragment float4 frostedFragment(CanvasVertexOut in [[stage_in]],
                                        constant CanvasUniforms& u [[buffer(0)]],
                                        texture2d<float> blurred [[texture(0)]]) {
            constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
            float2 uv = in.uv;
            float t = u.params.x;
            float aspect = u.params.y / max(u.params.z, 1.0);
            float3 col = blurred.sample(s, uv).rgb;
            float2 px = in.position.xy;

            // Soft frosted translucency: the faintest desaturation and a pale
            // veil, kept low so the indigo floor stays deep and saturated.
            float luma = dot(col, float3(0.2126, 0.7152, 0.0722));
            col = mix(float3(luma), col, 0.985);
            float3 veil = mix(float3(0.86, 0.84, 0.98), u.top.rgb, 0.55);
            col = mix(col, veil, 0.008);

            // Gentle left sidebar shade + soft optical vignette, mixing toward
            // the deep floor colour instead of grey.
            float sidebar = smoothstep(0.30, 0.0, uv.x);
            float2 c = (uv - float2(0.55, 0.48)) * float2(1.05, 1.0);
            float vig = smoothstep(0.50, 1.15, length(c));
            float shade = clamp(sidebar * 0.24 + vig * 0.22, 0.0, 0.48);
            col = mix(col, u.floor.rgb * 0.72, shade);

            // Barely-there monochromatic film grain: far below the reference's
            // visible noise floor, only enough to dither 8-bit gradients.
            float n1 = canvasHash(floor(px));
            float n2 = canvasHash(floor(px * 0.5) + 17.0);
            col += ((n1 * 0.65 + n2 * 0.35) - 0.5) * 0.010;

            // Floating dust motes: sparse white-
            // lavender bokeh specks drifting mostly downward with slow sideways
            // drift and a gentle twinkle, fading toward the bottom and edges.
            float2 pp = float2(uv.x * aspect, uv.y);
            for (int i = 0; i < 12; ++i) {
                float fi = float(i);
                float h1 = canvasHash(float2(fi * 7.31 + 1.7, 3.9));
                float h2 = canvasHash(float2(fi * 3.17 + 11.3, 9.2));
                float h3 = canvasHash(float2(fi * 5.71 + 4.4, 1.1));
                float h4 = canvasHash(float2(fi * 9.13 + 2.8, 6.6));
                float h5 = canvasHash(float2(fi * 2.53 + 8.0, 5.3));
                float h6 = canvasHash(float2(fi * 4.19 + 3.3, 12.7));
                float speedY = 0.028 + 0.075 * h1;
                float speedX = (h2 - 0.5) * 0.090;
                float spanX = aspect + 0.4;
                float mx = canvasWrap(h3 * spanX + speedX * t, spanX) - 0.2;
                float my = canvasWrap(h4 * 1.4 + speedY * t, 1.4) - 0.2;
                float rad = 0.0020 + 0.0058 * h5 * h5;
                float2 d = pp - float2(mx, my);
                float r2 = rad * rad;
                float d2 = dot(d, d);
                if (d2 < r2 * 30.0) {
                    float tw = 0.55 + 0.45 * sin(t * (0.45 + 0.8 * h6) + h6 * 6.2831);
                    float core = exp(-d2 / r2);
                    float halo = exp(-d2 / (r2 * 6.5)) * 0.26;
                    float band = smoothstep(0.02, 0.16, my) * (1.0 - 0.55 * smoothstep(0.70, 1.02, my));
                    float bright = (0.34 + 0.38 * h1) * tw * band;
                    col += float3(0.93, 0.90, 1.0) * (core + halo) * bright;
                }
            }
            return float4(clamp(col, 0.0, 1.0), 1.0);
        }
        """
    }
}

// MARK: - Frosted Glassmorphism System

/// Within-window backdrop blur backed by AppKit's `NSVisualEffectView` so
/// MacNinja's moving aurora gradient genuinely blurs and refracts behind cards,
/// pills, tab bars, and buttons.
struct NinjaBackdropBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .withinWindow
        view.state = .active
        view.isEmphasized = false
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        if view.material != material {
            view.material = material
        }
        if view.blendingMode != .withinWindow {
            view.blendingMode = .withinWindow
        }
        if view.state != .active {
            view.state = .active
        }
    }
}

/// Visual intensity tiers for MacNinja's frosted glassmorphism surfaces.
enum NinjaGlassTier {
    /// Standard content card (Overview, Performance charts, Protection, Settings).
    case card
    /// Higher-luminosity elevated glass (hover cards, active pills, highlighted panels).
    case elevated
    /// Compact capsule / badge / tab-bar track.
    case pill
    /// Translucent footer / header bar strip.
    case bar
    /// Input field / search box.
    case field

    var blurOpacity: Double {
        switch self {
        case .card: return 0.56
        case .elevated: return 0.66
        case .pill: return 0.50
        case .bar: return 0.64
        case .field: return 0.48
        }
    }

    var topTintOpacity: Double {
        switch self {
        case .card: return 0.16
        case .elevated: return 0.24
        case .pill: return 0.15
        case .bar: return 0.12
        case .field: return 0.14
        }
    }

    var bottomTintOpacity: Double {
        switch self {
        case .card: return 0.06
        case .elevated: return 0.10
        case .pill: return 0.06
        case .bar: return 0.05
        case .field: return 0.06
        }
    }

    var borderHighlightOpacity: Double {
        switch self {
        case .card: return 0.38
        case .elevated: return 0.52
        case .pill: return 0.36
        case .bar: return 0.24
        case .field: return 0.30
        }
    }

    var shadowOpacity: Double {
        switch self {
        case .card: return 0.26
        case .elevated: return 0.34
        case .pill: return 0.20
        case .bar: return 0.22
        case .field: return 0.14
        }
    }

    var shadowRadius: CGFloat {
        switch self {
        case .card: return 20
        case .elevated: return 24
        case .pill: return 12
        case .bar: return 14
        case .field: return 8
        }
    }
}

/// Layered frosted glass background: within-window AppKit blur + diagonal
/// luminous sheen + optional color tint + top-edge inner specular highlight +
/// directional glass rim border + diffused elevation shadow.
struct NinjaGlassSurface<S: InsettableShape>: View {
    let shape: S
    var tier: NinjaGlassTier = .card
    var tint: Color? = nil

    var body: some View {
        ZStack {
            NinjaBackdropBlur(material: .hudWindow)
                .opacity(tier.blurOpacity)
            LinearGradient(
                colors: [
                    .white.opacity(tier.topTintOpacity),
                    .white.opacity(tier.bottomTintOpacity)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if let tint {
                LinearGradient(
                    colors: [tint.opacity(0.24), tint.opacity(0.06)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            // Delicate top specular wash mimicking light refracting at the glass edge.
            LinearGradient(
                stops: [
                    .init(color: .white.opacity(tier == .elevated ? 0.22 : 0.14), location: 0.0),
                    .init(color: .clear, location: 0.26)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    stops: [
                        .init(color: (tint ?? .white).opacity(tier.borderHighlightOpacity), location: 0.0),
                        .init(color: .white.opacity(tier.borderHighlightOpacity * 0.42), location: 0.45),
                        .init(color: .white.opacity(0.08), location: 0.78),
                        .init(color: .white.opacity(tier.borderHighlightOpacity * 0.50), location: 1.0)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1
            )
        )
        .shadow(color: .black.opacity(tier.shadowOpacity), radius: tier.shadowRadius, y: tier == .elevated ? 9 : 6)
    }
}

extension View {
    /// Applies MacNinja's layered frosted glassmorphism background to any shape.
    func ninjaGlass<S: InsettableShape>(
        in shape: S,
        tier: NinjaGlassTier = .card,
        tint: Color? = nil
    ) -> some View {
        self.background(NinjaGlassSurface(shape: shape, tier: tier, tint: tint))
    }

    /// Applies MacNinja's layered frosted glassmorphism background with a
    /// continuous rounded rectangle.
    func ninjaGlass(
        cornerRadius: CGFloat = NinjaTheme.radiusCard,
        tier: NinjaGlassTier = .card,
        tint: Color? = nil
    ) -> some View {
        ninjaGlass(
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            tier: tier,
            tint: tint
        )
    }

    /// Frosted MacNinja card surface (used by dashboard/settings content).
    func ninjaCard(padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .ninjaGlass(cornerRadius: NinjaTheme.radiusCard, tier: .card)
    }
}
