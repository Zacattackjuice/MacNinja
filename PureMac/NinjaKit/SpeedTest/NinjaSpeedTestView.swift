import SwiftUI

// MARK: - Speed Test page (MacNinja My Tools)
//
// Presentation for `NinjaSpeedTestService`: a glowing aurora gauge, three
// metric tiles (ping / download / upload) and a start-stop control. The
// service is owned by the page, so leaving the section stops a running test.

struct NinjaSpeedTestView: View {
    @StateObject private var service = NinjaSpeedTestService()
    @Environment(\.ninjaBackAction) private var backAction
    @Environment(\.interfaceMotionEnabled) private var motionEnabled

    private let cyan = Color(ninjaHex: 0x22D3EE)
    private let violet = Color(ninjaHex: 0x8B5CF6)
    private let pink = Color(ninjaHex: 0xF472B6)

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    heroCard
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: 1040, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, 30)
                .padding(.top, 16)
                .padding(.bottom, 190) // room for the bottom-centred round CTA and its glow
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                // Same signature round CTA placement as Smart Scan's Scan
                // button: bottom-centre of the page, over the canvas.
                NinjaRoundCTA(
                    title: startButtonTitle,
                    tint: AppSection.speedTest.ninjaTint,
                    diameter: 112
                ) {
                    if service.isRunning { service.stop() } else { service.start() }
                }
                .accessibilityIdentifier("speedTest.start")
                .accessibilityLabel(Text(startButtonTitle))
                .padding(.bottom, 10)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .tint(cyan)
        .accessibilityIdentifier("speedTest")
        .onDisappear {
            if service.isRunning { service.stop() }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            if let backAction {
                NinjaBackButton(action: backAction)
            }
            VStack(alignment: .leading, spacing: 5) {
                NinjaPageTitle("Speed Test")
                Text("Measure ping, download and upload against Cloudflare's global edge network.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            if let server = service.serverLabel {
                HStack(spacing: 6) {
                    Image(systemName: "globe.americas.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(verbatim: server)
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(.white.opacity(0.86))
                .padding(.horizontal, 12)
                .frame(height: 30)
                .ninjaGlass(in: Capsule(), tier: .pill, tint: violet)
                .accessibilityIdentifier("speedTest.server")
            }
        }
    }

    // MARK: Hero

    private var displayedGaugeValue: Double? {
        if service.isRunning { return service.liveMbps }
        if service.phase == .finished { return service.downloadMbps }
        return nil
    }

    private var heroCard: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            // Scale the gauge with the card so it stays balanced at any
            // window size, now that the hero fills the whole page.
            let gaugeSide = min(max(210, height * 0.58), min(380, width * 0.46))
            HStack(alignment: .center, spacing: max(24, min(44, width * 0.04))) {
                SpeedTestGauge(
                    valueMbps: displayedGaugeValue,
                    phase: service.phase,
                    animates: motionEnabled
                )
                .frame(width: gaugeSide, height: gaugeSide)

                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(phaseTitle)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white)
                            .accessibilityIdentifier("speedTest.phaseTitle")
                        Text(phaseSubtitle)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.white.opacity(0.68))
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 10) {
                        metricTile(
                            title: "Ping",
                            icon: "dot.radiowaves.left.and.right",
                            value: NinjaSpeedTestFormat.latency(service.latencyMs),
                            unit: "ms",
                            tint: cyan,
                            active: service.phase == .latency,
                            identifier: "speedTest.latency"
                        )
                        metricTile(
                            title: "Download",
                            icon: "arrow.down.circle.fill",
                            value: NinjaSpeedTestFormat.mbps(downloadDisplay),
                            unit: "Mbps",
                            tint: violet,
                            active: service.phase == .download,
                            identifier: "speedTest.download"
                        )
                        metricTile(
                            title: "Upload",
                            icon: "arrow.up.circle.fill",
                            value: NinjaSpeedTestFormat.mbps(uploadDisplay),
                            unit: "Mbps",
                            tint: pink,
                            active: service.phase == .upload,
                            identifier: "speedTest.upload"
                        )
                    }

                    if service.isRunning {
                        liveProgress
                    } else if let error = service.errorMessage {
                        HStack(alignment: .top, spacing: 7) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color(ninjaHex: 0xFF8A8A))
                                .padding(.top, 1)
                            Text(verbatim: error)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white.opacity(0.86))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(ninjaHex: 0xFF6B6B).opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color(ninjaHex: 0xFF6B6B).opacity(0.28), lineWidth: 1)
                        )
                        .accessibilityIdentifier("speedTest.error")
                    } else if service.phase == .finished {
                        Label("Results saved for this session. Run the test again any time.", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(ninjaHex: 0x34D399))
                            .accessibilityIdentifier("speedTest.complete")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 26)
            .frame(width: width, height: height, alignment: .center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ninjaGlass(cornerRadius: 22, tier: .card, tint: violet)
        .overlay(alignment: .topLeading) {
            // Soft aurora bloom behind the gauge, clipped by the card shape.
            Circle()
                .fill(
                    RadialGradient(
                        colors: [cyan.opacity(0.22), pink.opacity(0.10), .clear],
                        center: .center,
                        startRadius: 0,
                        endRadius: 170
                    )
                )
                .frame(width: 340, height: 340)
                .offset(x: -70, y: -80)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var downloadDisplay: Double? {
        if service.phase == .download { return service.liveMbps > 0 ? service.liveMbps : nil }
        return service.downloadMbps
    }

    private var uploadDisplay: Double? {
        if service.phase == .upload { return service.liveMbps > 0 ? service.liveMbps : nil }
        return service.uploadMbps
    }

    private var startButtonTitle: LocalizedStringKey {
        if service.isRunning { return "Stop" }
        switch service.phase {
        case .finished: return "Test Again"
        case .failed: return "Try Again"
        default: return "Start"
        }
    }

    private var phaseTitle: LocalizedStringKey {
        switch service.phase {
        case .idle: return "Ready to test"
        case .latency: return "Checking latency…"
        case .download: return "Testing download…"
        case .upload: return "Testing upload…"
        case .finished: return "Test complete"
        case .failed: return "Test failed"
        }
    }

    private var phaseSubtitle: LocalizedStringKey {
        switch service.phase {
        case .idle: return "Find out how fast your connection really is — takes a few seconds."
        case .latency: return "Sending a few tiny requests to locate the nearest Cloudflare edge."
        case .download: return "Streaming data from Cloudflare to measure how fast you receive."
        case .upload: return "Sending data to Cloudflare to measure how fast you send."
        case .finished: return "These are the speeds this Mac measured on its current connection."
        case .failed: return "The test could not be completed. Check your connection and try again."
        }
    }

    private var liveProgress: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.10))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [cyan, violet, pink],
                                startPoint: .leading, endPoint: .trailing
                            )
                        )
                        .frame(width: max(6, geometry.size.width * min(1, max(0.02, service.liveProgress))))
                }
            }
            .frame(height: 5)

            HStack(spacing: 8) {
                Text(verbatim: "\(NinjaSpeedTestFormat.mbps(service.liveMbps)) Mbps")
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.92))
                Spacer(minLength: 8)
                Text(verbatim: liveDataText)
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.58))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("speedTest.live")
    }

    private var liveDataText: String {
        if service.liveTotalBytes > 0 {
            return "\(NinjaSpeedTestFormat.megabytes(service.liveBytes)) of \(NinjaSpeedTestFormat.megabytes(service.liveTotalBytes))"
        }
        return NinjaSpeedTestFormat.megabytes(service.liveBytes)
    }

    private func metricTile(
        title: LocalizedStringKey,
        icon: String,
        value: String,
        unit: String,
        tint: Color,
        active: Bool,
        identifier: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: value)
                    .font(.system(size: 21, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(verbatim: unit)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color.white.opacity(active ? 0.15 : 0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(active ? tint.opacity(0.62) : Color.white.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: active ? tint.opacity(0.28) : .clear, radius: 10, y: 3)
        .animation(animates ? MotionTokens.snappy : nil, value: active)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    private var animates: Bool { motionEnabled }
}

// MARK: - Gauge

private struct SpeedTestGauge: View {
    let valueMbps: Double?
    let phase: NinjaSpeedTestPhase
    let animates: Bool

    private let cyan = Color(ninjaHex: 0x22D3EE)
    private let indigo = Color(ninjaHex: 0x818CF8)
    private let violet = Color(ninjaHex: 0xC084FC)
    private let pink = Color(ninjaHex: 0xF472B6)

    private var fraction: Double {
        NinjaSpeedTestFormat.gaugeFraction(mbps: valueMbps)
    }

    private var valueText: String {
        if let valueMbps, valueMbps > 0 { return NinjaSpeedTestFormat.mbps(valueMbps) }
        return "—"
    }

    private var phaseLabel: LocalizedStringKey {
        switch phase {
        case .idle: return "Ready"
        case .latency: return "Ping"
        case .download: return "Download"
        case .upload: return "Upload"
        case .finished: return "Download"
        case .failed: return "Failed"
        }
    }

    var body: some View {
        GeometryReader { geo in
            // Every dimension is expressed relative to a 232pt design size so
            // the gauge (arc, ticks, glow, typography) scales cleanly when the
            // hero card stretches to fill the page.
            let side = min(geo.size.width, geo.size.height)
            let u = max(side / 232.0, 0.5)
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(ninjaHex: 0x1E1B6B).opacity(0.55), Color.clear],
                            center: .center, startRadius: 20 * u, endRadius: 118 * u
                        )
                    )
                    .padding(18 * u)
                    .accessibilityHidden(true)

                // Track: 270° arc with a gap at the bottom.
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(Color.white.opacity(0.10), style: StrokeStyle(lineWidth: 15 * u, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .padding(16 * u)

                Circle()
                    .trim(from: 0, to: 0.75 * fraction)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [cyan, indigo, violet, pink, cyan]),
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 15 * u, lineCap: .round)
                    )
                    .rotationEffect(.degrees(135))
                    .padding(16 * u)
                    .shadow(color: violet.opacity(0.55), radius: 10 * u)
                    .shadow(color: cyan.opacity(0.35), radius: 4 * u)
                    .opacity(fraction > 0.001 ? 1 : 0)
                    .animation(animates ? .easeOut(duration: 0.24) : nil, value: fraction)

                // Tick marks around the arc for a precision-instrument feel.
                ForEach(0..<13, id: \.self) { index in
                    Capsule()
                        .fill(Color.white.opacity(index == 0 || index == 12 ? 0.30 : 0.14))
                        .frame(width: 2 * u, height: 6 * u)
                        .offset(y: -98 * u)
                        .rotationEffect(.degrees(-135 + Double(index) * (270.0 / 12.0)))
                }
                .accessibilityHidden(true)

                VStack(spacing: 2 * u) {
                    Text(verbatim: valueText)
                        .font(.system(size: 46 * u, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .frame(maxWidth: 150 * u)
                        .accessibilityIdentifier("speedTest.gaugeValue")
                    Text("Mbps")
                        .font(.system(size: 11.5 * u, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.58))
                    Text(phaseLabel)
                        .font(.system(size: 10.5 * u, weight: .bold))
                        .foregroundStyle(.white.opacity(0.86))
                        .padding(.horizontal, 9 * u)
                        .padding(.vertical, 3 * u)
                        .background(Color.white.opacity(0.12), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                        .padding(.top, 4 * u)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Speed test gauge"))
        .accessibilityValue(Text(verbatim: "\(valueText) Mbps"))
    }
}
