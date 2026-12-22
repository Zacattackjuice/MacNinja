import SwiftUI

// MARK: - MacNinja brand artwork
//
// Final logo assets live in Assets.xcassets:
// - `AppIcon` / `MacNinjaIcon`: tiled blue-violet app icon (Dock, Finder,
//   system surfaces).
// - `MacNinjaLogo`: tile-less ninja mark used for in-app branding on the
//   dark violet canvas (Onboarding, Overview wordmark, Settings > About,
//   menu-bar monitor header).

enum NinjaBrandAsset {
    static let mark = "MacNinjaLogo"
    static let tile = "MacNinjaIcon"
}

/// Tile-less MacNinja ninja mark with an optional soft accent glow so the
/// dark-blue artwork stays legible on the dark violet canvas.
struct NinjaBrandMark: View {
    var size: CGFloat = 48
    var glows = false

    var body: some View {
        ZStack {
            if glows {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [NinjaTheme.accent.opacity(0.42), NinjaTheme.accent.opacity(0.0)],
                            center: .center,
                            startRadius: 0,
                            endRadius: size * 0.74
                        )
                    )
                    .frame(width: size * 1.5, height: size * 1.5)
                    .blur(radius: size * 0.08)
                    .accessibilityHidden(true)
            }
            Image(NinjaBrandAsset.mark)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Tiled MacNinja logo (matches the app icon) for in-app surfaces that want
/// the icon tile rather than the tile-less mark.
struct NinjaBrandTile: View {
    var size: CGFloat = 64

    var body: some View {
        Image(NinjaBrandAsset.tile)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
