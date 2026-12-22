import SwiftUI

// MARK: - MacNinja tab bar
//
// Frosted segmented control used at the top of Protection (Safeguards /
// Permissions / Browser Privacy) and Performance (System Monitor /
// Apps & Processes / Startup & Background). Presentation only: the
// caller owns the selection state and the tab content.

struct NinjaTab<Value: Hashable>: Identifiable {
    let value: Value
    let title: LocalizedStringKey
    var systemImage: String? = nil
    var id: Value { value }
}

struct NinjaTabBar<Value: Hashable>: View {
    let tabs: [NinjaTab<Value>]
    @Binding var selection: Value
    @Namespace private var pillNamespace
    @Environment(\.interfaceMotionEnabled) private var motionEnabled

    var body: some View {
        HStack(spacing: 4) {
            ForEach(tabs) { tab in
                tabButton(tab)
            }
        }
        .padding(4)
        .ninjaGlass(cornerRadius: 14, tier: .pill)
        .accessibilityElement(children: .contain)
    }

    private func tabButton(_ tab: NinjaTab<Value>) -> some View {
        let isSelected = selection == tab.value
        return Button {
            guard selection != tab.value else { return }
            withAnimation(motionEnabled ? MotionTokens.snappy : nil) {
                selection = tab.value
            }
        } label: {
            HStack(spacing: 7) {
                if let systemImage = tab.systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .semibold))
                        .accessibilityHidden(true)
                }
                Text(tab.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.68))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background {
                if isSelected {
                    // Luminous frosted glass active pill with directional specular rim.
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.28), Color.white.opacity(0.16)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [.white.opacity(0.50), .white.opacity(0.16), .white.opacity(0.28)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 1
                                )
                        )
                        .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
                        .matchedGeometryEffect(id: "ninjaTabPill", in: pillNamespace)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("ninjaTab.\(tab.value)")
    }
}
