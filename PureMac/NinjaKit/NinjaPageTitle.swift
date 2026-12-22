import SwiftUI

/// One global page-title style for every MacNinja page (same 28pt medium
/// face as Performance). Use this instead of ad-hoc title fonts so all
/// pages stay visually consistent.
struct NinjaPageTitle: View {
    private let title: Text

    init(_ title: LocalizedStringKey) {
        self.title = Text(title)
    }

    /// Non-localised title (e.g. an installed app's name).
    init(verbatim title: String) {
        self.title = Text(verbatim: title)
    }

    var body: some View {
        title
            .font(.system(size: 28, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityAddTraits(.isHeader)
    }
}
