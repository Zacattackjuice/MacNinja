import SwiftUI

// MARK: - Custom sidebar rows (MacNinja)
//
// The main sidebar is a hand-rolled column (not an NSTableView/List
// sidebar): large 48pt rows, a bare filled Phosphor glyph (no tile), and
// frosted active/hover pills. Inactive glyphs are a single neutral tone
// (never per-tool colour); only the selected row lights its glyph in the
// module's hue — one menu icon carries the accent and the rest are
// monochrome. Presentation only: selection, keyboard focus
// (FocusState in MainWindow), accessibility identifiers and badges are
// owned by the caller and passed in, so upstream navigation behaviour is
// unchanged.

/// One large sidebar menu row: bare Phosphor glyph + bold label +
/// optional count/status badge, with active and hover treatments.
struct NinjaSidebarRow: View {
    let title: LocalizedStringKey
    let phosphor: String
    var fallbackSymbol: String = "circle.fill"
    var tint: Color = NinjaTheme.accent
    var badge: String? = nil
    var isSelected = false
    var isFocused = false
    /// Subcategory rows (inside Cleanup / Developer Cleanup) render a
    /// step smaller and indented.
    var isNested = false
    /// Upstream UI-test identifier (`sidebar.<tool id>`), applied to the
    /// Button itself so accessibility queries resolve as before.
    var accessibilityID: String = ""
    /// Optional keyboard-focus binding (MainWindow's `@FocusState`), so
    /// arrow-key navigation (onMoveCommand) keeps working on custom rows.
    var focus: FocusState<AppSection?>.Binding? = nil
    var focusValue: AppSection? = nil
    /// Optional inline progress (0…1) shown as a thin bar at the row's
    /// bottom edge — used by Smart Scan so the scan progress stays visible
    /// even when another page is open.
    var progress: Double? = nil
    /// When true the inline progress bar slides back and forth instead of
    /// filling a fraction (used by single-category Developer Cleanup scans
    /// that do not report a per-file completion fraction).
    var progressIsIndeterminate: Bool = false
    let action: () -> Void

    @State private var hovering = false
    @State private var indeterminatePhase = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var rowHeight: CGFloat { isNested ? 42 : 48 }
    private var iconSize: CGFloat { isNested ? 15 : 19 }
    private var iconColumnWidth: CGFloat { isNested ? 18 : 22 }

    var body: some View {
        Button(action: action) {
            HStack(spacing: isNested ? 10 : 12) {
                NinjaPhosphorIcon(name: phosphor, fallbackSymbol: fallbackSymbol, size: iconSize)
                    .foregroundStyle(iconColor)
                    .frame(width: iconColumnWidth)
                    .scaleEffect(reduceMotion ? 1 : (hovering && !isSelected ? 1.06 : 1))
                    .accessibilityHidden(true)
                Text(title)
                    // 2px smaller than before, light/regular weight, pure white.
                    .font(.system(size: isNested ? 12 : 13.5, weight: .regular))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let progress {
                    // Compact live progress bar, right of the label and
                    // vertically centred with the menu item text.
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.18))
                            .frame(width: 42, height: 4)
                        if progressIsIndeterminate {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [tint.opacity(0.70), tint],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: 16, height: 4)
                                .offset(x: reduceMotion ? 13 : (indeterminatePhase ? 26 : 0))
                                .shadow(color: tint.opacity(0.85), radius: 4)
                        } else {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [tint.opacity(0.70), tint],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(2, 42 * min(max(progress, 0), 1)), height: 4)
                                .shadow(color: tint.opacity(0.85), radius: 4)
                        }
                    }
                    .frame(width: 42, height: 4)
                    .padding(.leading, 1)
                    .onAppear { startIndeterminateAnimationIfNeeded() }
                    .onChange(of: progressIsIndeterminate) { _ in startIndeterminateAnimationIfNeeded() }
                    .accessibilityHidden(true)
                }
                Spacer(minLength: 4)
                if let badge {
                    Text(verbatim: badge)
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.84))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .ninjaGlass(in: Capsule(), tier: .pill)
                }
            }
            .padding(.horizontal, isNested ? 8 : 10)
            .frame(height: rowHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if isSelected {
                    // Luminous frosted glass active pill
                    // with module-tinted glow and bright specular edge.
                    NinjaGlassSurface(
                        shape: RoundedRectangle(cornerRadius: 15, style: .continuous),
                        tier: .elevated,
                        tint: tint
                    )
                } else if hovering {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(Color.white.opacity(0.09))
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [.white.opacity(0.24), .white.opacity(0.06)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 1
                                )
                        )
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(accessibilityID)
        .modifier(NinjaRowFocus(focus: focus, value: focusValue))
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : MotionTokens.snappy, value: hovering)
        .animation(reduceMotion ? nil : MotionTokens.snappy, value: isSelected)
    }

    /// Selected glyph takes the module hue (matching the page gradient);
    /// inactive glyphs are plain white — never muted, never per-tool colour.
    private var iconColor: Color {
        isSelected ? tint : .white
    }

    private func startIndeterminateAnimationIfNeeded() {
        guard progressIsIndeterminate, !reduceMotion else {
            indeterminatePhase = false
            return
        }
        indeterminatePhase = false
        withAnimation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true)) {
            indeterminatePhase = true
        }
    }
}

/// Applies the caller's FocusState to the row Button (the modifier must be
/// on the focusable control itself for keyboard focus to land there).
private struct NinjaRowFocus: ViewModifier {
    var focus: FocusState<AppSection?>.Binding?
    var value: AppSection?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let focus, let value {
            // Button must be focusable for arrow-key focus movement to
            // land on custom sidebar rows (plain buttons are not by default),
            // but the system focus ring is suppressed — the selected row's
            // soft tinted pill is the only state indicator.
            if #available(macOS 14.0, *) {
                content
                    .focusable()
                    .focused(focus, equals: value)
                    .focusEffectDisabled()
            } else {
                content
                    .focusable()
                    .focused(focus, equals: value)
            }
        } else {
            content
        }
    }
}

/// Subtle vertical hairline separating the menu from the main body. It
/// fades out at the top and bottom so it never reads
/// as a hard panel edge; only the middle of the line is visible.
struct NinjaSidebarDivider: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0.00),
                .init(color: lineColor.opacity(0.0), location: 0.06),
                .init(color: lineColor, location: 0.16),
                .init(color: lineColor, location: 0.80),
                .init(color: lineColor.opacity(0.0), location: 0.94),
                .init(color: .clear, location: 1.00)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(width: 1)
        .frame(maxHeight: .infinity)
        .padding(.vertical, 8)
        .accessibilityHidden(true)
    }

    private var lineColor: Color {
        Color.ninja(
            light: NSColor(ninjaHex: 0x4C1D95, alpha: 0.16),
            dark: NSColor(ninjaHex: 0xFFFFFF, alpha: 0.15)
        )
    }
}

/// Static section caption (Care / Clean / Tools / Cleanup / Developer
/// Cleanup). Labels are never collapsible — always a plain caption with
/// no chevron or button behaviour.
struct NinjaSidebarSectionHeader: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .font(.system(size: 11.5, weight: .regular))
            .tracking(1.0)
            .foregroundStyle(Color.white.opacity(0.56))
            .padding(.horizontal, 10)
            .frame(height: 30, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}
