import AppKit
import Charts
import SwiftUI

struct PerformanceView: View {
    private enum LoadState {
        case idle
        case loading
        case loaded(PerformanceInspection)
        case failed(String)
    }

    private enum PerformanceTab: String, CaseIterable, Identifiable {
        case systemMonitor = "System Monitor"
        case appsProcesses = "Apps & Processes"
        case startupBackground = "Startup & Background"

        var id: Self { self }

        var systemImage: String {
            switch self {
            case .systemMonitor: return "chart.bar.fill"
            case .appsProcesses: return "list.bullet.rectangle.fill"
            case .startupBackground: return "power.circle.fill"
            }
        }
    }

    private let monitor = SystemMonitor.shared
    @State private var state: LoadState = .idle
    @State private var monitorOwner = UUID()
    @State private var pageIsVisible = false
    @State private var appIsActive = NSApplication.shared.isActive
    @State private var windowIsMinimized = false
    @State private var windowIsKey = false
    @State private var selectedTab: PerformanceTab = .systemMonitor
    @Environment(\.interfaceMotionEnabled) private var motionEnabled
    private let inspector = PerformanceInspector()

    var body: some View {
        // Fixed header + tab bar + flexible content area. Each tab owns
        // its own scrolling, so switching tabs can never shift the page.
        VStack(alignment: .leading, spacing: 16) {
            header
            NinjaTabBar(
                tabs: PerformanceTab.allCases.map {
                    NinjaTab(value: $0, title: LocalizedStringKey($0.rawValue), systemImage: $0.systemImage)
                },
                selection: $selectedTab
            )
            .accessibilityIdentifier("performance.tabs")

            Group {
                switch selectedTab {
                case .systemMonitor:
                    PerformanceResources(isActive: resourcesAreActive, monitor: monitor)
                case .appsProcesses:
                    ScrollView(.vertical, showsIndicators: false) {
                        ProcessResourcesView(isActive: resourcesAreActive)
                    }
                case .startupBackground:
                    ScrollView(.vertical, showsIndicators: false) {
                        startupBackgroundContent
                    }
                }
            }
            .transition(motionEnabled ? .opacity : .identity)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(20)
        .frame(maxWidth: 1020)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(motionEnabled ? .easeOut(duration: 0.16) : nil, value: selectedTab)
        .navigationTitle("Performance")
        .task { await refresh() }
        .onAppear {
            pageIsVisible = true
            appIsActive = NSApplication.shared.isActive
            windowIsMinimized = WindowOpener.shared.mainWindow?.isMiniaturized ?? false
            windowIsKey = WindowOpener.shared.mainWindow?.isKeyWindow ?? false
            synchronizeMonitoring()
        }
        .onDisappear {
            pageIsVisible = false
            synchronizeMonitoring()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            appIsActive = true
            synchronizeMonitoring()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            appIsActive = false
            synchronizeMonitoring()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMiniaturizeNotification)) { notification in
            guard let window = notification.object as? NSWindow, window === WindowOpener.shared.mainWindow else { return }
            windowIsMinimized = true
            synchronizeMonitoring()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didDeminiaturizeNotification)) { notification in
            guard let window = notification.object as? NSWindow, window === WindowOpener.shared.mainWindow else { return }
            windowIsMinimized = false
            synchronizeMonitoring()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
            guard let window = notification.object as? NSWindow, window === WindowOpener.shared.mainWindow else { return }
            windowIsKey = true
            synchronizeMonitoring()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { notification in
            guard let window = notification.object as? NSWindow, window === WindowOpener.shared.mainWindow else { return }
            windowIsKey = false
            synchronizeMonitoring()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            NinjaPageTitle("Performance")
            Spacer()
        }
        .padding(.bottom, 2)
    }

    private var resourcesAreActive: Bool {
        pageIsVisible && appIsActive && windowIsKey && !windowIsMinimized
    }

    private func synchronizeMonitoring() {
        if resourcesAreActive {
            monitor.start(owner: monitorOwner, interval: 1.5)
        } else {
            monitor.stop(owner: monitorOwner)
        }
    }

    @ViewBuilder
    private var startupBackgroundContent: some View {
        switch state {
        case .idle, .loading:
            HStack(spacing: 9) {
                ProgressView().controlSize(.small)
                Text("Inspecting startup items…").foregroundStyle(.secondary)
            }
            .padding(.vertical, 20)
        case .loaded(let inspection):
            startupBackgroundView(inspection)
        case .failed(let message):
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Inspection stopped").font(.headline)
                    Text(message).foregroundStyle(.secondary).textSelection(.enabled)
                }
                Spacer()
                Button("Try Again") { Task { await refresh() } }
                    .buttonStyle(.ninjaSecondary)
            }
            .padding(16)
            .ninjaGlass(cornerRadius: 16, tier: .card)
        }
    }

    /// Startup & background tab: always-expanded, modern card rows (no
    /// disclosure/collapse controls). Each row shows a filled icon tile,
    /// the item name with a status badge, its triggers/program and path.
    private func startupBackgroundView(_ inspection: PerformanceInspection) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if !inspection.issues.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Some information could not be read (\(inspection.issues.count))",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 13, weight: .semibold))
                    ForEach(inspection.issues) { issue in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(issue.title).fontWeight(.medium)
                            Text(issue.detail).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(NinjaTheme.hairline, lineWidth: 1))
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Startup and background items")
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(String(format: String(localized: "%lld found"), Int64(inspection.startupItems.count)))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Button("Login Items Settings") { openLoginItemsSettings() }
                    .buttonStyle(.ninjaSecondary)
            }

            Text("Launch agents and daemons installed outside macOS system folders.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if inspection.startupItems.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(Color(ninjaHex: 0x34D399))
                    Text("No launchd items found")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 34)
                .ninjaGlass(cornerRadius: 16, tier: .card)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(inspection.startupItems.enumerated()), id: \.element.id) { index, item in
                        StartupItemRow(item: item) { reveal(item.sourceURL) }
                        if index < inspection.startupItems.count - 1 {
                            Rectangle()
                                .fill(NinjaTheme.hairline)
                                .frame(height: 1)
                                .padding(.leading, 62)
                        }
                    }
                }
                .ninjaGlass(cornerRadius: 16, tier: .card)
                .accessibilityIdentifier("performance.startupList")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var isLoading: Bool {
        if case .loading = state { return true }
        return false
    }

    @MainActor
    private func refresh() async {
        guard !isLoading else { return }
        state = .loading
        do {
            state = .loaded(try await inspector.inspect())
        } catch is CancellationError {
            state = .idle
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func reveal(_ url: URL) {
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url.deletingLastPathComponent())
        }
    }

    private func openLoginItemsSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }

}

private struct PerformanceResources: View {
    let isActive: Bool
    let monitor: SystemMonitor
    @Environment(\.interfaceMotionEnabled) private var motionEnabled
    @State private var readings: [SystemMonitor.Reading] = []

    private var latest: SystemMonitor.Reading? { readings.last }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("System Monitor").font(.headline).accessibilityAddTraits(.isHeader)
                Text("Last minute").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Label(isActive ? "Live" : "Paused", systemImage: isActive ? "dot.radiowaves.left.and.right" : "pause.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            // Flexible height: the chart grows to fill all available
            // vertical space in the tab.
            historyChart(ending: latest?.date ?? Date())
                .frame(maxWidth: .infinity, minHeight: 280, maxHeight: .infinity)

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                metric("CPU", symbol: "circle.fill", value: latest?.cpu,
                       detail: String(localized: "Total CPU capacity"), tint: Color(ninjaHex: 0x5EEAD4))
                metric("Memory in use", symbol: "diamond.fill", value: latest?.memory,
                       detail: memoryDetail, tint: Color(ninjaHex: 0xF472B6))
            }
            .padding(.top, 2)
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 340, maxHeight: .infinity, alignment: .topLeading)
        .ninjaGlass(cornerRadius: NinjaTheme.radiusCard, tier: .card)
        .onReceive(monitor.$latestReading.compactMap { $0 }) { reading in
            guard isActive else { return }
            if let previous = latest {
                let interval = reading.date.timeIntervalSince(previous.date)
                guard interval != 0 else { return }
                if interval < 0 || interval > 3 { readings.removeAll(keepingCapacity: true) }
            }
            readings.removeAll { reading.date.timeIntervalSince($0.date) > 60 }
            readings.append(reading)
        }
    }

    private func metric(_ title: LocalizedStringKey, symbol: String, value: Double?, detail: String, tint: Color) -> some View {
        GridRow {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 7)).foregroundStyle(tint).accessibilityHidden(true)
                Text(title)
            }
            Text(value?.formatted(.percent.precision(.fractionLength(0))) ?? "…")
                .monospacedDigit().gridColumnAlignment(.trailing)
            Text(detail).foregroundStyle(.secondary)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }

    private var memoryDetail: String {
        guard let latest, let used = latest.usedMemory else { return String(localized: "Unavailable") }
        return String(format: String(localized: "%@ of %@"), ByteCountFormatter.string(fromByteCount: used, countStyle: .memory),
                      ByteCountFormatter.string(fromByteCount: latest.totalMemory, countStyle: .memory))
    }

    private func historyChart(ending: Date) -> some View {
        Chart(readings) { reading in
            // High-contrast series on any section gradient: bright mint
            // for CPU, flamingo pink for memory.
            if let cpu = reading.cpu {
                LineMark(x: .value("Time", reading.date), y: .value("CPU", cpu), series: .value("Resource", "CPU"))
                    .foregroundStyle(Color(ninjaHex: 0x5EEAD4))
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                if reading.id == latest?.id {
                    PointMark(x: .value("Time", reading.date), y: .value("CPU", cpu))
                        .foregroundStyle(Color(ninjaHex: 0x5EEAD4))
                        .symbolSize(24)
                }
            }
            if let memory = reading.memory {
                LineMark(x: .value("Time", reading.date), y: .value("Memory", memory), series: .value("Resource", "Memory"))
                    .foregroundStyle(Color(ninjaHex: 0xF472B6))
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [6, 3]))
                if reading.id == latest?.id {
                    PointMark(x: .value("Time", reading.date), y: .value("Memory", memory))
                        .foregroundStyle(Color(ninjaHex: 0xF472B6))
                        .symbol(.diamond)
                        .symbolSize(26)
                }
            }
        }
        .chartXScale(domain: ending.addingTimeInterval(-60)...ending)
        .chartYScale(domain: 0...1)
        .chartXAxis {
            AxisMarks(values: [ending.addingTimeInterval(-60), ending.addingTimeInterval(-30), ending]) { value in
                AxisGridLine().foregroundStyle(Color.white.opacity(0.14))
                AxisTick().foregroundStyle(Color.white.opacity(0.35))
                if let date = value.as(Date.self) {
                    AxisValueLabel(centered: false, anchor: value.index == value.count - 1 ? .topTrailing : .topLeading) {
                        Text(date, format: .dateTime.hour().minute().second())
                    }
                    .foregroundStyle(Color.white.opacity(0.72))
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [0.0, 0.5, 1.0]) { value in
                AxisGridLine().foregroundStyle(Color.white.opacity(0.14))
                if let fraction = value.as(Double.self) {
                    AxisValueLabel {
                        Text(fraction, format: .percent.precision(.fractionLength(0)))
                    }
                    .foregroundStyle(Color.white.opacity(0.72))
                }
            }
        }
        .animation(motionEnabled && isActive ? .easeOut(duration: 0.2) : nil, value: latest?.id)
    }
}


private struct StartupItemRow: View {
    let item: PerformanceStartupItem
    let onReveal: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            // Filled glyph in a soft frosted tile.
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                    )
                Image(systemName: item.isDisabled ? "power.circle.fill" : "gearshape.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(item.isDisabled ? 0.55 : 0.92))
                    .accessibilityHidden(true)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(item.label)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(item.isDisabled ? 0.6 : 0.96))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(item.label)
                    Text(verbatim: item.isDisabled ? String(localized: "Disabled") : item.domain.title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(item.isDisabled ? Color.white.opacity(0.55) : Color(ninjaHex: 0xA7F3D0))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            (item.isDisabled ? Color.white.opacity(0.08) : Color(ninjaHex: 0x10B981).opacity(0.20)),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().strokeBorder(
                                item.isDisabled ? Color.white.opacity(0.14) : Color(ninjaHex: 0x34D399).opacity(0.35),
                                lineWidth: 1
                            )
                        )
                }

                let attributes = item.triggers.prefix(2)
                if !attributes.isEmpty {
                    Text(verbatim: attributes.joined(separator: " · "))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let program = item.program {
                    Text(verbatim: program)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                Text(verbatim: item.sourceURL.path)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary.opacity(0.75))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 8)

            Button(action: onReveal) {
                Image(systemName: "folder.fill")
            }
            .buttonStyle(NinjaIconButtonStyle(diameter: 30, tint: Color.white.opacity(0.9), fillOpacity: 0.08))
            .help("Reveal plist in Finder")
            .accessibilityLabel(Text("Reveal plist in Finder"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}
