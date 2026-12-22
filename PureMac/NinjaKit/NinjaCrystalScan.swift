import SwiftUI
import MetalKit
import simd
import QuartzCore

// MARK: - Crystalized ball scanning screen (MacNinja)
//
// Native Metal translation of the React Bits "CrystalizedBall" orbit
// variant (plasma preset): a braided, crackling electric rim of strands
// around a translucent crystal sphere, slow travelling flares, a soft
// outer halo, pooled haze inside the glass, random inner arcs/sparks and
// ~15k dust particles orbiting inside the ball (with depth, twinkle,
// sway and reveal-from-the-bottom intro). The source is compiled at
// runtime with the system Metal compiler, so the app stays dependency
// free and self-contained in NinjaKit.

struct NinjaCrystalScanningView: View {
    /// Nil renders the global Smart Scan crystal screen; a category renders
    /// the same crystal orb tinted with that category page's palette for a
    /// Developer Cleanup scan.
    var category: CleaningCategory? = nil
    @EnvironmentObject private var appState: AppState
    @Environment(\.interfaceMotionEnabled) private var motionEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var animates: Bool { motionEnabled && !reduceMotion }
    private var palette: NinjaPalette { category?.ninjaPalette ?? .brand }
    private var scanBarTint: Color { Color(ninjaHex: palette.iconHex) }
    private var title: LocalizedStringKey {
        guard let category else { return "Smart Scan" }
        return LocalizedStringKey(category.rawValue)
    }

    private var categoryScanningText: String {
        guard let category else { return "" }
        return String(format: String(localized: "Scanning %@…"), category.rawValue)
    }

    var body: some View {
        GeometryReader { proxy in
            let orbHeight = min(330, max(230, proxy.size.height * 0.48))
            let orbWidth = min(500, max(300, proxy.size.width * 0.78))
            VStack(spacing: 8) {
                Spacer(minLength: 0)

                NinjaCrystalOrb(animates: animates, paletteHex: palette.washAHex)
                    .frame(width: orbWidth, height: orbHeight)
                    .accessibilityHidden(true)

                VStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)

                    if category == nil {
                        HStack(spacing: 8) {
                            Text(LocalizedStringKey(appState.currentScanCategory.isEmpty ? "Preparing scan" : appState.currentScanCategory))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .lineLimit(1)
                            Text(appState.scanProgress, format: .percent.precision(.fractionLength(0)))
                                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.92))
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(Text("Scanning your Mac"))

                        NinjaGlowScanBar(
                            progress: min(max(appState.scanProgress, 0), 1),
                            tint: scanBarTint,
                            width: 300,
                            height: 5
                        )
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("Scanning your Mac"))

                        Text("Scanning \(appState.scanCategories.count) areas for files you can remove")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.58))
                    } else {
                        Text(verbatim: categoryScanningText)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                            .accessibilityLabel(Text(verbatim: categoryScanningText))

                        // Single-category scans do not report a per-file
                        // fraction, so show the page-coloured glowing bar as
                        // an indeterminate progress indicator.
                        NinjaGlowScanBar(
                            progress: nil,
                            tint: scanBarTint,
                            width: 300,
                            height: 5
                        )
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: categoryScanningText))
                    }

                    Button("Stop scan") { appState.cancelScan() }
                        .buttonStyle(.ninjaSecondary)
                        .accessibilityIdentifier(category == nil ? "smartScan.stop" : "category.stopScan")
                        .help("Stopping keeps the results found so far.")
                        .padding(.top, 4)
                }

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - SwiftUI / AppKit wrapper

private final class TransparentMTKView: MTKView {
    override var isOpaque: Bool { false }
}

struct NinjaCrystalOrb: NSViewRepresentable {
    var animates: Bool = true
    /// Plasma colour that drives the rim, haze and dust-particle tones.
    var paletteHex: UInt32 = 0xF25BD0

    func makeCoordinator() -> Coordinator {
        Coordinator(animates: animates, paletteHex: paletteHex)
    }

    func makeNSView(context: Context) -> MTKView {
        let device = Coordinator.metalDevice()
        let view = TransparentMTKView(frame: .zero, device: device)
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.wantsLayer = true
        view.layer?.isOpaque = false
        view.framebufferOnly = true
        view.enableSetNeedsDisplay = false
        view.preferredFramesPerSecond = 60
        view.isPaused = false
        context.coordinator.attach(to: view)
        return view
    }

    func updateNSView(_ view: MTKView, context: Context) {
        context.coordinator.setAnimating(animates)
        context.coordinator.setPalette(paletteHex)
    }

    final class Coordinator {
        let renderer: CrystalOrbRenderer?
        private var animates: Bool
        private var paletteHex: UInt32

        init(animates: Bool, paletteHex: UInt32) {
            self.animates = animates
            self.paletteHex = paletteHex
            if let device = Self.metalDevice() {
                self.renderer = CrystalOrbRenderer(device: device, paletteHex: paletteHex)
            } else {
                self.renderer = nil
                NSLog("[NinjaCrystalOrb] No Metal device available")
            }
            self.renderer?.animates = animates
        }

        static func metalDevice() -> MTLDevice? {
            MTLCopyAllDevices().first ?? MTLCreateSystemDefaultDevice()
        }

        func attach(to view: MTKView) {
            view.delegate = renderer
            renderer?.animates = animates
            view.isPaused = false
        }

        func setAnimating(_ on: Bool) {
            guard on != animates else { return }
            animates = on
            renderer?.animates = on
            renderer?.resetClock()
        }

        func setPalette(_ hex: UInt32) {
            guard hex != paletteHex else { return }
            paletteHex = hex
            renderer?.setPalette(hex: hex)
        }
    }
}

// MARK: - Metal renderer

private struct FieldParams {
    var center: SIMD2<Float>
    var radius: Float
    var dpr: Float
    var line: Float
    var time: Float
    var frame: UInt32
    var bins: Float
    var strands: Float
    var crackle: Float
    var flares: Float
    var glow: Float
    var haze: Float
    var fill: Float
    var presence: Float
    var unfold: Float
    var bloom: Float
    var inside: Float
    var encode: Float
    var rim: SIMD3<Float>
    var rimHot: SIMD3<Float>
    var rimMid: SIMD3<Float>
    var rimDeep: SIMD3<Float>
    var spark: SIMD3<Float>
    var sparkGlow: SIMD3<Float>
    var hazeColor: SIMD3<Float>
    var edgeColor: SIMD3<Float>
    var heat: SIMD4<Float>
}

private struct DustParticle {
    var home: SIMD4<Float>
    var seed: SIMD4<Float>
}

private struct DustParams {
    var center: SIMD2<Float>
    var turn: SIMD2<Float>
    var viewport: SIMD2<Float>
    var radius: Float
    var scale: Float
    var depth: Float
    var twinkle: Float
    var pointScale: Float
    var reveal: Float
    var dustTime: Float
    var motion: Float
    var fill: Float
    var pad0: Float
    var rimTone: SIMD3<Float>
}

private struct CrystalArc {
    var start: Double
    var span: Double
    var curl: Double
    var life: Double
    var duration: Double
    var drift: Double
    var strength: Double
}

private struct SeededRandom {
    var state: UInt32

    mutating func next() -> Double {
        state = state &+ 0x6d2b79f5
        var t = state
        t = (t ^ (t >> 15)) &* (t | 1)
        t ^= t &+ (t ^ (t >> 7)) &* (t | 61)
        return Double(t ^ (t >> 14)) / 4294967296.0
    }
}

private func crystalClamp(_ v: Double, _ low: Double, _ high: Double) -> Double {
    min(max(v, low), high)
}

private func crystalSmooth(_ edge0: Double, _ edge1: Double, _ value: Double) -> Double {
    let t = crystalClamp((value - edge0) / (edge1 - edge0), 0, 1)
    return t * t * (3 - 2 * t)
}

private func crystalEaseOut(_ t: Double) -> Double {
    1 - pow(1 - t, 3)
}

// MARK: Colour palette (OKLab-derived from a single plasma colour)

private typealias CrystalRGB = SIMD3<Double>

private func crystalToLinear(_ c: Double) -> Double {
    c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
}

private func crystalToGamma(_ c: Double) -> Double {
    c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055
}

private func crystalToOklab(_ rgb: CrystalRGB) -> CrystalRGB {
    let r = crystalToLinear(rgb.x)
    let g = crystalToLinear(rgb.y)
    let b = crystalToLinear(rgb.z)
    let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    return CrystalRGB(
        0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
        1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
        0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s
    )
}

private func crystalFromOklab(_ lab: CrystalRGB) -> CrystalRGB {
    let l = pow(lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z, 3)
    let m = pow(lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z, 3)
    let s = pow(lab.x - 0.0894841775 * lab.y - 1.291485548 * lab.z, 3)
    let r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
    let g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
    let b = -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s
    return CrystalRGB(
        crystalClamp(crystalToGamma(crystalClamp(r, 0, 1)), 0, 1),
        crystalClamp(crystalToGamma(crystalClamp(g, 0, 1)), 0, 1),
        crystalClamp(crystalToGamma(crystalClamp(b, 0, 1)), 0, 1)
    )
}

private func crystalMix(_ a: CrystalRGB, _ b: CrystalRGB, _ t: Double) -> CrystalRGB {
    a + (b - a) * t
}

private func crystalBlend(_ a: CrystalRGB, _ b: CrystalRGB, _ t: Double) -> CrystalRGB {
    crystalFromOklab(crystalMix(crystalToOklab(a), crystalToOklab(b), t))
}

private func crystalShift(_ rgb: CrystalRGB, hue: Double, lightness: Double, chroma: Double) -> CrystalRGB {
    let lab = crystalToOklab(rgb)
    let c = hypot(lab.y, lab.z) * chroma
    let h = atan2(lab.z, lab.y) + hue * .pi / 180
    return crystalFromOklab(CrystalRGB(
        crystalClamp(lab.x + lightness, 0, 1),
        c * cos(h),
        c * sin(h)
    ))
}

private struct CrystalPalette {
    let rim: SIMD3<Float>
    let rimHot: SIMD3<Float>
    let rimMid: SIMD3<Float>
    let rimDeep: SIMD3<Float>
    let spark: SIMD3<Float>
    let sparkGlow: SIMD3<Float>
    let haze: SIMD3<Float>
    let edge: SIMD3<Float>
    let tones: [SIMD3<Float>]

    static func plasma(hex: UInt32 = 0xF25BD0) -> CrystalPalette {
        let color = CrystalRGB(
            Double((hex >> 16) & 0xFF) / 255,
            Double((hex >> 8) & 0xFF) / 255,
            Double(hex & 0xFF) / 255
        )
        let white = CrystalRGB(repeating: 1)
        let black = CrystalRGB(repeating: 0)
        let rawTones: [CrystalRGB] = [
            crystalShift(color, hue: 0, lightness: -0.06, chroma: 1),
            crystalShift(color, hue: 16, lightness: -0.02, chroma: 1),
            crystalShift(color, hue: -16, lightness: -0.12, chroma: 1.05),
            crystalShift(crystalBlend(color, white, 0.25), hue: 0, lightness: 0.04, chroma: 1),
            crystalBlend(color, white, 0.7)
        ]
        return CrystalPalette(
            rim: SIMD3<Float>(color),
            rimHot: SIMD3<Float>(crystalMix(color, white, 0.72)),
            rimMid: SIMD3<Float>(crystalMix(color, black, 0.15)),
            rimDeep: SIMD3<Float>(crystalMix(color, black, 0.45)),
            spark: SIMD3<Float>(crystalMix(color, white, 0.45)),
            sparkGlow: SIMD3<Float>(crystalShift(color, hue: 0, lightness: -0.15, chroma: 1)),
            haze: SIMD3<Float>(crystalMix(color, black, 0.6)),
            edge: SIMD3<Float>(crystalShift(color, hue: 0, lightness: -0.3, chroma: 0.9)),
            tones: rawTones.map { SIMD3<Float>($0) }
        )
    }
}

// MARK: Strand + dust data builders (ported from CrystalizedBall)

private struct CrystalStrandData {
    var harmonics = [SIMD4<Float>](repeating: .zero, count: 8)
    var rates = [SIMD4<Float>](repeating: .zero, count: 8)
    var phases = [SIMD4<Float>](repeating: .zero, count: 8)
    var flareHarmonics = [SIMD4<Float>](repeating: .zero, count: 8)
    var flareRates = [SIMD4<Float>](repeating: .zero, count: 8)
    var flarePhases = [SIMD4<Float>](repeating: .zero, count: 8)

    static func build() -> CrystalStrandData {
        var rng = SeededRandom(state: 99)
        let bands: [(Double, Double, Double, Double)] = [
            (6, 12, 0.6, 1.6),
            (18, 34, 1.5, 3.5),
            (40, 70, 3, 7),
            (80, 130, 6, 12)
        ]
        var data = CrystalStrandData()
        for s in 0..<8 {
            var h: [Float] = []
            var r: [Float] = []
            var p: [Float] = []
            for band in bands {
                h.append(Float((band.0 + rng.next() * (band.1 - band.0)).rounded()))
                r.append(Float((band.2 + rng.next() * (band.3 - band.2)) * (rng.next() < 0.5 ? -1 : 1)))
                p.append(Float(rng.next() * .pi * 2))
            }
            data.harmonics[s] = SIMD4<Float>(h[0], h[1], h[2], h[3])
            data.rates[s] = SIMD4<Float>(r[0], r[1], r[2], r[3])
            data.phases[s] = SIMD4<Float>(p[0], p[1], p[2], p[3])

            var fh: [Float] = []
            var fr: [Float] = []
            var fp: [Float] = []
            for _ in 0..<3 {
                fh.append(Float(4 + Int(rng.next() * 6)))
                fr.append(Float((0.4 + rng.next() * 0.8) * (rng.next() < 0.5 ? -1 : 1)))
                fp.append(Float(rng.next() * .pi * 2))
            }
            let lead = (s == 0)
            fh.append(Float(lead ? 0.75 : 0.95 + rng.next() * 0.3))
            fr.append(Float(lead ? 1.15 : 0.8 + rng.next() * 0.2))
            fp.append(Float(lead ? 1 : 0.7 + rng.next() * 0.25))
            data.flareHarmonics[s] = SIMD4<Float>(fh[0], fh[1], fh[2], fh[3])
            data.flareRates[s] = SIMD4<Float>(fr[0], fr[1], fr[2], fr[3])
            data.flarePhases[s] = SIMD4<Float>(fp[0], fp[1], fp[2], fp[3])
        }
        return data
    }
}

private func buildCrystalDust(count: Int) -> [DustParticle] {
    var rng = SeededRandom(state: 1337)
    var particles: [DustParticle] = []
    particles.reserveCapacity(count)
    var guardCount = 0
    while particles.count < count && guardCount < count * 80 {
        guardCount += 1
        let x: Double
        let y: Double
        let tone: Int
        if rng.next() < 0.28 {
            let angle = rng.next() * .pi * 2
            let radius = 0.87 + sqrt(rng.next()) * 0.105
            x = cos(angle) * radius
            y = sin(angle) * radius
            if rng.next() > crystalSmooth(-0.6, 0.3, -y) { continue }
            let q = rng.next()
            tone = q < 0.5 ? 3 : (q < 0.8 ? 2 : 1)
        } else {
            let cx = rng.next() * 2 - 1
            let cy = rng.next() * 2 - 1
            let radius = hypot(cx, cy)
            if radius > 0.975 { continue }
            let bowl = pow(crystalSmooth(-0.25, 0.85, -cy), 1.3)
            let band = crystalSmooth(0.66, 0.96, radius) * crystalSmooth(-0.7, 0.3, -cy)
            let weight = max(bowl, band * 0.9)
            if rng.next() > 0.012 + 0.988 * weight { continue }
            if weight < 0.12 {
                tone = 4
            } else {
                let q = rng.next()
                tone = q < 0.32 ? 0 : (q < 0.52 ? 1 : (q < 0.8 ? 2 : 3))
            }
            x = cx
            y = cy
        }
        let chord = sqrt(max(0, 0.95 - x * x - y * y))
        let z = (rng.next() * 2 - 1) * chord
        let seedX: Double
        if tone == 4 {
            seedX = 1.8
        } else {
            seedX = rng.next() < 0.22 ? 2.1 : 1.3
        }
        let seedY = rng.next()
        let seedZ = 2.5 + rng.next() * 3.5
        let seedW = 0.16 + rng.next() * 0.26
        particles.append(DustParticle(
            home: SIMD4<Float>(Float(x), Float(y), Float(z), Float(tone)),
            seed: SIMD4<Float>(Float(seedX), Float(seedY), Float(seedZ), Float(seedW))
        ))
    }
    return particles
}

// MARK: Renderer

final class CrystalOrbRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let fieldPipeline: MTLRenderPipelineState
    private let dustPipeline: MTLRenderPipelineState
    private let compositePipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    private let harmonicsBuf: MTLBuffer
    private let ratesBuf: MTLBuffer
    private let phasesBuf: MTLBuffer
    private let flareHarmonicsBuf: MTLBuffer
    private let flareRatesBuf: MTLBuffer
    private let flarePhasesBuf: MTLBuffer
    private let tonesBuf: MTLBuffer
    private let particlesBuf: MTLBuffer
    private let particleCount: Int

    private var palette = CrystalPalette.plasma(hex: 0xF25BD0)
    private var paletteHex: UInt32 = 0xF25BD0
    private var sceneTexture: MTLTexture?
    private var sceneWidth = 0
    private var sceneHeight = 0

    var animates = true
    private var rimTime = 0.0
    private var dustTime = 0.0
    private var introClock = 0.0
    private var lastTime: CFTimeInterval?
    private var nextArc = 0.3
    private var arcs: [CrystalArc] = []
    private var rng = SeededRandom(state: 913)

    // CrystalizedBall props (plasma + orbit usage).
    private let propSize = 0.7
    private let propStrands = 6.0
    private let propCrackle = 0.85
    private let propFlares = 0.75
    private let propGlow = 0.9
    private let propSparks = 0.6
    private let propParticleCount = 15000
    private let propFill = 0.65
    private let propDepth = 0.6
    private let propSway = 0.5
    private let propTwinkle = 0.5
    private let propHaze = 1.15
    private let propSpeed = 1.5
    private let propDustSpeed = 1.4

    init?(device: MTLDevice, paletteHex: UInt32 = 0xF25BD0) {
        self.device = device
        self.paletteHex = paletteHex
        let initialPalette = CrystalPalette.plasma(hex: paletteHex)
        self.palette = initialPalette
        guard let queue = device.makeCommandQueue() else {
            NSLog("[NinjaCrystalOrb] Could not create Metal command queue")
            return nil
        }
        self.queue = queue

        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: crystalShaderSource, options: nil)
        } catch {
            NSLog("[NinjaCrystalOrb] Shader compilation failed: \(error)")
            return nil
        }

        func makePipeline(vertex: String, fragment: String, format: MTLPixelFormat, additive: Bool) -> MTLRenderPipelineState? {
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = library.makeFunction(name: vertex)
            desc.fragmentFunction = library.makeFunction(name: fragment)
            desc.colorAttachments[0].pixelFormat = format
            if additive {
                desc.colorAttachments[0].isBlendingEnabled = true
                desc.colorAttachments[0].rgbBlendOperation = .add
                desc.colorAttachments[0].alphaBlendOperation = .add
                desc.colorAttachments[0].sourceRGBBlendFactor = .one
                desc.colorAttachments[0].destinationRGBBlendFactor = .one
                desc.colorAttachments[0].sourceAlphaBlendFactor = .one
                desc.colorAttachments[0].destinationAlphaBlendFactor = .one
            }
            return try? device.makeRenderPipelineState(descriptor: desc)
        }

        guard let fieldPipeline = makePipeline(vertex: "crystalFullscreen", fragment: "fieldFragment", format: .rgba16Float, additive: true),
              let dustPipeline = makePipeline(vertex: "dustVertex", fragment: "dustFragment", format: .rgba16Float, additive: true),
              let compositePipeline = makePipeline(vertex: "crystalFullscreen", fragment: "compositeFragment", format: .bgra8Unorm, additive: false)
        else {
            NSLog("[NinjaCrystalOrb] Could not create render pipelines")
            return nil
        }
        self.fieldPipeline = fieldPipeline
        self.dustPipeline = dustPipeline
        self.compositePipeline = compositePipeline

        let samplerDesc = MTLSamplerDescriptor()
        samplerDesc.minFilter = .linear
        samplerDesc.magFilter = .linear
        samplerDesc.sAddressMode = .clampToEdge
        samplerDesc.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDesc) else { return nil }
        self.sampler = sampler

        let strands = CrystalStrandData.build()
        func makeBuffer<T>(_ array: [T]) -> MTLBuffer? {
            array.withUnsafeBytes { raw in
                guard let base = raw.baseAddress, raw.count > 0 else { return nil }
                return device.makeBuffer(bytes: base, length: raw.count, options: .storageModeShared)
            }
        }
        guard let harmonicsBuf = makeBuffer(strands.harmonics),
              let ratesBuf = makeBuffer(strands.rates),
              let phasesBuf = makeBuffer(strands.phases),
              let flareHarmonicsBuf = makeBuffer(strands.flareHarmonics),
              let flareRatesBuf = makeBuffer(strands.flareRates),
              let flarePhasesBuf = makeBuffer(strands.flarePhases)
        else { return nil }
        self.harmonicsBuf = harmonicsBuf
        self.ratesBuf = ratesBuf
        self.phasesBuf = phasesBuf
        self.flareHarmonicsBuf = flareHarmonicsBuf
        self.flareRatesBuf = flareRatesBuf
        self.flarePhasesBuf = flarePhasesBuf

        let particles = buildCrystalDust(count: 15000)
        guard let particlesBuf = makeBuffer(particles) else { return nil }
        self.particlesBuf = particlesBuf
        self.particleCount = particles.count

        let toneVectors: [SIMD4<Float>] = initialPalette.tones.map { SIMD4<Float>($0.x, $0.y, $0.z, 1.0) }
        guard let tonesBuf = makeBuffer(toneVectors) else { return nil }
        self.tonesBuf = tonesBuf

        super.init()
    }

    func setPalette(hex: UInt32) {
        guard hex != paletteHex else { return }
        paletteHex = hex
        let updated = CrystalPalette.plasma(hex: hex)
        palette = updated
        let toneVectors: [SIMD4<Float>] = updated.tones.map { SIMD4<Float>($0.x, $0.y, $0.z, 1.0) }
        toneVectors.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                tonesBuf.contents().copyMemory(from: base, byteCount: raw.count)
            }
        }
    }

    func resetClock() {
        lastTime = nil
        if !animates {
            introClock = 1.0
            rimTime = 2.6
            dustTime = 1.7
            arcs.removeAll()
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    private func ensureSceneTexture(width: Int, height: Int) -> MTLTexture? {
        if let sceneTexture, sceneWidth == width, sceneHeight == height { return sceneTexture }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .private
        let texture = device.makeTexture(descriptor: desc)
        sceneTexture = texture
        sceneWidth = width
        sceneHeight = height
        return texture
    }

    private func updateArcs(step: Double) {
        guard introClock > 0.55, propSparks > 0.01 else {
            arcs.removeAll()
            return
        }
        let crackleNow = crystalClamp(propCrackle, 0, 1.5)
        nextArc -= step * propSparks * 2 * (0.6 + crackleNow * 0.6)
        if nextArc <= 0 {
            if arcs.count < 4 {
                let angle: Double
                if rng.next() < 0.7 {
                    angle = .pi / 2 + (rng.next() - 0.5) * 1.5
                } else {
                    angle = rng.next() * .pi * 2
                }
                arcs.append(CrystalArc(
                    start: angle,
                    span: (0.05 + rng.next() * 0.07) * (rng.next() < 0.5 ? -1 : 1),
                    curl: 0.02 + rng.next() * 0.04,
                    life: 0,
                    duration: 0.2 + rng.next() * 0.2,
                    drift: (rng.next() - 0.5) * 0.3,
                    strength: 0.8
                ))
            }
            nextArc = 0.15 + rng.next() * 0.6
        }
        for index in arcs.indices.reversed() {
            arcs[index].life += step
            arcs[index].start += arcs[index].drift * step
            if arcs[index].life >= arcs[index].duration {
                arcs.remove(at: index)
            }
        }
    }

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let drawablePass = view.currentRenderPassDescriptor,
              view.bounds.width > 0, view.bounds.height > 0,
              let commandBuffer = queue.makeCommandBuffer()
        else { return }

        let drawableSize = view.drawableSize
        let width = Int(max(1, drawableSize.width))
        let height = Int(max(1, drawableSize.height))
        let scale = Float(drawableSize.width / max(view.bounds.width, 1))
        guard let sceneTex = ensureSceneTexture(width: width, height: height) else { return }

        let now = CACurrentMediaTime()
        let dt: Double
        if let lastTime {
            dt = min(0.05, max(1.0 / 240.0, now - lastTime))
        } else {
            dt = 1.0 / 60.0
        }
        lastTime = now

        if animates {
            introClock = min(1, introClock + dt / 2.2)
            let step = dt * propSpeed * 2.0
            rimTime += step
            dustTime += dt * propDustSpeed
            updateArcs(step: step)
        } else {
            introClock = 1.0
            rimTime = 2.6
            dustTime = 1.7
            if !arcs.isEmpty { arcs.removeAll() }
        }

        let presence = crystalEaseOut(crystalSmooth(0, 0.42, introClock))
        let unfold = crystalEaseOut(crystalSmooth(0, 0.32, introClock))
        let charge = sin(.pi * crystalSmooth(0.22, 0.78, introClock)) * 0.35
        let inside = crystalSmooth(0.2, 0.95, introClock)

        let minSide = Float(min(width, height))
        let radius = Float(propSize) * minSide / 2
        let line = max(0.6 * scale, radius * 0.0035)
        let center = SIMD2<Float>(Float(width) / 2, Float(height) / 2)

        let radiusCSS = Float(radius / scale)
        let bins = Float(min(max((Float.pi * 2 * radiusCSS / 2.6).rounded(), 240), 900))

        var field = FieldParams(
            center: center,
            radius: radius,
            dpr: 1,
            line: line,
            time: Float(rimTime),
            frame: UInt32(Int(rimTime * 24) % 100000),
            bins: bins,
            strands: Float(propStrands),
            crackle: Float(crystalClamp(propCrackle + charge, 0, 1.5)),
            flares: Float(propFlares),
            glow: Float(propGlow * (1 + charge)),
            haze: Float(propHaze),
            fill: Float(propFill),
            presence: Float(presence),
            unfold: Float(unfold),
            bloom: Float(presence * presence),
            inside: Float(inside),
            encode: 1,
            rim: palette.rim,
            rimHot: palette.rimHot,
            rimMid: palette.rimMid,
            rimDeep: palette.rimDeep,
            spark: palette.spark,
            sparkGlow: palette.sparkGlow,
            hazeColor: palette.haze,
            edgeColor: palette.edge,
            heat: .zero
        )

        var arcVectors = [SIMD4<Float>](repeating: .zero, count: 4)
        for (index, arc) in arcs.prefix(4).enumerated() {
            let strength = sin(.pi * arc.life / arc.duration) * arc.strength
            arcVectors[index] = SIMD4<Float>(Float(arc.start), Float(arc.span), Float(arc.curl), Float(strength))
        }

        var dust = DustParams(
            center: center,
            turn: SIMD2<Float>(
                Float(propSway * 0.42 * sin(dustTime * 0.23)),
                Float(propSway * 0.12 * sin(dustTime * 0.17 + 1.3))
            ),
            viewport: SIMD2<Float>(Float(width), Float(height)),
            radius: radius,
            scale: scale,
            depth: Float(propDepth),
            twinkle: Float(propTwinkle),
            pointScale: Float(max(1, radiusCSS / 491)),
            reveal: Float(crystalSmooth(0.18, 1.0, introClock)),
            dustTime: Float(dustTime),
            motion: 3, // orbit
            fill: Float(propFill),
            pad0: 0,
            rimTone: palette.rim
        )
        var dustShape: Float = 0 // square pixels (plasma preset)

        // Scene pass: field strands/flares onto a transparent HDR target...
        let scenePass = MTLRenderPassDescriptor()
        scenePass.colorAttachments[0].texture = sceneTex
        scenePass.colorAttachments[0].loadAction = .clear
        scenePass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        scenePass.colorAttachments[0].storeAction = .store
        guard let sceneEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: scenePass) else { return }
        sceneEncoder.setViewport(MTLViewport(originX: 0, originY: 0,
                                             width: Double(width), height: Double(height), znear: 0, zfar: 1))

        sceneEncoder.setRenderPipelineState(fieldPipeline)
        sceneEncoder.setFragmentBytes(&field, length: MemoryLayout<FieldParams>.stride, index: 0)
        sceneEncoder.setFragmentBuffer(harmonicsBuf, offset: 0, index: 1)
        sceneEncoder.setFragmentBuffer(ratesBuf, offset: 0, index: 2)
        sceneEncoder.setFragmentBuffer(phasesBuf, offset: 0, index: 3)
        sceneEncoder.setFragmentBuffer(flareHarmonicsBuf, offset: 0, index: 4)
        sceneEncoder.setFragmentBuffer(flareRatesBuf, offset: 0, index: 5)
        sceneEncoder.setFragmentBuffer(flarePhasesBuf, offset: 0, index: 6)
        arcVectors.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                sceneEncoder.setFragmentBytes(base, length: raw.count, index: 7)
            }
        }
        sceneEncoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        // ...then the orbiting dust points additively on top.
        sceneEncoder.setRenderPipelineState(dustPipeline)
        sceneEncoder.setVertexBuffer(particlesBuf, offset: 0, index: 0)
        sceneEncoder.setVertexBytes(&dust, length: MemoryLayout<DustParams>.stride, index: 1)
        sceneEncoder.setVertexBuffer(tonesBuf, offset: 0, index: 2)
        sceneEncoder.setFragmentBytes(&dustShape, length: MemoryLayout<Float>.stride, index: 0)
        sceneEncoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: particleCount)
        sceneEncoder.endEncoding()

        // Composite pass to the transparent MTKView drawable.
        guard let compositeEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: drawablePass) else { return }
        compositeEncoder.setRenderPipelineState(compositePipeline)
        compositeEncoder.setFragmentTexture(sceneTex, index: 0)
        compositeEncoder.setFragmentSamplerState(sampler, index: 0)
        compositeEncoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        compositeEncoder.endEncoding()

        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}

// MARK: - Embedded Metal shader (translated from the React Bits GLSL)

private let crystalShaderSource = #"""
#include <metal_stdlib>
using namespace metal;

struct FullscreenOut {
    float4 position [[position]];
    float2 uv;
};

vertex FullscreenOut crystalFullscreen(uint vid [[vertex_id]]) {
    float2 pos = float2(vid == 1 ? 3.0 : -1.0, vid == 2 ? 3.0 : -1.0);
    FullscreenOut out;
    out.position = float4(pos, 0.0, 1.0);
    out.uv = float2(pos.x * 0.5 + 0.5, 0.5 - pos.y * 0.5);
    return out;
}

struct FieldParams {
    float2 center;
    float radius;
    float dpr;
    float line;
    float time;
    uint frame;
    float bins;
    float strands;
    float crackle;
    float flares;
    float glow;
    float haze;
    float fill;
    float presence;
    float unfold;
    float bloom;
    float inside;
    float encode;
    float3 rim;
    float3 rimHot;
    float3 rimMid;
    float3 rimDeep;
    float3 spark;
    float3 sparkGlow;
    float3 hazeColor;
    float3 edgeColor;
    float4 heat;
};

constant float CRYSTAL_PI = 3.14159265;
constant float CRYSTAL_TAU = 6.28318531;

uint crystalScramble(uint v) {
    v = v * 747796405u + 2891336453u;
    uint w = ((v >> ((v >> 28u) + 4u)) ^ v) * 277803737u;
    return (w >> 22u) ^ w;
}

float crystalRandom(uint v) {
    return float(crystalScramble(v)) * (1.0 / 4294967295.0);
}

float crystalBell(float d, float w) {
    float x = d / w;
    return exp(-x * x);
}

float crystalPool(float2 q, float fill) {
    float t = length(q - float2(0.0, mix(-1.0, -0.66, fill))) / mix(0.8, 1.35, fill);
    if (t < 0.6) return mix(0.5, 0.22, t / 0.6);
    return mix(0.22, 0.0, clamp((t - 0.6) / 0.4, 0.0, 1.0));
}

fragment float4 fieldFragment(
    FullscreenOut in [[stage_in]],
    constant FieldParams &u [[buffer(0)]],
    constant float4 *harmonics [[buffer(1)]],
    constant float4 *rates [[buffer(2)]],
    constant float4 *phases [[buffer(3)]],
    constant float4 *flareHarmonics [[buffer(4)]],
    constant float4 *flareRates [[buffer(5)]],
    constant float4 *flarePhases [[buffer(6)]],
    constant float4 *arcs [[buffer(7)]]
) {
    float2 frag = in.position.xy;
    float2 p = float2(frag.x - u.center.x, u.center.y - frag.y);
    float r = length(p);
    float R = u.radius;
    float theta = atan2(p.y, p.x);
    float lift = p.y / max(r, 1e-3);
    float topDim = 1.0 - 0.35 * pow(max(lift, 0.0), 1.5);
    float3 col = float3(0.0);
    float hot = 0.0;
    uint frame = u.frame;

    if (r < R) {
        float2 q = p / R;
        float chord = sqrt(max(1.0 - dot(q, q), 0.0));
        float haze = crystalPool(q, u.fill) * (0.55 + 0.45 * chord);
        col += u.hazeColor * haze * u.haze * u.inside;
        float e = length(q - float2(0.0, 0.2)) / 1.2;
        float edge = 0.5 * pow(smoothstep(0.62, 1.0, e), 1.4);
        col += u.edgeColor * edge * u.inside * (0.5 + 0.5 * u.haze);
    }

    float dr = r - R;
    float halo = 1.0 - smoothstep(R * 0.05, R * 0.105, abs(dr - R * 0.0213));
    col += u.rimDeep * 0.18 * halo * topDim * u.glow * u.bloom;
    col += u.rim * 0.12 * crystalBell(dr + R * 0.0383, R * 0.032) * u.glow * u.bloom;
    col += u.rim * 0.32 * crystalBell(dr, max(R * 0.0117, u.line)) * u.presence * u.unfold;

    float delta = fmod(theta - u.heat.x + CRYSTAL_PI, CRYSTAL_TAU) - CRYSTAL_PI;
    float heat = u.heat.z * u.heat.y * exp(-delta * delta / 0.3);
    float crackle = u.crackle + heat * 0.9;
    float amp = R * 0.016 * (0.3 + 1.4 * crackle) * u.unfold;
    float jitterAmp = R * 0.0048 * (0.3 + 1.4 * u.crackle) * u.unfold * (1.0 + heat * 0.3);
    float flareAmp = R * 0.064 * (0.4 + 1.2 * crackle) * u.flares * 1.6 * u.unfold;

    if (abs(dr) < amp * 2.0 + flareAmp + R * 0.3) {
        float binStep = CRYSTAL_TAU / u.bins;
        float binPos = (theta + CRYSTAL_PI) / binStep;
        float bin0 = floor(binPos);
        float binF = binPos - bin0;
        float th0 = bin0 * binStep - CRYSTAL_PI;
        float th1 = th0 + binStep;
        uint binCount = uint(max(u.bins, 1.0));
        uint b0 = uint(bin0) % binCount;
        uint b1 = uint(bin0 + 1.0) % binCount;
        float gain = min(1.0, 2.4 / max(u.strands, 1.0));
        float4 amps = float4(0.35, 0.30, 0.22, 0.13);
        for (int k = 0; k < 8; k++) {
            if (float(k) >= u.strands) break;
            float4 m = harmonics[k];
            float4 lead = rates[k] * u.time + phases[k];
            float wave0 = dot(amps, sin(m * th0 + lead));
            float wave1 = dot(amps, sin(m * th1 + lead));
            uint salt = uint(k) * 1013u + frame * 7919u;
            float4 shape = flareHarmonics[k];
            float4 look = flareRates[k];
            float4 tone = flarePhases[k];
            float a = amp * shape.w;
            float off0 = a * wave0 + jitterAmp * (crystalRandom(b0 + salt) - 0.5);
            float off1 = a * wave1 + jitterAmp * (crystalRandom(b1 + salt) - 0.5);
            float rc = R + mix(off0, off1, binF);
            float grade = (off1 - off0) / (binStep * max(r, 1.0));
            float d = abs(r - rc) * rsqrt(1.0 + grade * grade);
            float swell = 0.8 + 0.4 * (0.5 + 0.5 * sin(3.0 * theta + u.time * 0.7 + tone.x * 1.7));
            float width = u.line * look.w * swell * (1.0 + heat * 0.25);
            float core = exp(-d * d / (width * width));
            float sheath = exp(-d * d / (width * width * 3.0));
            float bright = tone.w * (1.0 + heat * 0.45) * u.presence;
            col += (u.rimHot * core * 0.8 + u.rim * sheath * 0.32) * bright;
            hot += core * bright;
            float3 fargs = shape.xyz * theta + look.xyz * u.time + tone.xyz;
            float flare = max(0.0, (sin(fargs.x) + sin(fargs.y) + sin(fargs.z)) / 3.0);
            flare = (flare * flare + heat * 0.35) * flareAmp;
            float dw = abs(r - rc - flare);
            float dm = abs(r - rc - flare * 0.6);
            float dn = abs(r - rc - flare * 0.25);
            float3 glow = u.rimDeep * (0.07 * crystalBell(dw, R * 0.09) + 0.16 * crystalBell(dw, R * 0.05));
            glow += u.rimMid * 0.28 * crystalBell(dm, R * 0.027) + u.rim * 0.38 * crystalBell(dn, R * 0.013);
            col += glow * gain * topDim * u.glow * u.bloom * (1.0 + heat * 1.4);
        }
    }

    for (int i = 0; i < 4; i++) {
        float4 arc = arcs[i];
        if (arc.w <= 0.002) continue;
        float mid = arc.x + arc.y * 0.5;
        float2 arcCenter = R * 0.93 * float2(cos(mid), sin(mid));
        if (distance(p, arcCenter) > R * (abs(arc.y) * 0.6 + 0.1) + 16.0) continue;
        float ar = R * 0.955;
        float2 a0 = ar * float2(cos(arc.x), sin(arc.x));
        float2 a2 = ar * float2(cos(arc.x + arc.y), sin(arc.x + arc.y));
        float2 a1 = R * (0.955 - arc.z) * float2(cos(mid), sin(mid));
        float dmin = 1e5;
        float along = 0.0;
        float2 prev = a0;
        for (int s = 1; s <= 10; s++) {
            float tt = float(s) / 10.0;
            float2 b = mix(mix(a0, a1, tt), mix(a1, a2, tt), tt);
            float2 pa = p - prev;
            float2 ba = b - prev;
            float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-5), 0.0, 1.0);
            float dist = length(pa - ba * h);
            if (dist < dmin) {
                dmin = dist;
                along = (float(s) - 1.0 + h) / 10.0;
            }
            prev = b;
        }
        float taper = sqrt(max(sin(CRYSTAL_PI * along), 0.0));
        float arcWidth = u.line * (0.55 + 0.6 * taper);
        float arcCore = exp(-dmin * dmin / (arcWidth * arcWidth));
        float arcGlow = exp(-dmin * dmin / (arcWidth * arcWidth * 12.0));
        col += (u.spark * 0.95 * arcCore + u.sparkGlow * 0.4 * arcGlow) * arc.w * taper;
        hot += arcCore * arc.w * taper * 0.6;
    }

    return float4(col, hot) * u.encode;
}

struct DustParticle {
    float4 home;
    float4 seed;
};

struct DustParams {
    float2 center;
    float2 turn;
    float2 viewport;
    float radius;
    float scale;
    float depth;
    float twinkle;
    float pointScale;
    float reveal;
    float dustTime;
    float motion;
    float fill;
    float pad0;
    float3 rimTone;
};

struct DustVOut {
    float4 position [[position]];
    float pointSize [[point_size]];
    float4 color;
    float size;
};

struct DustFragIn {
    float4 color;
    float size;
    float2 pointCoord [[point_coord]];
};

float3 crystalSettle(float3 p, float fill, thread float &spread) {
    float bend = exp2((0.5 - fill) * 1.8);
    float h = clamp((p.y + 1.0) * 0.5, 0.0, 1.0);
    float y = 2.0 * pow(h, bend) - 1.0;
    float from = sqrt(max(1.0 - p.y * p.y, 1e-4));
    float to = sqrt(max(1.0 - y * y, 0.0));
    spread = clamp(bend * pow(max(h, 1e-3), bend - 1.0) * to / from, 0.25, 1.0);
    float ratio = to / from;
    return float3(p.x * ratio, y, p.z * ratio);
}

float3 crystalDrift(float4 home, float4 seed, uint id, constant DustParams &u, thread float &life, thread float &spread) {
    float3 p = crystalSettle(home.xyz, u.fill, spread);
    float t = u.dustTime;
    float uLife = fract(t / seed.z + seed.y);
    life = sin(3.14159265 * uLife);
    float travel = seed.w;
    if (u.motion < 0.5) {
        p.y += travel * (uLife - 0.5);
    } else if (u.motion < 1.5) {
        p.y -= travel * (uLife - 0.5);
    } else if (u.motion < 2.5) {
        p += 0.045 * float3(
            sin(t * 0.37 + seed.y * 17.0) + 0.5 * sin(t * 0.83 + seed.z * 5.0),
            sin(t * 0.29 + seed.z * 11.0) + 0.5 * sin(t * 0.61 + seed.w * 7.0),
            sin(t * 0.33 + seed.w * 23.0)
        );
    } else {
        float loop = t * (0.6 + 0.9 * crystalRandom(id * 7u + 3u)) * (crystalRandom(id * 7u + 10u) < 0.5 ? -1.0 : 1.0) + seed.y * 6.2831853;
        float amt = 0.025 + 0.05 * crystalRandom(id * 7u + 16u);
        p.x += amt * cos(loop);
        p.y += amt * sin(loop);
    }
    float wobble = 0.002 + 0.006 * crystalRandom(id * 7u + 1u);
    float w1 = 0.8 + 2.4 * crystalRandom(id * 7u + 2u);
    float w2 = 0.8 + 2.4 * crystalRandom(id * 7u + 4u);
    p += wobble * float3(
        sin(t * w1 + seed.y * 40.0),
        cos(t * w2 + seed.z * 30.0),
        sin(t * (w1 + w2) * 0.5 + seed.w * 20.0)
    );
    float cy = cos(u.turn.x);
    float sy = sin(u.turn.x);
    float2 xz = float2(p.x * cy - p.z * sy, p.x * sy + p.z * cy);
    p.x = xz.x;
    p.z = xz.y;
    float cx = cos(u.turn.y);
    float sx = sin(u.turn.y);
    float2 yz = float2(p.y * cx - p.z * sx, p.y * sx + p.z * cx);
    p.y = yz.x;
    p.z = yz.y;
    return p;
}

vertex DustVOut dustVertex(
    uint vid [[vertex_id]],
    constant DustParticle *particles [[buffer(0)]],
    constant DustParams &u [[buffer(1)]],
    constant float4 *tones [[buffer(2)]]
) {
    DustParticle dp = particles[vid];
    uint id = vid;
    float life;
    float spread;
    float3 p = crystalDrift(dp.home, dp.seed, id, u, life, spread);
    float len = length(p);
    float inside = 1.0 - smoothstep(0.955, 0.985, length(p.xy));
    if (len > 0.975) p *= 0.975 / len;

    float front = p.z * 0.5 + 0.5;
    float depthSize = mix(1.0, 0.7 + 0.6 * front, u.depth);
    float depthLight = mix(1.0, 0.35 + 0.8 * front, u.depth);
    float blink = sin(u.dustTime * (2.0 + 6.0 * crystalRandom(id * 7u + 5u)) + crystalRandom(id * 7u + 6u) * 6.2831853);
    float twinkle = mix(1.0, smoothstep(-0.9, -0.6, blink), u.twinkle);
    float fade = smoothstep(0.04, 0.12, life);
    float order = (dp.home.y + 1.0) * 0.5 * 0.55 + crystalRandom(id * 7u + 8u) * 0.25;
    float reveal = smoothstep(order, order + 0.2, u.reveal);
    float alpha = (crystalRandom(id * 7u + 9u) < 0.5 || dp.home.w > 3.5) ? 1.0 : 0.6;

    float size = dp.seed.x * u.pointScale * (0.35 + 0.95 * life) * depthSize * mix(0.5, 1.0, reveal);
    float2 screen = u.center + p.xy * u.radius;
    float2 ndc = float2(screen.x / u.viewport.x * 2.0 - 1.0, 1.0 - screen.y / u.viewport.y * 2.0);

    DustVOut out;
    out.position = float4(ndc, 0.0, 1.0);
    float px = size * u.scale;
    out.pointSize = px + 2.0;
    out.size = px;

    int tone = int(dp.home.w + 0.5);
    tone = clamp(tone, 0, 4);
    float rimLit = smoothstep(0.8, 0.97, length(p.xy));
    float3 color = tones[tone].rgb + u.rimTone * rimLit * rimLit * 0.12;
    out.color = float4(color * alpha * fade * twinkle * depthLight * reveal * inside * sqrt(spread), 1.0);
    return out;
}

fragment float4 dustFragment(DustFragIn in [[stage_in]], constant float &shape [[buffer(0)]]) {
    float2 q = (in.pointCoord - 0.5) * (in.size + 2.0);
    float half_ = max(in.size * 0.5, 0.5);
    float cover;
    if (shape < 0.5) {
        float2 c = clamp(float2(half_) - abs(q) + 0.5, 0.0, 1.0);
        cover = c.x * c.y;
    } else {
        cover = clamp(half_ - length(q) + 0.5, 0.0, 1.0);
    }
    if (cover <= 0.0) discard_fragment();
    return float4(in.color.rgb * cover, 0.0);
}

fragment float4 compositeFragment(
    FullscreenOut in [[stage_in]],
    texture2d<float> tScene [[texture(0)]],
    sampler samp [[sampler(0)]]
) {
    float4 scene = tScene.sample(samp, in.uv);
    float3 light = max(scene.rgb, 0.0);
    float peak = max(light.r, max(light.g, light.b));
    light += float3(max(peak - 1.8, 0.0) * 0.25);
    float3 over = max(light - 0.6, 0.0);
    float3 shown = min(light, 0.6) + 0.4 * (1.0 - exp(-over / 0.4));
    return float4(shown, max(shown.r, max(shown.g, shown.b)));
}
"""#
