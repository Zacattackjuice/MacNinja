import SwiftUI

// MARK: - Phosphor filled glyphs (MacNinja sidebar/public iconography)
//
// The sidebar uses the *fill* weight of Phosphor Icons (MIT, Helena Zhang
// & Tobias Fried — see docs/PHOSPHOR-ICONS-LICENSE.txt). Only the glyphs
// actually used are vendored (as template-rendering SVG imagesets under
// Assets.xcassets/PhosphorFill/, ~256 KB total) instead of linking the
// full PhosphorSwift package, whose bundled resources are ~71 MB and
// would slow every build. Adding an icon = drop the matching
// `<name>-fill.imageset` from phosphor-icons/swift into PhosphorFill and
// add one mapping line below; the SF Symbol fallback keeps any missing
// asset rendering a sensible glyph instead of a blank.

extension AppSection {
    /// Phosphor fill glyph (asset name, without the `-fill` suffix)
    /// for sidebar rows and the tool switcher.
    var ninjaPhosphor: String {
        switch self {
        case .smartScan: return "magnifying-glass"
        case .cleaning(.smartScan): return "sparkle"
        case .protection: return "shield-checkered"
        case .webConnections: return "globe"
        case .speedTest: return "lightning"
        case .ports: return "plugs-connected"
        case .appleIntelligence: return "sparkle"
        case .performance: return "gauge"
        case .appleFeatures: return "toggle-right"
        case .toolsHub: return "stack"
        case .timeMachine: return "clock-clockwise"
        case .schedule: return "clock-clockwise"
        case .apps: return "app-window"
        case .appUpdates: return "arrows-clockwise"
        case .orphans: return "files"
        case .spaceExplorer: return "folder-open"
        case .duplicates: return "copy"
        case .similarPhotos: return "images"
        case .settings: return "gear-six"
        case .cleaning(let category): return category.ninjaPhosphor
        }
    }
}

extension CleaningCategory {
    var ninjaPhosphor: String {
        switch self {
        case .smartScan: return "sparkle"
        case .systemJunk: return "gear"
        case .userCache: return "database"
        case .aiApps: return "cpu"
        case .mailAttachments: return "envelope-simple"
        case .trashBins: return "trash"
        case .largeFiles: return "file"
        case .purgeableSpace: return "cloud"
        case .xcodeJunk: return "hammer"
        case .brewCache: return "coffee"
        case .nodeCache: return "leaf"
        case .devToolCaches: return "wrench"
        case .dockerCache: return "package"
        case .rustTargets: return "bug"
        case .nodeModules: return "stack"
        case .universalBinaries: return "terminal-window"
        case .languageFiles: return "translate"
        }
    }
}

/// A Phosphor fill glyph rendered as a template image (tints with the
/// foreground), falling back to an SF Symbol if the asset is absent.
struct NinjaPhosphorIcon: View {
    let name: String
    var fallbackSymbol: String = "circle.fill"
    var size: CGFloat = 18

    var body: some View {
        if NSImage(named: name + "-fill") != nil {
            Image(name + "-fill")
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: fallbackSymbol)
                .font(.system(size: size * 0.92, weight: .semibold))
                .frame(width: size, height: size)
        }
    }
}
