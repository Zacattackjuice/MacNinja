import SwiftUI

// PureMac uses system colors exclusively.
// The app respects the user's system appearance (light/dark/accent color).

extension View {
    func cardBackground() -> some View {
        // MacNinja reskin: frosted MacNinja glass surface at the larger card
        // radius (was .regularMaterial at radius 8). Signature unchanged.
        self
            .padding()
            .ninjaGlass(cornerRadius: NinjaTheme.radiusCard, tier: .card)
    }
}
