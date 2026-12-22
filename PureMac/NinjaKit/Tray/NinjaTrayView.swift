import AppKit
import SwiftUI

// MARK: - Menu-bar tray panel (MacNinja)
//
// System tray that slides out from the right edge of the
// screen when the menu-bar item is clicked. Every card is fed by
// `NinjaTrayTelemetry` (SystemMonitor + IOKit battery + getifaddrs network +
// ProcessResourceMonitor for memory-hungry apps + the Schedule defaults).

struct NinjaTrayView: View {
    @ObservedObject var telemetry: NinjaTrayTelemetry
    @ObservedObject private var attentionCenter = NinjaAttentionCenter.shared
    let onOpenSection: (AppSection?) -> Void
    let onDismiss: () -> Void
    let onQuit: () -> Void

    @StateObject private var cardPreferences = NinjaTrayCardPreferences()
    @State private var quitNote: String?

    /// Tray button label size: 11pt (2pt larger than the original 9pt).
    private let trayButtonFont: CGFloat = 11

    private let cyan = Color(ninjaHex: 0x67E8F9)
    private let violet = Color(ninjaHex: 0xC084FC)
    private let pink = Color(ninjaHex: 0xF472B6)
    private let amber = Color(ninjaHex: 0xFBBF24)
    private let emerald = Color(ninjaHex: 0x34D399)
    private let ruby = Color(ninjaHex: 0xFF6B6B)

    var body: some View {
        ZStack {
            NinjaTrayBackdrop()

            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 16)
                    .padding(.top, 15)
                    .padding(.bottom, 11)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 12) {
                        if cardPreferences.visible.isEmpty {
                            emptyCardsView
                        } else {
                            if cardPreferences.isVisible(.attention) {
                                TrayAttentionCard(
                                    apps: attentionCenter.blockedApps,
                                    amber: amber,
                                    emerald: emerald,
                                    ruby: ruby,
                                    buttonFontSize: trayButtonFont,
                                    onReview: { _ in
                                        onDismiss()
                                        NinjaSecurityAttention.openSecuritySettings()
                                    }
                                )
                            }

                            // Storage + Battery share a row and stretch to equal height.
                            if cardPreferences.isVisible(.storage) || cardPreferences.isVisible(.battery) {
                                HStack(alignment: .top, spacing: 12) {
                                    if cardPreferences.isVisible(.storage) {
                                        TrayStorageCard(
                                            used: telemetry.diskUsed,
                                            total: telemetry.diskTotal,
                                            free: telemetry.diskFree,
                                            fraction: telemetry.diskUsedFraction,
                                            tint: cyan,
                                            buttonFontSize: trayButtonFont,
                                            onClean: { onOpenSection(.cleaning(.systemJunk)) }
                                        )
                                        .frame(maxHeight: .infinity, alignment: .topLeading)
                                    }

                                    if cardPreferences.isVisible(.battery) {
                                        TrayBatteryCard(info: telemetry.battery, tint: emerald, amber: amber, ruby: ruby)
                                            .frame(maxHeight: .infinity, alignment: .topLeading)
                                    }
                                }
                                .fixedSize(horizontal: false, vertical: true)
                            }

                            if cardPreferences.isVisible(.memory) {
                                TrayMemoryCard(
                                    used: telemetry.memoryUsed,
                                    total: telemetry.memoryTotal,
                                    fraction: telemetry.memoryFraction,
                                    pressure: telemetry.memoryPressureLabel,
                                    apps: telemetry.topMemoryApps,
                                    totalFreeable: telemetry.topAppsMemory,
                                    isMeasuring: telemetry.topMemoryApps.isEmpty && telemetry.processMonitor.isWarmingUp,
                                    tint: violet,
                                    emerald: emerald,
                                    amber: amber,
                                    ruby: ruby,
                                    buttonFontSize: trayButtonFont,
                                    iconProvider: { telemetry.processMonitor.icon(for: $0) },
                                    onQuit: { app in
                                        let asked = telemetry.quitApp(app)
                                        withAnimation(.easeOut(duration: 0.2)) {
                                            quitNote = asked ? "Asked \(app.name) to quit." : "Couldn't ask \(app.name) to quit."
                                        }
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                                            withAnimation(.easeOut(duration: 0.2)) { quitNote = nil }
                                        }
                                    }
                                )
                            }

                            if cardPreferences.isVisible(.cpu) || cardPreferences.isVisible(.wifi) {
                                HStack(alignment: .top, spacing: 12) {
                                    if cardPreferences.isVisible(.cpu) {
                                        TrayCPUCard(
                                            usage: telemetry.cpuUsage,
                                            chipName: telemetry.cpuName,
                                            cores: telemetry.coreCount,
                                            tint: amber,
                                            accent: pink
                                        )
                                        .frame(maxHeight: .infinity, alignment: .topLeading)
                                    }

                                    if cardPreferences.isVisible(.wifi) {
                                        TrayNetworkCard(
                                            rate: telemetry.networkRate,
                                            tint: emerald,
                                            uploadTint: violet,
                                            buttonFontSize: trayButtonFont,
                                            onSpeedTest: { onOpenSection(.speedTest) }
                                        )
                                        .frame(maxHeight: .infinity, alignment: .topLeading)
                                    }
                                }
                                .fixedSize(horizontal: false, vertical: true)
                            }

                            if cardPreferences.isVisible(.ports) {
                                TrayPortsCard(
                                    bindings: telemetry.ports,
                                    isLoading: telemetry.isLoadingPorts,
                                    tint: Color(ninjaHex: 0x67E8F9),
                                    buttonFontSize: trayButtonFont,
                                    onOpenPorts: { onOpenSection(.ports) }
                                )
                            }

                            if cardPreferences.isVisible(.schedule) {
                                TrayScheduleCard(
                                    schedule: telemetry.schedule,
                                    tint: amber,
                                    buttonFontSize: trayButtonFont,
                                    onOpenSchedule: { onOpenSection(.schedule) }
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
                }

                footer
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 14)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(NinjaTheme.glassBorder, lineWidth: 1)
                .allowsHitTesting(false)
        )
        .environment(\.colorScheme, .dark)
        .onAppear {
            telemetry.clearQuitMessage()
            cardPreferences.reload()
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)) { _ in
            cardPreferences.reload()
        }
    }

    // MARK: All cards hidden

    private var emptyCardsView: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.3.group")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(violet)
                    .accessibilityHidden(true)
                Text("All cards are hidden")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
            }
            Text("Turn cards back on in Settings → Tray to see them here.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.60))
                .fixedSize(horizontal: false, vertical: true)
            Button {
                onOpenSection(.settings)
            } label: {
                Text("Open Settings")
            }
            .buttonStyle(NinjaButtonStyle(kind: .secondary, fullWidth: true, fixedHeight: 32, fontSize: trayButtonFont))
            .accessibilityIdentifier("tray.empty.openSettings")
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .trayCard(tint: violet)
        .accessibilityIdentifier("tray.cards.empty")
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            NinjaBrandMark(size: 30, glows: true)
            VStack(alignment: .leading, spacing: 1) {
                Text("MacNinja")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("tray.title")
                Text("System Monitor")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer(minLength: 8)
            healthPill
        }
    }

    private var healthTone: Color {
        switch telemetry.health.level {
        case .excellent, .good: return emerald
        case .fair: return amber
        case .attention: return ruby
        }
    }

    private var healthPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(healthTone)
                .frame(width: 7, height: 7)
                .shadow(color: healthTone.opacity(0.8), radius: 3)
                .accessibilityHidden(true)
            Text("Mac Health:")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.72))
            Text(telemetry.health.title)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 11)
        .frame(height: 30)
        .ninjaGlass(in: Capsule(), tier: .pill, tint: healthTone)
        .help(Text("Health score \(telemetry.health.score) of 100"))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Mac Health: \(telemetry.health.title)"))
        .accessibilityIdentifier("tray.health")
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Button {
                onOpenSection(nil)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "house.fill")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Open MacNinja")
                }
            }
            .buttonStyle(NinjaButtonStyle(kind: .secondary, fullWidth: true, fixedHeight: 36, fontSize: trayButtonFont))
            .accessibilityIdentifier("tray.openApp")

            Button {
                onOpenSection(.settings)
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 12.5, weight: .semibold))
            }
            .buttonStyle(NinjaIconButtonStyle(diameter: 36, fillOpacity: 0.10))
            .help(Text("Settings"))
            .accessibilityLabel(Text("Settings"))
            .accessibilityIdentifier("tray.settings")

            Button {
                onQuit()
            } label: {
                Text("Quit")
            }
            .buttonStyle(NinjaButtonStyle(kind: .secondary, fixedHeight: 36, fontSize: trayButtonFont))
            .accessibilityIdentifier("tray.quit")
        }
    }
}

// MARK: - Backdrop

struct NinjaTrayBackdrop: View {
    var body: some View {
        ZStack {
            NinjaBackdropBlur(material: .hudWindow)
            LinearGradient(
                colors: [
                    Color(ninjaHex: 0x1B0D48).opacity(0.84),
                    Color(ninjaHex: 0x0B0622).opacity(0.90),
                    Color(ninjaHex: 0x150A36).opacity(0.86),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [Color(ninjaHex: 0x8B5CF6).opacity(0.30), .clear],
                center: .topLeading, startRadius: 10, endRadius: 360
            )
            RadialGradient(
                colors: [Color(ninjaHex: 0x22D3EE).opacity(0.16), .clear],
                center: .bottomTrailing, startRadius: 10, endRadius: 330
            )
        }
        .ignoresSafeArea()
    }
}

// MARK: - Shared card chrome

private struct TrayCardHeader: View {
    let icon: String
    let title: LocalizedStringKey
    let tint: Color
    var trailing: AnyView? = nil

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 16, height: 18)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.94))
            Spacer(minLength: 6)
            if let trailing {
                trailing
            }
        }
    }
}

private struct TrayMeterBar: View {
    let fraction: Double
    let colors: [Color]

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.11))
                Capsule()
                    .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(4, geometry.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// Lighter, quieter tray card surface: more white glass, only a whisper of
/// the section hue so the panel feels airy instead of saturated.
private struct TrayCardSurface: View {
    var tint: Color? = nil

    var body: some View {
        ZStack {
            NinjaBackdropBlur(material: .hudWindow)
                .opacity(0.06)
            // 2% card fill: a barely-there lift so the panel backdrop shows
            // through while the border keeps each card readable.
            Color.white.opacity(0.02)
            if let tint {
                LinearGradient(
                    colors: [tint.opacity(0.02), tint.opacity(0.0)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.22), location: 0.0),
                            .init(color: .white.opacity(0.07), location: 0.45),
                            .init(color: .white.opacity(0.14), location: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
    }
}

private extension View {
    func trayCard(tint: Color? = nil) -> some View {
        background(TrayCardSurface(tint: tint))
    }
}

private struct TraySmallTag: View {
    let title: LocalizedStringKey
    let tint: Color

    var body: some View {
        Text(title)
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(0.16), in: Capsule())
            .overlay(Capsule().strokeBorder(tint.opacity(0.30), lineWidth: 0.8))
    }
}

// MARK: - Storage

private struct TrayStorageCard: View {
    let used: Int64
    let total: Int64
    let free: Int64
    let fraction: Double
    let tint: Color
    let buttonFontSize: CGFloat
    let onClean: () -> Void

    private var percentUsed: Int { Int((fraction * 100).rounded()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TrayCardHeader(
                icon: "internaldrive.fill",
                title: "Storage",
                tint: tint,
                trailing: AnyView(
                    Text(verbatim: "\(percentUsed)% used")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.55))
                )
            )

            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: NinjaTrayFormat.bytes(free))
                    .font(.system(size: 21, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityIdentifier("tray.storage.free")
                Text(verbatim: "free of \(NinjaTrayFormat.bytes(total))")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.58))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            TrayMeterBar(fraction: fraction, colors: [tint, Color(ninjaHex: 0x818CF8), Color(ninjaHex: 0xF472B6)])

            Text(verbatim: "\(NinjaTrayFormat.bytes(used)) used")
                .font(.system(size: 10.5).monospacedDigit())
                .foregroundStyle(.white.opacity(0.52))
                .lineLimit(1)

            Spacer(minLength: 2)

            Button(action: onClean) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Free Up Space")
                }
            }
            .buttonStyle(NinjaButtonStyle(kind: .secondary, fullWidth: true, fixedHeight: 32, fontSize: buttonFontSize))
            .accessibilityIdentifier("tray.storage.clean")
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .trayCard(tint: tint)
        .accessibilityIdentifier("tray.card.storage")
    }
}

// MARK: - Battery

private struct TrayBatteryCard: View {
    let info: NinjaBatteryInfo
    let tint: Color
    let amber: Color
    let ruby: Color

    private var batterySymbol: String {
        switch info.percent {
        case 88...: return "battery.100"
        case 63..<88: return "battery.75"
        case 38..<63: return "battery.50"
        case 13..<38: return "battery.25"
        default: return "battery.0"
        }
    }

    private var tone: Color {
        if info.hasBattery, info.percent <= 15, !info.isPluggedIn { return ruby }
        return tint
    }

    private var statusText: LocalizedStringKey {
        if !info.hasBattery { return "No battery" }
        if info.isCharging { return "Charging" }
        if info.isCharged { return "Fully charged" }
        if info.isPluggedIn { return "Plugged in" }
        return "On battery"
    }

    private var timeText: String {
        guard info.hasBattery else { return "This Mac runs on wall power." }
        if info.isCharging {
            if let minutes = info.minutesRemaining { return "Full in \(NinjaTrayFormat.duration(minutes: minutes))" }
            return "Charging"
        }
        if info.isCharged { return "Ready to unplug" }
        if info.isPluggedIn { return "Not charging" }
        if let minutes = info.minutesRemaining { return "\(NinjaTrayFormat.duration(minutes: minutes)) remaining" }
        return "Estimating time remaining…"
    }

    private var healthTone: Color {
        info.conditionLabel == "Good" ? tint : amber
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TrayCardHeader(
                icon: info.hasBattery ? batterySymbol : "powerplug.fill",
                title: "Battery",
                tint: tone,
                trailing: info.isCharging
                    ? AnyView(Image(systemName: "bolt.fill").font(.system(size: 10.5, weight: .bold)).foregroundStyle(amber))
                    : nil
            )

            if info.hasBattery {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(verbatim: "\(info.percent)%")
                            .font(.system(size: 21, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                            .accessibilityIdentifier("tray.battery.percent")
                        Text(statusText)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                    }
                    Text(verbatim: timeText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.80))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                TrayMeterBar(fraction: Double(info.percent) / 100, colors: [tone, tone.opacity(0.6)])
                    .padding(.vertical, 1)

                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("Battery health")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.60))
                        Spacer(minLength: 4)
                        TraySmallTag(title: LocalizedStringKey(info.conditionLabel), tint: healthTone)
                    }
                    Text(verbatim: info.healthDetail)
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .accessibilityIdentifier("tray.battery.health")
                    if let health = info.healthPercent {
                        TrayMeterBar(fraction: Double(health) / 100, colors: [healthTone, healthTone.opacity(0.55)])
                    }
                }
            } else {
                Text(verbatim: "—")
                    .font(.system(size: 21, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text("No battery detected. This Mac is running on wall power.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.62))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .trayCard(tint: tone)
        .accessibilityIdentifier("tray.card.battery")
    }
}

// MARK: - Memory + app suggestions

private struct TrayMemoryCard: View {
    let used: Int64
    let total: Int64
    let fraction: Double
    let pressure: String
    let apps: [ProcessResourceConsumer]
    let totalFreeable: Int64
    let isMeasuring: Bool
    let tint: Color
    let emerald: Color
    let amber: Color
    let ruby: Color
    let buttonFontSize: CGFloat
    let iconProvider: (ProcessResourceConsumer) -> NSImage?
    let onQuit: (ProcessResourceConsumer) -> Void

    private var pressureTone: Color {
        switch pressure {
        case "Comfortable": return emerald
        case "Moderate": return amber
        default: return ruby
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            TrayCardHeader(
                icon: "memorychip.fill",
                title: "Memory",
                tint: tint,
                trailing: AnyView(
                    TraySmallTag(title: LocalizedStringKey(pressure), tint: pressureTone)
                        .accessibilityIdentifier("tray.memory.pressure")
                )
            )

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: NinjaTrayFormat.bytes(used))
                    .font(.system(size: 21, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("tray.memory.used")
                Text(verbatim: "of \(NinjaTrayFormat.bytes(total)) used")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.58))
                Spacer(minLength: 6)
                Text(verbatim: "\(Int((fraction * 100).rounded()))%")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.72))
            }

            TrayMeterBar(fraction: fraction, colors: [tint, Color(ninjaHex: 0xF472B6)])

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

            HStack(spacing: 6) {
                Text("Apps using the most memory")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.76))
                Spacer(minLength: 6)
                if totalFreeable > 0 {
                    Text(verbatim: "Up to \(NinjaTrayFormat.bytes(totalFreeable)) freeable")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.56))
                }
            }

            if apps.isEmpty {
                HStack(spacing: 7) {
                    if isMeasuring { ProgressView().controlSize(.mini) }
                    Text(isMeasuring ? "Measuring memory use…" : "No memory-hungry apps right now.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
            } else {
                VStack(spacing: 6) {
                    ForEach(apps.prefix(3)) { app in
                        appRow(app)
                    }
                }
            }

        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .trayCard(tint: tint)
        .accessibilityIdentifier("tray.card.memory")
    }

    private func appRow(_ app: ProcessResourceConsumer) -> some View {
        HStack(spacing: 8) {
            appIcon(app)
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: app.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                Text(verbatim: NinjaTrayFormat.bytes(Int64(app.residentBytes)))
                    .font(.system(size: 9.5).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.50))
            }
            Spacer(minLength: 6)
            Button {
                onQuit(app)
            } label: {
                Text("Quit")
            }
            .buttonStyle(NinjaButtonStyle(kind: .ghost, fixedHeight: 26, fontSize: buttonFontSize))
            .help(Text("Quit \(app.name)"))
            .accessibilityLabel(Text("Quit \(app.name)"))
            .accessibilityIdentifier("tray.memory.quit.\(app.name)")
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func appIcon(_ app: ProcessResourceConsumer) -> some View {
        if let image = iconProvider(app) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .accessibilityHidden(true)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(tint.opacity(0.24))
                Text(verbatim: String(app.name.prefix(1)).uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.86))
            }
            .accessibilityHidden(true)
        }
    }
}

// MARK: - CPU

private struct TrayCPUCard: View {
    let usage: Double
    let chipName: String
    let cores: Int
    let tint: Color
    let accent: Color

    private var percent: Int { Int((min(1, max(0, usage)) * 100).rounded()) }

    private var loadLabel: LocalizedStringKey {
        switch usage {
        case ..<0.25: return "Light load"
        case ..<0.60: return "Moderate load"
        case ..<0.85: return "Heavy load"
        default: return "Under pressure"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TrayCardHeader(
                icon: "cpu.fill",
                title: "CPU",
                tint: tint,
                trailing: AnyView(
                    Text(verbatim: "\(cores) cores")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.55))
                )
            )

            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(verbatim: "\(percent)%")
                    .font(.system(size: 21, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("tray.cpu.percent")
                Text(loadLabel)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.58))
                    .lineLimit(1)
            }

            TrayMeterBar(fraction: usage, colors: [tint, accent])

            Text(verbatim: chipName)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.70))
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Spacer(minLength: 0)
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .trayCard(tint: tint)
        .accessibilityIdentifier("tray.card.cpu")
    }
}

// MARK: - Wi-Fi / network

private struct TrayNetworkCard: View {
    let rate: NinjaNetworkRate?
    let tint: Color
    let uploadTint: Color
    let buttonFontSize: CGFloat
    let onSpeedTest: () -> Void

    private var available: Bool { rate?.available == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TrayCardHeader(
                icon: available ? "wifi" : "wifi.slash",
                title: "Wi-Fi",
                tint: available ? tint : .white.opacity(0.55),
                trailing: AnyView(
                    Text(verbatim: rate?.interface ?? "—")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.50))
                )
            )

            HStack(spacing: 8) {
                rateColumn(
                    title: "Download",
                    icon: "arrow.down",
                    value: rateText(rate?.downloadBytesPerSecond),
                    tone: tint,
                    identifier: "tray.wifi.download"
                )
                Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1, height: 30)
                rateColumn(
                    title: "Upload",
                    icon: "arrow.up",
                    value: rateText(rate?.uploadBytesPerSecond),
                    tone: uploadTint,
                    identifier: "tray.wifi.upload"
                )
            }

            if !available {
                Text("No active network interface")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.48))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }

            Spacer(minLength: 2)

            Button(action: onSpeedTest) {
                HStack(spacing: 6) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("Speed Test")
                }
            }
            .buttonStyle(NinjaButtonStyle(kind: .secondary, fullWidth: true, fixedHeight: 32, fontSize: buttonFontSize))
            .accessibilityIdentifier("tray.speedTest")
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .trayCard(tint: available ? tint : nil)
        .accessibilityIdentifier("tray.card.wifi")
    }

    private func rateText(_ value: Double?) -> String {
        guard available, let value else { return "—" }
        return NinjaTrayFormat.rate(bytesPerSecond: value)
    }

    private func rateColumn(title: LocalizedStringKey, icon: String, value: String, tone: Color, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(tone)
                Text(title)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            Text(verbatim: value)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .accessibilityIdentifier(identifier)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Schedule

private struct TrayScheduleCard: View {
    let schedule: NinjaTraySchedule
    let tint: Color
    let buttonFontSize: CGFloat
    let onOpenSchedule: () -> Void

    private var subtitle: String {
        if !schedule.isEnabled {
            return "Run Smart Scans automatically."
        }
        let interval = Bundle.main.localizedString(forKey: schedule.intervalTitle, value: schedule.intervalTitle, table: nil)
        if let next = schedule.nextRun {
            return "\(interval) · Next \(next.formatted(date: .abbreviated, time: .shortened))"
        }
        return "\(interval) · Scheduled"
    }

    private var lastRunText: String? {
        guard schedule.isEnabled, let last = schedule.lastRun else { return nil }
        return "Last run \(last.formatted(date: .abbreviated, time: .shortened))"
    }

    var body: some View {
        HStack(alignment: .center, spacing: 11) {
            Image(systemName: schedule.isEnabled ? "calendar.badge.clock" : "calendar.badge.plus")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(schedule.isEnabled ? "Scheduled scans are on" : "No scan scheduled yet")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
                    .accessibilityIdentifier("tray.schedule.title")
                Text(verbatim: subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.58))
                    .fixedSize(horizontal: false, vertical: true)
                if let lastRunText {
                    Text(verbatim: lastRunText)
                        .font(.system(size: 9.5).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.42))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onOpenSchedule) {
                Text(schedule.isEnabled ? "Open Schedule" : "Set Up")
            }
            .buttonStyle(NinjaButtonStyle(kind: .secondary, fixedHeight: 30, fontSize: buttonFontSize))
            .accessibilityIdentifier("tray.schedule.action")
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .trayCard(tint: tint)
        .accessibilityIdentifier("tray.card.schedule")
    }
}

// MARK: - Needs attention

private struct TrayAttentionCard: View {
    let apps: [NinjaBlockedApp]
    let amber: Color
    let emerald: Color
    let ruby: Color
    let buttonFontSize: CGFloat
    let onReview: (NinjaBlockedApp) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            TrayCardHeader(
                icon: apps.isEmpty ? "checkmark.shield.fill" : "exclamationmark.triangle.fill",
                title: "Needs attention",
                tint: apps.isEmpty ? emerald : amber,
                trailing: apps.isEmpty ? nil : AnyView(
                    Text(verbatim: "\(apps.count) item\(apps.count == 1 ? "" : "s")")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .foregroundStyle(ruby)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(ruby.opacity(0.16), in: Capsule())
                        .overlay(Capsule().strokeBorder(ruby.opacity(0.30), lineWidth: 0.8))
                )
            )

            if apps.isEmpty {
                Text("Nothing needs attention right now.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 7) {
                    ForEach(apps.prefix(4)) { app in
                        row(app)
                    }
                }
                if apps.count > 4 {
                    Text(verbatim: "+\(apps.count - 4) more waiting for approval")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.48))
                }
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .trayCard(tint: apps.isEmpty ? emerald : amber)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tray.card.attention")
    }

    private func row(_ app: NinjaBlockedApp) -> some View {
        HStack(spacing: 8) {
            appIcon(app)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: app.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.94))
                    .lineLimit(1)
                Text("Requires approval in Privacy & Security → Security")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            Button {
                onReview(app)
            } label: {
                Text("Review")
            }
            .buttonStyle(NinjaButtonStyle(kind: .ghost, fixedHeight: 26, fontSize: buttonFontSize))
            .help(Text("Open Privacy & Security settings"))
            .accessibilityLabel(Text(verbatim: "Review \(app.name)"))
            .accessibilityIdentifier("tray.attention.review.\(app.name)")
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 3)
    }

    private func appIcon(_ app: NinjaBlockedApp) -> some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .accessibilityHidden(true)
    }
}

// MARK: - Open ports

private struct TrayPortsCard: View {
    let bindings: [NinjaPortBinding]
    let isLoading: Bool
    let tint: Color
    let buttonFontSize: CGFloat
    let onOpenPorts: () -> Void

    private let udpTint = Color(ninjaHex: 0xF472B6)

    private var portCount: Int {
        Set(bindings.map(\.port)).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TrayCardHeader(
                icon: "server.rack",
                title: "Open Ports",
                tint: tint,
                trailing: AnyView(
                    Text(verbatim: isLoading && bindings.isEmpty ? "Scanning…" : "\(portCount) in use")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.55))
                )
            )

            if bindings.isEmpty {
                HStack(spacing: 7) {
                    if isLoading { ProgressView().controlSize(.mini) }
                    Text(isLoading ? "Scanning open ports…" : "No open ports found right now.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            } else {
                VStack(spacing: 5) {
                    ForEach(bindings.prefix(3)) { binding in
                        row(binding)
                    }
                }
                if bindings.count > 3 {
                    Text(verbatim: "+\(bindings.count - 3) more socket\(bindings.count - 3 == 1 ? "" : "s")")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.48))
                }
            }

            Spacer(minLength: 2)

            Button(action: onOpenPorts) {
                HStack(spacing: 6) {
                    Image(systemName: "server.rack")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("View Ports")
                }
            }
            .buttonStyle(NinjaButtonStyle(kind: .secondary, fullWidth: true, fixedHeight: 32, fontSize: buttonFontSize))
            .accessibilityIdentifier("tray.ports.view")
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .trayCard(tint: tint)
        .accessibilityIdentifier("tray.card.ports")
    }

    private func row(_ binding: NinjaPortBinding) -> some View {
        let transportTint = binding.transport == .tcp ? tint : udpTint
        return HStack(spacing: 7) {
            Text(verbatim: "\(binding.port)")
                .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white.opacity(0.94))
                .frame(minWidth: 42, alignment: .leading)
            Text(binding.transport.rawValue)
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(transportTint)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(transportTint.opacity(0.15), in: Capsule())
                .overlay(Capsule().strokeBorder(transportTint.opacity(0.28), lineWidth: 0.8))
            Text(verbatim: binding.processName)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.90))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            addressView(binding)
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 3)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tray.ports.row.\(binding.port).\(binding.transport.rawValue.lowercased()).\(binding.pid).\(binding.family.lowercased())")
    }

    @ViewBuilder
    private func addressView(_ binding: NinjaPortBinding) -> some View {
        if let url = NinjaPortURLBuilder.browserURL(for: binding) {
            Button {
                NSWorkspace.shared.open(url)
            } label: {
                HStack(spacing: 3) {
                    Text(verbatim: binding.address)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(tint.opacity(0.95))
                        .underline()
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(tint.opacity(0.85))
                }
            }
            .buttonStyle(.plain)
            .help(Text("Open in browser"))
            .accessibilityLabel(Text(verbatim: "Open \(binding.address):\(binding.port) in browser"))
            .accessibilityIdentifier("tray.ports.browser.\(binding.port).\(binding.transport.rawValue.lowercased()).\(binding.pid)")
        } else {
            Text(verbatim: binding.address == "*" ? "all interfaces" : binding.address)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}
