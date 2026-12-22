import SwiftUI

// MARK: - In-page back navigation (My Tools inner pages)
//
// Tool pages opened from the My Tools hub get the hub's back closure via
// the environment instead of a floating overlay button, so the Back
// control sits inline at the left of the page title, matching the module
// headers. Top-level pages have nil and show no Back button.

private struct NinjaBackActionKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    var ninjaBackAction: (() -> Void)? {
        get { self[NinjaBackActionKey.self] }
        set { self[NinjaBackActionKey.self] = newValue }
    }
}

/// Circular inline Back button for a page title row.
struct NinjaBackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.backward")
                .font(.system(size: 12, weight: .bold))
        }
        .buttonStyle(NinjaIconButtonStyle(diameter: 32, fillOpacity: 0.10))
        .help("Back")
        .accessibilityLabel(Text("Back"))
        .accessibilityIdentifier("toolbar.back")
    }
}

/// Shared motion for directional page transitions (sidebar sections in
/// MainWindow and the Uninstaller list → app files inner page): the outgoing
/// page slides 34pt + fades out in 0.22s, then the incoming page glides in
/// from the opposite edge (+46pt) with a soft spring overshoot (~8%).
enum NinjaPageMotion {
    static let exitDuration: Double = 0.22
    static let exitOffset: CGFloat = 34
    static let enterOffset: CGFloat = 46
    static let enterSpring: Animation = .spring(response: 0.52, dampingFraction: 0.63, blendDuration: 0)
}
