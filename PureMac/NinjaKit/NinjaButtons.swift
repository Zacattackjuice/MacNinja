import SwiftUI

// MARK: - MacNinja button system
//
// One shared set of button styles for the whole app so primary/secondary/
// ghost/destructive actions and round icon buttons look identical
// everywhere. Use `.buttonStyle(.ninjaPrimary)`, `.ninjaSecondary`,
// `.ninjaGhost`, `.ninjaDestructive` or `.ninjaIcon(...)` instead of
// ad-hoc padding/background code.

enum NinjaButtonKind {
    case primary, secondary, ghost, destructive
    /// Compact white CTA with dark text (used inside frosted banners,
    /// e.g. the Full Disk Access prompt's "Enable" button).
    case white
}

struct NinjaButtonStyle: ButtonStyle {
    var kind: NinjaButtonKind = .secondary
    var fullWidth = false
    /// Optional fixed height so a button can line up exactly with a
    /// sibling control (e.g. the Apps & Processes search field).
    var fixedHeight: CGFloat? = nil
    /// Optional label size override (default 13pt).
    var fontSize: CGFloat = 13

    func makeBody(configuration: Configuration) -> some View {
        NinjaButtonBody(configuration: configuration, kind: kind, fullWidth: fullWidth, fixedHeight: fixedHeight, fontSize: fontSize)
    }
}

private struct NinjaButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: NinjaButtonKind
    let fullWidth: Bool
    let fixedHeight: CGFloat?
    let fontSize: CGFloat
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: fixedHeight)
            .background {
                if kind == .primary || kind == .secondary || kind == .destructive {
                    ZStack {
                        NinjaBackdropBlur(material: .hudWindow)
                            .opacity(kind == .primary ? 0.56 : 0.44)
                        Rectangle().fill(fill)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(fill)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(strokeStyle, lineWidth: 1)
            )
            .shadow(color: glow, radius: kind == .destructive || kind == .primary ? 10 : 4,
                    y: kind == .destructive || kind == .primary ? 4 : 2)
            .opacity(isEnabled ? 1 : 0.42)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.965 : 1)
            .animation(reduceMotion ? nil : MotionTokens.press, value: configuration.isPressed)
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var horizontalPadding: CGFloat {
        switch kind {
        case .primary: return 16
        case .secondary: return 13
        case .ghost: return 10
        case .destructive: return 14
        case .white: return 12
        }
    }

    private var verticalPadding: CGFloat {
        switch kind {
        case .primary: return 9
        case .secondary: return 8
        case .ghost: return 7
        case .destructive: return 8
        case .white: return 5
        }
    }

    private var foreground: Color {
        switch kind {
        case .primary, .secondary, .ghost: return .white
        case .destructive: return Color(ninjaHex: 0xFFE4E4)
        case .white: return Color(ninjaHex: 0x2A0B4E)
        }
    }

    private var fill: AnyShapeStyle {
        switch kind {
        case .primary:
            // MacNinja's standard primary action: luminous frosted white glass.
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color.white.opacity(configuration.isPressed ? 0.34 : 0.24),
                        Color.white.opacity(configuration.isPressed ? 0.22 : 0.13)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .secondary:
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color.white.opacity(configuration.isPressed ? 0.22 : 0.14),
                        Color.white.opacity(configuration.isPressed ? 0.12 : 0.06)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .ghost:
            return AnyShapeStyle(Color.white.opacity(configuration.isPressed ? 0.14 : 0.05))
        case .destructive:
            // Frosted glass with a refined ruby/crimson tint.
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color(ninjaHex: 0xF87171).opacity(configuration.isPressed ? 0.34 : 0.22),
                        Color(ninjaHex: 0xEF4444).opacity(configuration.isPressed ? 0.22 : 0.12)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .white:
            return AnyShapeStyle(Color.white.opacity(configuration.isPressed ? 0.86 : 1.0))
        }
    }

    private var strokeStyle: LinearGradient {
        switch kind {
        case .primary:
            return LinearGradient(
                colors: [.white.opacity(0.52), .white.opacity(0.16), .white.opacity(0.30)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        case .secondary:
            return LinearGradient(
                colors: [.white.opacity(0.34), .white.opacity(0.10), .white.opacity(0.20)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        case .ghost:
            return LinearGradient(
                colors: [.white.opacity(0.16), .white.opacity(0.06)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        case .destructive:
            return LinearGradient(
                colors: [Color(ninjaHex: 0xFCA5A5).opacity(0.58), Color(ninjaHex: 0xF87171).opacity(0.20)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        case .white:
            return LinearGradient(
                colors: [.white.opacity(0.85), .white.opacity(0.55)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        }
    }

    private var glow: Color {
        switch kind {
        case .primary: return Color.black.opacity(0.22)
        case .secondary: return Color.black.opacity(0.14)
        case .destructive: return Color(ninjaHex: 0xEF4444, alpha: 0.22)
        case .white: return Color.black.opacity(0.20)
        default: return .clear
        }
    }
}

extension ButtonStyle where Self == NinjaButtonStyle {
    static var ninjaPrimary: NinjaButtonStyle { NinjaButtonStyle(kind: .primary) }
    static var ninjaSecondary: NinjaButtonStyle { NinjaButtonStyle(kind: .secondary) }
    static var ninjaGhost: NinjaButtonStyle { NinjaButtonStyle(kind: .ghost) }
    static var ninjaDestructive: NinjaButtonStyle { NinjaButtonStyle(kind: .destructive) }
    static var ninjaWhite: NinjaButtonStyle { NinjaButtonStyle(kind: .white) }
}

/// Round frosted ghost button used for floating window controls
/// (Back, Find a Tool) and compact icon actions.
struct NinjaIconButtonStyle: ButtonStyle {
    var diameter: CGFloat = 34
    var tint: Color = Color(ninjaHex: 0xFFFFFF, alpha: 0.92)
    var fillOpacity: Double = 0.10

    func makeBody(configuration: Configuration) -> some View {
        NinjaIconButtonBody(configuration: configuration, diameter: diameter, tint: tint, fillOpacity: fillOpacity)
    }
}

private struct NinjaIconButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let diameter: CGFloat
    let tint: Color
    let fillOpacity: Double
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .font(.system(size: diameter * 0.35, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: diameter, height: diameter)
            .background {
                ZStack {
                    NinjaBackdropBlur(material: .hudWindow)
                        .opacity(hovering ? 0.62 : 0.48)
                    LinearGradient(
                        colors: [
                            Color.white.opacity(hovering ? fillOpacity + 0.14 : fillOpacity + 0.06),
                            Color.white.opacity(hovering ? fillOpacity + 0.04 : fillOpacity * 0.6)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
                .clipShape(Circle())
            }
            .overlay(
                Circle().strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(hovering ? 0.48 : 0.32), .white.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            )
            .shadow(color: .black.opacity(hovering ? 0.24 : 0.12), radius: hovering ? 12 : 6, y: 3)
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .animation(reduceMotion ? nil : MotionTokens.snappy, value: hovering)
            .animation(reduceMotion ? nil : MotionTokens.press, value: configuration.isPressed)
            .onHover { hovering = $0 }
            .contentShape(Circle())
    }
}

extension ButtonStyle where Self == NinjaIconButtonStyle {
    static var ninjaIcon: NinjaIconButtonStyle { NinjaIconButtonStyle() }
}

/// Inline text/icon button with muted white content. Use this instead of
/// `.borderless` / default buttons so inline actions never inherit the
/// pink accent tint. `.ninjaTextDestructive` keeps a slight red hint for
/// small remove actions, matching the frosted `.ninjaDestructive` button.
struct NinjaTextButtonStyle: ButtonStyle {
    var tint: Color = Color.white.opacity(0.80)
    var hoverTint: Color = Color.white

    func makeBody(configuration: Configuration) -> some View {
        NinjaTextButtonBody(configuration: configuration, tint: tint, hoverTint: hoverTint)
    }
}

private struct NinjaTextButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let tint: Color
    let hoverTint: Color
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .foregroundStyle(hovering && isEnabled ? hoverTint : tint)
            .opacity(isEnabled ? (configuration.isPressed ? 0.65 : 1) : 0.42)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : MotionTokens.snappy, value: hovering)
    }
}

extension ButtonStyle where Self == NinjaTextButtonStyle {
    static var ninjaText: NinjaTextButtonStyle { NinjaTextButtonStyle() }
    static var ninjaTextDestructive: NinjaTextButtonStyle {
        NinjaTextButtonStyle(
            tint: Color(ninjaHex: 0xFCA5A5).opacity(0.92),
            hoverTint: Color(ninjaHex: 0xFECACA)
        )
    }
}

/// Hover-lifting frosted card button used for the Tools hub containers.
struct NinjaCardButtonStyle: ButtonStyle {
    var tint: Color = NinjaTheme.accent

    func makeBody(configuration: Configuration) -> some View {
        NinjaCardButtonBody(configuration: configuration, tint: tint)
    }
}

private struct NinjaCardButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let tint: Color
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                NinjaGlassSurface(
                    shape: shape,
                    tier: hovering ? .elevated : .card,
                    tint: hovering ? tint : nil
                )
            }
            .shadow(color: tint.opacity(hovering ? 0.26 : 0.08), radius: hovering ? 24 : 12, y: hovering ? 10 : 4)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : (hovering && !reduceMotion ? 1.012 : 1))
            .animation(reduceMotion ? nil : MotionTokens.snappy, value: hovering)
            .animation(reduceMotion ? nil : MotionTokens.press, value: configuration.isPressed)
            .onHover { hovering = $0 }
            .contentShape(shape)
    }
}

extension ButtonStyle where Self == NinjaCardButtonStyle {
    static var ninjaCard: NinjaCardButtonStyle { NinjaCardButtonStyle() }
}
