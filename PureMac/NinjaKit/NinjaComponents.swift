import SwiftUI

// MARK: - MacNinja components
//
// Presentation-only components for the reskin. They take plain values and
// closures, never app state, so upstream view changes cannot entangle with
// them beyond the few call sites documented in docs/MACNINJA-RESKIN.md.

/// Glossy gradient hero tile (the reskin's substitute for rendered 3D
/// artwork): a tinted rounded tile with a top highlight, soft tinted
/// shadow and a white symbol.
struct NinjaHeroTile: View {
    let systemImage: String
    var tint: Color = NinjaTheme.accent
    var size: CGFloat = 84

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [tint.opacity(0.95), tint.opacity(0.62)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.white.opacity(0.38), .white.opacity(0)],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                        .strokeBorder(.white.opacity(0.35), lineWidth: 1)
                )
                .shadow(color: tint.opacity(0.35), radius: size * 0.22, y: size * 0.10)
            Image(systemName: systemImage)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.white)
                .accessibilityHidden(true)
        }
        .frame(width: size, height: size)
    }
}

/// The signature MacNinja primary action: a large circular gradient button
/// with a white ring and tinted glow in MacNinja's own mint identity.
/// Behaviour is the caller's
/// closure; disabled state dims without removing the control.
struct NinjaRoundCTA: View {
    let title: LocalizedStringKey
    var systemImage: String? = nil
    var tint: Color = NinjaTheme.accent
    var diameter: CGFloat = 96
    var isEnabled = true
    let action: () -> Void

    @State private var hovering = false
    @State private var glowPhase = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var externallyEnabled

    private var isEffectivelyEnabled: Bool { isEnabled && externallyEnabled }

    var body: some View {
        Button(action: action) {
            ZStack {
                // Glassmorphism bloom that bleeds well past the button
                // edge and breathes slowly.
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                tint.opacity(0.58),
                                NinjaTheme.ctaDeep(for: tint).opacity(0.34),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: diameter * 0.12,
                            endRadius: diameter * 0.98
                        )
                    )
                    .frame(width: diameter * 2.0, height: diameter * 2.0)
                    .blur(radius: diameter * 0.16)
                    .scaleEffect(reduceMotion ? 1 : (glowPhase ? 1.10 : 0.90))
                    .opacity(reduceMotion ? 0.55 : (glowPhase ? 0.92 : 0.48))
                    .accessibilityHidden(true)

                // Rotating glass flare ring.
                Circle()
                    .strokeBorder(
                        AngularGradient(
                            colors: [
                                .white.opacity(0.55),
                                .clear,
                                .white.opacity(0.24),
                                .clear,
                                .white.opacity(0.55)
                            ],
                            center: .center
                        ),
                        lineWidth: diameter * 0.05
                    )
                    .frame(width: diameter * 1.16, height: diameter * 1.16)
                    .blur(radius: diameter * 0.014)
                    .rotationEffect(.degrees(reduceMotion ? 0 : (glowPhase ? 360 : 0)))
                    .opacity(reduceMotion ? 0.30 : 0.72)
                    .accessibilityHidden(true)

                // The button itself: deep magenta glass sphere.
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: NinjaTheme.ctaGradient(for: tint),
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [.white.opacity(0.34), .clear],
                                center: UnitPoint(x: 0.32, y: 0.22),
                                startRadius: 0,
                                endRadius: diameter * 0.66
                            )
                        )
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [.clear, .black.opacity(0.24)],
                                startPoint: .center,
                                endPoint: .bottom
                            )
                        )
                    Circle()
                        .strokeBorder(.white.opacity(0.62), lineWidth: 1.6)
                    Circle()
                        .strokeBorder(.white.opacity(0.18), lineWidth: 1)
                        .padding(diameter * 0.055)

                    VStack(spacing: 3) {
                        if let systemImage {
                            Image(systemName: systemImage)
                                .font(.system(size: diameter * 0.24, weight: .semibold))
                                .accessibilityHidden(true)
                        }
                        Text(title)
                            .font(.system(size: diameter * 0.18, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)
                            .padding(.horizontal, diameter * 0.12)
                    }
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
                }
                .frame(width: diameter, height: diameter)
                .shadow(color: NinjaTheme.ctaDeep(for: tint).opacity(0.55),
                        radius: hovering ? 26 : 18, y: 8)
            }
            .opacity(isEffectivelyEnabled ? 1 : 0.45)
            .scaleEffect(reduceMotion ? 1 : (hovering ? 1.035 : 1))
            .animation(reduceMotion ? nil : MotionTokens.snappy, value: hovering)
        }
        .buttonStyle(.plain)
        .disabled(!isEffectivelyEnabled)
        .onHover { hovering = $0 }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 6).repeatForever(autoreverses: true)) {
                glowPhase = true
            }
        }
        .accessibilityLabel(Text(title))
    }
}

/// Small frosted capability chip (icon + label), as used under hero titles.
struct NinjaChip: View {
    let systemImage: String
    let label: LocalizedStringKey
    var tint: Color = NinjaTheme.accent

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(label)
                .font(.caption.weight(.medium))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .ninjaGlass(in: Capsule(), tier: .pill)
        .accessibilityElement(children: .combine)
    }
}

/// Horizontal scan progress bar that glows in the active page's palette
/// hue. Pass a 0…1 `progress` for determinate scans or `nil` for an
/// indeterminate sliding segment (single-category scans).
struct NinjaGlowScanBar: View {
    var progress: Double?
    var tint: Color
    var width: CGFloat = 300
    var height: CGFloat = 5
    @State private var sliding = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.white.opacity(0.16))
                .frame(width: width, height: height)
            if let progress {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.72), tint],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(height, width * min(max(progress, 0), 1)), height: height)
                    .shadow(color: tint.opacity(0.85), radius: 7)
            } else {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.20), tint, tint.opacity(0.20)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: width * 0.40, height: height)
                    .offset(x: reduceMotion ? width * 0.30 : (sliding ? width * 0.60 : 0))
                    .shadow(color: tint.opacity(0.90), radius: 8)
            }
        }
        .frame(width: width, height: height)
        .onAppear {
            guard progress == nil, !reduceMotion else { return }
            sliding = false
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                sliding = true
            }
        }
    }
}

/// Round icon-only search button that expands into a frosted search field
/// when clicked. Shared by the Uninstaller list header and Performance >
/// Apps & Processes so both pages use the same search affordance.
struct NinjaExpandableSearch: View {
    @Binding var text: String
    let placeholder: LocalizedStringKey
    var fieldIdentifier: String = ""
    var buttonIdentifier: String = ""
    var width: CGFloat = 250
    var height: CGFloat = 34

    @State private var expanded = false
    @State private var didFocus = false
    @State private var focusGuardUntil = Date.distantPast
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.interfaceMotionEnabled) private var motionEnabled

    private var animates: Bool { motionEnabled && !reduceMotion }

    var body: some View {
        Group {
            if expanded {
                field
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
            } else {
                collapsedButton
                    .transition(.opacity.combined(with: .scale(scale: 0.90, anchor: .trailing)))
            }
        }
        .frame(width: expanded ? width : height, height: height, alignment: .trailing)
        .animation(animates ? MotionTokens.snappy : nil, value: expanded)
    }

    private var collapsedButton: some View {
        Button {
            didFocus = false
            focusGuardUntil = Date().addingTimeInterval(1.0)
            withAnimation(animates ? MotionTokens.snappy : nil) { expanded = true }
        } label: {
            Image(systemName: "magnifyingglass")
        }
        .buttonStyle(NinjaIconButtonStyle(diameter: height, fillOpacity: 0.10))
        .help(Text(placeholder))
        .accessibilityLabel(Text(placeholder))
        .accessibilityIdentifier(buttonIdentifier)
    }

    private var field: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.62))
                .accessibilityHidden(true)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.callout)
                .foregroundStyle(.white)
                .focused($focused)
                .accessibilityIdentifier(fieldIdentifier)
                .accessibilityLabel(Text(placeholder))
                .onAppear {
                    // Wait for the expand transition to settle before asking
                    // for first responder, otherwise focus can be lost and the
                    // field would collapse straight back to the round button.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                        guard expanded else { return }
                        focused = true
                    }
                }
                .onExitCommand {
                    if text.isEmpty { collapse() } else { text = "" }
                }
            // Trailing control: clears the query when there is text, or
            // collapses the field back to the round search button when empty.
            Button {
                if text.isEmpty {
                    collapse()
                } else {
                    text = ""
                    focused = true
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.white.opacity(text.isEmpty ? 0.40 : 0.62))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(text.isEmpty ? LocalizedStringKey("Dismiss") : LocalizedStringKey("Clear search")))
            .help(Text(text.isEmpty ? LocalizedStringKey("Dismiss") : LocalizedStringKey("Clear search")))
        }
        .padding(.horizontal, 12)
        .frame(width: width, height: height)
        .ninjaGlass(in: Capsule(), tier: .pill)
        .overlay(
            Capsule().strokeBorder(.white.opacity(focused ? 0.42 : 0), lineWidth: 1)
        )
        .onChange(of: focused) { isFocused in
            if isFocused {
                didFocus = true
            } else if didFocus && Date() >= focusGuardUntil && text.isEmpty && expanded {
                didFocus = false
                withAnimation(animates ? MotionTokens.snappy : nil) { expanded = false }
            }
        }
    }

    private func collapse() {
        withAnimation(animates ? MotionTokens.snappy : nil) { expanded = false }
    }
}

/// Centred Full Disk Access gate shown in place of content that macOS only
/// unlocks once MacNinja has been granted Full Disk Access. Reused anywhere
/// in the app that cannot function without it (Protection > Permissions).
struct NinjaFullDiskAccessRequired: View {
    var title: LocalizedStringKey = "Full Disk Access required"
    var message: LocalizedStringKey = "Give MacNinja Full Disk Access in System Settings to unlock this feature and other protected features in the app."

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.08))
                Circle()
                    .strokeBorder(NinjaTheme.hairline, lineWidth: 1)
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.90))
                    .accessibilityHidden(true)
            }
            .frame(width: 54, height: 54)

            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)

            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.66))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 420)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 48)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("fda.required")
    }
}

/// Sidebar/search icon chip: a small tinted rounded square holding a symbol.
/// Used for selected sidebar rows so each tool carries its own hue.
struct NinjaGlyphTile: View {
    let systemImage: String
    var tint: Color = NinjaTheme.accent
    var size: CGFloat = 26
    var filled: Bool = true

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                .fill(filled ? tint.opacity(0.18) : Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                        .strokeBorder(filled ? tint.opacity(0.35) : Color.clear, lineWidth: 1)
                )
            Image(systemName: systemImage)
                .font(.system(size: size * 0.52, weight: .semibold))
                .foregroundStyle(filled ? tint : Color.secondary)
                .accessibilityHidden(true)
        }
        .frame(width: size, height: size)
    }
}
