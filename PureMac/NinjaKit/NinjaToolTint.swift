import SwiftUI
import simd

// MARK: - Per-section palettes + identity hues (MacNinja colour coding)
//
// Every module gets its own full-window gradient (purple for Smart Scan,
// burnt orange for Performance, teal for tools…). MacNinja does the same:
// every AppSection / CleaningCategory maps to a NinjaPalette
// that drives BOTH the canvas background (top/mid/bottom + drifting washes)
// and the sidebar icon hue, so the gradient always matches the active
// menu icon. The mapping lives here — not in Models/AppState — so upstream
// changes to sections/categories cannot conflict with the reskin.

/// A full-window mesh-gradient theme: a deep navy/indigo `floor`, a subtle
/// base lift toward `top`, and
/// three luminous wash hues that the Metal canvas blends into huge soft
/// orbiting blobs (pink / violet / indigo / orchid), plus the bright `icon`
/// hue used for the selected sidebar glyph. All values are fixed dark
/// palette colours (MacNinja is dark-only).
struct NinjaPalette: Hashable {
    let id: String
    let floorHex: UInt32
    let topHex: UInt32
    let midHex: UInt32
    let bottomHex: UInt32
    let washAHex: UInt32
    let washBHex: UInt32
    let washCHex: UInt32
    let iconHex: UInt32

    var floor: Color { Color(ninjaHex: floorHex) }
    var top: Color { Color(ninjaHex: topHex) }
    var mid: Color { Color(ninjaHex: midHex) }
    var bottom: Color { Color(ninjaHex: bottomHex) }
    var washA: Color { Color(ninjaHex: washAHex) }
    var washB: Color { Color(ninjaHex: washBHex) }
    var washC: Color { Color(ninjaHex: washCHex) }
    var icon: Color { Color(ninjaHex: iconHex) }

    var floorRGB: SIMD3<Float> { Self.rgb(floorHex) }
    var topRGB: SIMD3<Float> { Self.rgb(topHex) }
    var midRGB: SIMD3<Float> { Self.rgb(midHex) }
    var bottomRGB: SIMD3<Float> { Self.rgb(bottomHex) }
    var washARGB: SIMD3<Float> { Self.rgb(washAHex) }
    var washBRGB: SIMD3<Float> { Self.rgb(washBHex) }
    var washCRGB: SIMD3<Float> { Self.rgb(washCHex) }

    // Orb colours derived from the washes — kept in sync with `meshFragment`
    // in NinjaTheme.swift and used by the SwiftUI fallback canvas.
    var baseLiftRGB: SIMD3<Float> { topRGB * 0.42 }
    var orbVioletRGB: SIMD3<Float> { washBRGB * 0.96 + washARGB * 0.04 }
    var orbPinkRGB: SIMD3<Float> { washARGB * 0.68 + washBRGB * 0.32 }
    var orbOrchidRGB: SIMD3<Float> { washARGB * 0.50 + washBRGB * 0.50 }
    var orbIndigoRGB: SIMD3<Float> { washCRGB }

    private static func rgb(_ hex: UInt32) -> SIMD3<Float> {
        SIMD3<Float>(
            Float((hex >> 16) & 0xFF) / 255.0,
            Float((hex >> 8) & 0xFF) / 255.0,
            Float(hex & 0xFF) / 255.0
        )
    }

    init(_ id: String, floor: UInt32, top: UInt32, mid: UInt32, bottom: UInt32,
         washA: UInt32, washB: UInt32, washC: UInt32, icon: UInt32) {
        self.id = id
        self.floorHex = floor
        self.topHex = top
        self.midHex = mid
        self.bottomHex = bottom
        self.washAHex = washA
        self.washBHex = washB
        self.washCHex = washC
        self.iconHex = icon
    }

    // Dark floors + vivid glowing washes. `floor` is the
    // deep navy/indigo shadow base the orb blobs drift across.

    // Brand violet/magenta — Smart Scan (indigo floor #0A0146, orchid/violet
    // blobs, hot-pink core).
    static let brand = NinjaPalette("brand", floor: 0x0A0146, top: 0x52149E, mid: 0x22074F, bottom: 0x09021C,
                                    washA: 0xF056FF, washB: 0x9B1EE8, washC: 0x4F46E5, icon: 0xF084FC)
    // Oceanic teal-blue — Overview dashboard (deliberately distinct from
    // Smart Scan's violet/magenta so the two adjacent Care rows never share
    // the same backdrop).
    static let overview = NinjaPalette("overview", floor: 0x01133A, top: 0x0E4E6E, mid: 0x062338, bottom: 0x020B14,
                                       washA: 0x2DD4BF, washB: 0x0EA5E9, washC: 0x6366F1, icon: 0x5EEAD4)
    // Deep royal purple — Protection / System Junk.
    static let purple = NinjaPalette("purple", floor: 0x0D0340, top: 0x4B1BA8, mid: 0x1E0A52, bottom: 0x07021A,
                                     washA: 0xC084FC, washB: 0x7C3AED, washC: 0xEC4899, icon: 0xC084FC)
    // Molten amber & ember — Performance / Large Files.
    static let amber = NinjaPalette("amber", floor: 0x1C0700, top: 0x9A3B0E, mid: 0x3D1406, bottom: 0x120502,
                                    washA: 0xFFC13B, washB: 0xF95D1F, washC: 0xC02664, icon: 0xFBBF24)
    // Electric cobalt — Tools hub / User Cache.
    static let blue = NinjaPalette("blue", floor: 0x030B30, top: 0x1B44B8, mid: 0x0D1E59, bottom: 0x04091E,
                                   washA: 0x60A5FA, washB: 0x2563EB, washC: 0x22D3EE, icon: 0x93C5FD)
    // Abyssal sky — Apple Features.
    static let sky = NinjaPalette("sky", floor: 0x02101F, top: 0x0B5D8E, mid: 0x062945, bottom: 0x020D18,
                                  washA: 0x38BDF8, washB: 0x0284C7, washC: 0x818CF8, icon: 0x38BDF8)
    // Crimson rose — Uninstaller.
    static let rose = NinjaPalette("rose", floor: 0x220211, top: 0x991B45, mid: 0x450A20, bottom: 0x14030A,
                                   washA: 0xFF6B8B, washB: 0xE11D48, washC: 0xA855F7, icon: 0xFB7185)
    // Luminous teal — App Updates / AI Apps.
    static let teal = NinjaPalette("teal", floor: 0x021413, top: 0x0E746C, mid: 0x073434, bottom: 0x021112,
                                   washA: 0x2DD4BF, washB: 0x0D9488, washC: 0x38BDF8, icon: 0x2DD4BF)
    // Solar orange — Leftovers / Mail Files / Rust Targets.
    static let orange = NinjaPalette("orange", floor: 0x1B0701, top: 0x96320E, mid: 0x421305, bottom: 0x140502,
                                     washA: 0xFF9442, washB: 0xEA580C, washC: 0xF43F5E, icon: 0xFB923C)
    // Electric indigo — Space Explorer / Docker.
    static let indigo = NinjaPalette("indigo", floor: 0x080530, top: 0x3B2FB5, mid: 0x171252, bottom: 0x06041C,
                                     washA: 0x818CF8, washB: 0x4F46E5, washC: 0xD946EF, icon: 0x818CF8)
    // Neon magenta-pink — Duplicate Finder / Node Cache.
    static let pink = NinjaPalette("pink", floor: 0x1F0318, top: 0x9E1454, mid: 0x450826, bottom: 0x15030C,
                                   washA: 0xFF6BB5, washB: 0xDB2777, washC: 0x9333EA, icon: 0xF472B6)
    // Arctic cyan — Similar Photos / Xcode Junk.
    static let cyan = NinjaPalette("cyan", floor: 0x02121A, top: 0x0E6E8A, mid: 0x073042, bottom: 0x021017,
                                   washA: 0x22D3EE, washB: 0x0891B2, washC: 0x6366F1, icon: 0x22D3EE)
    // Emerald forest — Purgeable / Dev caches / Time Machine.
    static let green = NinjaPalette("green", floor: 0x02140B, top: 0x0F6A38, mid: 0x072E1B, bottom: 0x021009,
                                    washA: 0x34D399, washB: 0x059669, washC: 0x22D3EE, icon: 0x34D399)
    // Deep ruby — Trash Bins.
    static let red = NinjaPalette("red", floor: 0x1D0202, top: 0x991B1B, mid: 0x420A0A, bottom: 0x150303,
                                  washA: 0xFF6B6B, washB: 0xDC2626, washC: 0xF97316, icon: 0xF87171)
    // Electric lime — Brew Cache.
    static let lime = NinjaPalette("lime", floor: 0x0D1402, top: 0x4A7711, mid: 0x1F3607, bottom: 0x091102,
                                   washA: 0xA3E635, washB: 0x65A30D, washC: 0x2DD4BF, icon: 0xA3E635)
    // Midnight obsidian slate — Settings / Language Files.
    static let slate = NinjaPalette("slate", floor: 0x0C0B1A, top: 0x3F3B63, mid: 0x1D1A33, bottom: 0x090814,
                                    washA: 0x94A3B8, washB: 0x6366F1, washC: 0xA78BFA, icon: 0xCBD5E1)
    // Aurora borealis — Speed Test (cyan → violet → pink ribbons).
    static let aurora = NinjaPalette("aurora", floor: 0x050B26, top: 0x0E5E8A, mid: 0x152A72, bottom: 0x07041C,
                                     washA: 0x22D3EE, washB: 0x8B5CF6, washC: 0xF472B6, icon: 0x67E8F9)
    // Deep emerald signal — Web Connections (emerald + cyan, like network LEDs).
    static let network = NinjaPalette("network", floor: 0x011410, top: 0x0C6B5C, mid: 0x062E2E, bottom: 0x020F0E,
                                      washA: 0x34D399, washB: 0x06B6D4, washC: 0x10B981, icon: 0x5EEAD4)
    // Apple Intelligence — rose/orchid glow with a cyan edge.
    static let intelligence = NinjaPalette("intelligence", floor: 0x1A0626, top: 0x7E1E93, mid: 0x3A0B4E, bottom: 0x120318,
                                           washA: 0xF472B6, washB: 0xA855F7, washC: 0x38BDF8, icon: 0xF0ABFC)
    // Deep harbour — Ports (cyan signal with indigo undertow).
    static let harbour = NinjaPalette("harbour", floor: 0x02101F, top: 0x0A4E6E, mid: 0x062A46, bottom: 0x020C18,
                                      washA: 0x22D3EE, washB: 0x3B82F6, washC: 0xA78BFA, icon: 0x67E8F9)
}

extension AppSection {
    /// Background palette + icon hue for this section. The canvas and the
    /// selected sidebar glyph both read from here, so they always match.
    var ninjaPalette: NinjaPalette {
        switch self {
        case .smartScan: return .brand
        case .cleaning(.smartScan): return .overview
        case .protection: return .purple
        case .webConnections: return .network
        case .speedTest: return .aurora
        case .ports: return .harbour
        case .appleIntelligence: return .intelligence
        case .performance: return .amber
        case .appleFeatures: return .sky
        case .toolsHub: return .blue
        case .timeMachine: return .green
        case .schedule: return .amber
        case .apps: return .rose
        case .appUpdates: return .teal
        case .orphans: return .orange
        case .spaceExplorer: return .indigo
        case .duplicates: return .pink
        case .similarPhotos: return .cyan
        case .settings: return .blue
        case .cleaning(let category): return category.ninjaPalette
        }
    }

    /// Identity hue for sidebar rows, heroes and accents (= palette icon hue).
    var ninjaTint: Color { ninjaPalette.icon }

    /// Hero glyph for intro headers (SF Symbol, tinted by `ninjaTint`).
    var ninjaHeroSymbol: String {
        switch self {
        case .smartScan: return "sparkles"
        case .cleaning(.smartScan): return "sparkles"
        case .protection: return "checkmark.shield.fill"
        case .webConnections: return "globe"
        case .speedTest: return "bolt.fill"
        case .ports: return "server.rack"
        case .appleIntelligence: return "sparkles"
        case .performance: return "gauge.with.dots.needle.67percent"
        case .appleFeatures: return "switch.2"
        case .toolsHub: return "square.grid.2x2"
        case .timeMachine: return "clock.arrow.circlepath"
        case .schedule: return "clock"
        case .apps: return "app.dashed"
        case .appUpdates: return "arrow.triangle.2.circlepath"
        case .orphans: return "doc.questionmark"
        case .spaceExplorer: return "folder"
        case .duplicates: return "doc.on.doc"
        case .similarPhotos: return "photo.on.rectangle"
        case .settings: return "gearshape"
        case .cleaning(let category): return category.icon
        }
    }
}

extension CleaningCategory {
    /// Background palette for a cleanup category page; its icon hue matches
    /// the sidebar glyph for that category.
    var ninjaPalette: NinjaPalette {
        switch self {
        case .smartScan: return .overview
        case .systemJunk: return .purple
        case .userCache: return .blue
        case .aiApps: return .teal
        case .mailAttachments: return .orange
        case .trashBins: return .red
        case .largeFiles: return .amber
        case .purgeableSpace: return .green
        case .xcodeJunk: return .cyan
        case .brewCache: return .lime
        case .nodeCache: return .pink
        case .devToolCaches: return .green
        case .dockerCache: return .indigo
        case .rustTargets: return .orange
        case .nodeModules: return .green
        case .universalBinaries: return .amber
        case .languageFiles: return .slate
        }
    }

    /// MacNinja remapping of the upstream per-category colours. The
    /// upstream `color` property in Models.swift is left untouched.
    var ninjaTint: Color { ninjaPalette.icon }

    /// Categories listed under the sidebar's Developer Cleanup group.
    /// These pages use the Smart Scan-style round bottom CTA and the
    /// palette-tinted crystal scanning screen.
    var isDeveloperCleanup: Bool {
        switch self {
        case .aiApps, .xcodeJunk, .brewCache, .nodeCache,
             .devToolCaches, .dockerCache, .rustTargets, .nodeModules:
            return true
        default:
            return false
        }
    }
}
