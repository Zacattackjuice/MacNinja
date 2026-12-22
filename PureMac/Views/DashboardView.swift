import AppKit
import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var filters = DashboardResultsFilters()
    var onNavigate: (AppSection) -> Void = { _ in }
    /// Smart Scan hides the Macintosh HD storage strip — scanning owns
    /// only its own progress/results UI.
    var showsStorageStrip = true
    /// Overview stays a static overview (storage + quick links) even while
    /// a scan or cleanup is running; the scan flow lives on Smart Scan.
    var overviewOnly = false

    @State private var pendingReview: CleanupSelection?
    @State private var visibleItemCount = 20
    /// Order in which rows were checked in the Largest items list; checked
    /// rows move to the top, oldest checked first and most recent last.
    @State private var checkedOrder: [UUID] = []
    @State private var searchResult: DashboardSearchResult?
    @ObservedObject private var scanHistory = NinjaScanHistory.shared
    @StateObject private var appleIntelligence = AppleIntelligenceService()
    @Environment(\.interfaceMotionEnabled) private var motionEnabled
    @AccessibilityFocusState private var headingFocused: Bool

    var body: some View {
        let reviewing = !overviewOnly && appState.scanState == .completed
        let categories = reviewing ? appState.allResults : []
        let scope: CleaningCategory? = nil
        let key = DashboardSearchKey(categories: categories.map(\.id), scope: scope, text: filters.query.trimmingCharacters(in: .whitespacesAndNewlines))
        let matches = searchResult?.key == key ? searchResult : nil
        let review = DashboardReviewRows(categories: categories, matches: matches, isSelected: appState.cleanupRowSelection.isSelected)
        return ScrollViewReader { proxy in
            // The results list is clipped by the ScrollView above the
            // footer bar (the bar is a sibling, not an inset overlay), so
            // rows never show beneath it.
            VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: reviewing ? 17 : 21) {
                    header.id("overview-top")
                    if showsStorageStrip && !reviewing {
                        storageStrip
                    }
                    Group {
                        if reviewing {
                            resultsContent(review: review, categories: categories, loading: matches == nil && !categories.isEmpty)
                        } else if overviewOnly {
                            // Overview never shows scan progress/results;
                            // that flow belongs to the Smart Scan page.
                            idleContent
                        } else {
                            stateContent
                        }
                    }
                        .id(titleKey)
                        .transition(motionEnabled ? .opacity : .identity)
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 22)
                .frame(maxWidth: 1000, alignment: .leading)
                .frame(maxWidth: .infinity)
                .animation(motionEnabled ? .easeOut(duration: 0.2) : nil, value: titleKey)
            }
            .onChange(of: title) { _ in
                proxy.scrollTo("overview-top", anchor: .top)
                headingFocused = true
            }
            if reviewing {
                selectionBar(review: review, loading: matches == nil && !categories.isEmpty)
            }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !reviewing && showsStorageStrip && appState.hasFullDiskAccess {
                // MacNinja reskin: quiet brand wordmark, bottom-right.
                // Hidden while the Full Disk Access reminder pill occupies
                // the bottom-right corner. Decorative only.
                HStack(spacing: 5) {
                    NinjaBrandMark(size: 22)
                    Text("MacNinja")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.secondary)
                .padding(.trailing, 22)
                .padding(.bottom, 14)
                .accessibilityHidden(true)
            }
        }
        .task(id: key) {
            guard reviewing else { return }
            if let result = await filters.index.match(key: key, categories: categories), !Task.isCancelled {
                searchResult = result
            }
        }
        .onAppear { filters.synchronize(scanDate: appState.lastScanDate) }
        .onChange(of: appState.lastScanDate) {
            filters.synchronize(scanDate: $0)
            checkedOrder.removeAll()
        }
        .onChange(of: key) { _ in visibleItemCount = 20 }
        .sheet(item: $pendingReview) { selection in
            CleanupReviewSheet(selection: selection, cancel: {
                pendingReview = nil
            }, confirm: {
                pendingReview = nil
                appState.cleanReviewed(selection)
            })
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            NinjaPageTitle(title)
                .accessibilityFocused($headingFocused)
            Spacer(minLength: 8)
            if let date = appState.lastScanDate {
                HStack(spacing: 4) {
                    Text("Last scan")
                    Text(date, format: .dateTime.year().month(.abbreviated).day().hour().minute())
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
                .help(date.formatted())
            }
        }
    }

    private var title: LocalizedStringKey { LocalizedStringKey(titleKey) }

    private var titleKey: String {
        if overviewOnly { return "Overview" }
        switch appState.scanState {
        case .idle: return "Overview"
        case .scanning: return "Scanning your Mac"
        case .completed: return appState.scanWasCancelled ? "Scan stopped" : "Scan results"
        case .cleaning: return "Cleaning selected items"
        case .cleaned: return appState.lastCleanupHadFailures ? "Some items need attention" : "Cleanup complete"
        }
    }

    private var storageStrip: some View {
        let disk = appState.diskInfo
        let volume = StartupVolumeInfo.current
        let used = max(0, disk.usedSpace - disk.purgeableSpace)
        return HStack(alignment: .center, spacing: 15) {
            Image(nsImage: volume.icon)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 61, height: 61)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: volume.name)
                        .font(.title2.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Button(action: appState.loadDiskInfo) {
                        Image(systemName: "arrow.clockwise.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .buttonStyle(NinjaIconButtonStyle(diameter: 26, tint: Color.white.opacity(0.82), fillOpacity: 0.08))
                    .accessibilityLabel("Refresh disk information")
                    .help("Refresh disk information")
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Startup disk")
                    Spacer(minLength: 0)
                    if disk.totalSpace > 0 {
                        Text("\(disk.formattedFree) available of \(disk.formattedTotal)")
                            .monospacedDigit()
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                if disk.totalSpace > 0 {
                    GeometryReader { geometry in
                        let total = CGFloat(disk.totalSpace)
                        let percent = Int((Double(used) / Double(disk.totalSpace) * 100).rounded())
                        ZStack(alignment: .trailing) {
                            HStack(spacing: 0) {
                                Rectangle().fill(NinjaTheme.mint)
                                    .frame(width: geometry.size.width * min(1, CGFloat(used) / total))
                                Rectangle().fill(Tint.yellow)
                                    .frame(width: geometry.size.width * min(1, CGFloat(disk.purgeableSpace) / total))
                                Color(nsColor: .quaternaryLabelColor)
                            }
                            if percent >= 8 {
                                Text(verbatim: "\(percent)%")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.black.opacity(0.55))
                                    .padding(.trailing, 10)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                    .frame(height: 15)
                    .clipShape(Capsule())
                    .accessibilityHidden(true)
                    HStack(spacing: 16) {
                        storageLegend("Used", bytes: used, color: NinjaTheme.mint)
                        if disk.purgeableSpace > 0 {
                            storageLegend("Purgeable", bytes: disk.purgeableSpace, color: Tint.yellow)
                                .help("Purgeable space is managed by macOS and is not included in cleanup.")
                                .accessibilityHint("Purgeable space is managed by macOS and is not included in cleanup.")
                        }
                    }
                } else {
                    Text("Storage details unavailable").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .ninjaGlass(cornerRadius: NinjaTheme.radiusCard, tier: .card)
    }

    private func storageLegend(_ label: LocalizedStringKey, bytes: Int64, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6).accessibilityHidden(true)
            Text(label)
            Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                .monospacedDigit()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var stateContent: some View {
        switch appState.scanState {
        case .idle:
            idleContent
        case .scanning:
            progressContent
        case .completed:
            EmptyView()
        case .cleaning:
            ProgressView(value: appState.cleanProgress) {
                Text("Keep PureMac open until cleanup finishes.")
            }
        case .cleaned:
            receiptContent
        }
    }

    private var idleContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Overview: storage strip (above) + quick links. The dedicated
            // Smart Scan page owns the scan hero (mascot, capabilities, Scan CTA).
            VStack(alignment: .leading, spacing: 12) {
                Text("Quick access")
                    .font(NinjaFont.headline)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 14) {
                    quickAccessCard(
                        title: "Space Explorer",
                        detail: "Browse folders by size",
                        symbol: "folder.fill",
                        tint: Color.ninja(lightHex: 0x0284C7, darkHex: 0x38BDF8),
                        section: .spaceExplorer
                    )
                    quickAccessCard(
                        title: "Installed Apps",
                        detail: "Manage \(appState.installedApps.count) applications",
                        symbol: "square.grid.2x2.fill",
                        tint: Color.ninja(lightHex: 0x9333EA, darkHex: 0xC084FC),
                        section: .apps
                    )
                    quickAccessCard(
                        title: "Schedule",
                        detail: "Automatic Scanning",
                        symbol: "clock.fill",
                        tint: Color.ninja(lightHex: 0xB45309, darkHex: 0xFBBF24),
                        section: .schedule
                    )
                }
            }
            if overviewOnly {
                appleIntelligenceOverviewCard
                smartScanHistorySection
            } else if !appState.allResults.isEmpty {
                Button("Review scan results") { appState.scanState = .completed }
                    .buttonStyle(.ninjaSecondary)
            }
            if let receipt = appState.lastCleanupReceipt {
                DisclosureGroup("Last cleanup receipt") {
                    CleanupReceiptView(receipt: receipt)
                        .padding(.top, 8)
                }
                .accessibilityIdentifier("dashboard.lastReceipt")
            }
        }
    }

    /// MacNinja reskin v2: frosted Quick access card (replaces the plain
    /// tool rows; navigation behaviour is identical).
    private func quickAccessCard(
        title: LocalizedStringKey,
        detail: LocalizedStringKey,
        symbol: String,
        tint: Color,
        section: AppSection
    ) -> some View {
        Button {
            onNavigate(section)
        } label: {
            HStack(spacing: 14) {
                NinjaHeroTile(systemImage: symbol, tint: tint, size: 54)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(NinjaFont.headline)
                        .lineLimit(1)
                    Text(detail)
                        .font(NinjaFont.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .ninjaGlass(cornerRadius: NinjaTheme.radiusCard, tier: .card)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pressable()
    }

    // MARK: - Apple Intelligence feature card (Overview)

    /// Promotes the Apple Intelligence removal tool from the Overview page and
    /// jumps straight to its full page in My Tools.
    private var appleIntelligenceOverviewCard: some View {
        let tint = AppSection.appleIntelligence.ninjaTint
        let badge: String = {
            guard appleIntelligence.isSupported else { return "Requires macOS 15.1+" }
            if appleIntelligence.isProfileInstalled {
                return appleIntelligence.keepFeatures.isEmpty ? "Off" : "Partly off"
            }
            return "On"
        }()
        return Button {
            onNavigate(.appleIntelligence)
        } label: {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [tint, Color(ninjaHex: 0xA855F7)],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [.white.opacity(0.32), .clear],
                                        startPoint: .top, endPoint: .center
                                    )
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(.white.opacity(0.30), lineWidth: 1)
                        )
                        .shadow(color: tint.opacity(0.32), radius: 12, y: 5)
                    Image(systemName: "sparkles")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                        .accessibilityHidden(true)
                }
                .frame(width: 52, height: 52)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("Apple Intelligence")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(verbatim: badge)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(tint)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(tint.opacity(0.16), in: Capsule())
                            .overlay(Capsule().strokeBorder(tint.opacity(0.32), lineWidth: 0.8))
                    }
                    Text(verbatim: appleIntelligence.overviewSummary)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.white.opacity(0.66))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 5) {
                    Text("Open")
                        .font(.system(size: 11.5, weight: .semibold))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(0.10))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                )
                .accessibilityHidden(true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .ninjaGlass(cornerRadius: NinjaTheme.radiusCard, tier: .card, tint: tint)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pressable()
        .task { appleIntelligence.refresh() }
        .accessibilityLabel(Text("Apple Intelligence"))
        .accessibilityValue(Text(verbatim: appleIntelligence.overviewSummary))
        .accessibilityIdentifier("overview.appleIntelligence")
    }

    // MARK: - Smart scan history (Overview)

    private var smartScanHistorySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Smart scan history")
                .font(NinjaFont.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("overview.scanHistoryTitle")

            if scanHistory.entries.isEmpty {
                VStack(spacing: 5) {
                    Text("No scan run yet")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("Completed Smart Scans will appear here.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .ninjaGlass(cornerRadius: NinjaTheme.radiusCard, tier: .card)
                .accessibilityIdentifier("overview.scanHistoryEmpty")
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(scanHistory.entries.enumerated()), id: \.element.id) { index, entry in
                        scanHistoryRow(entry, isLatest: index == 0)
                        if index < scanHistory.entries.count - 1 {
                            Rectangle()
                                .fill(NinjaTheme.hairline)
                                .frame(height: 1)
                                .padding(.leading, 56)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: NinjaTheme.radiusCard, style: .continuous))
                .ninjaGlass(cornerRadius: NinjaTheme.radiusCard, tier: .card)
                .accessibilityIdentifier("overview.scanHistory")
            }
        }
    }

    private func scanHistoryRow(_ entry: NinjaScanHistoryEntry, isLatest: Bool) -> some View {
        let canReview = isLatest && canReviewLatestScan(entry)
        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.white.opacity(0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                    )
                Image(systemName: "sparkles")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.90))
                    .accessibilityHidden(true)
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 3) {
                Text(entry.completedAt, format: .dateTime.month(.abbreviated).day().year().hour().minute())
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                Text(verbatim: "\(String(format: String(localized: "%lld items"), Int64(entry.itemCount))) · \(entry.formattedSize)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)

            if isLatest {
                if canReview {
                    Button {
                        appState.scanState = .completed
                        onNavigate(.smartScan)
                    } label: {
                        Text("Review scan results")
                    }
                    .buttonStyle(NinjaButtonStyle(kind: .secondary, fixedHeight: 30))
                    .accessibilityIdentifier("overview.reviewLatestScan")
                } else {
                    Text("Results are no longer available.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("overview.latestScanUnavailable")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overview.scanHistoryRow.\(entry.id.uuidString)")
    }

    private func canReviewLatestScan(_ entry: NinjaScanHistoryEntry) -> Bool {
        guard scanHistory.latest?.id == entry.id,
              appState.lastCompletedSmartScanID == entry.id,
              !appState.scanState.isActive,
              !appState.allResults.isEmpty else { return false }
        return true
    }

    private func startScan() {
        clearFilters()
        visibleItemCount = 20
        appState.startSmartScan()
    }

    private var progressContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(LocalizedStringKey(appState.currentScanCategory.isEmpty ? "Preparing scan" : appState.currentScanCategory))
                    .font(.headline)
                Spacer()
                Text(appState.scanProgress, format: .percent.precision(.fractionLength(0)))
                    .font(.body.monospacedDigit())
                Button("Stop scan", action: appState.cancelScan)
                    .buttonStyle(.ninjaText)
                    .accessibilityIdentifier("dashboard.stop")
                    .help("Stopping keeps the results found so far.")
            }
            ProgressView(value: appState.scanProgress)
                .tint(NinjaTheme.accent)
                .accessibilityLabel("Scanning your Mac")
            HStack {
                ScanPathTicker(ticker: appState.scanTicker)
                Spacer()
            }
            if !appState.allResults.isEmpty {
                Text("Found so far").font(.headline).padding(.top, 4)
                ForEach(rankedCategories.prefix(5)) { result in
                    HStack {
                        Text(LocalizedStringKey(result.category.rawValue))
                        Spacer()
                        Text(result.formattedSize).monospacedDigit()
                    }
                    .font(.callout)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var rankedCategories: [CategoryResult] {
        appState.allResults.sorted {
            if $0.totalSize == $1.totalSize { return $0.category.rawValue < $1.category.rawValue }
            return $0.totalSize > $1.totalSize
        }
    }

    private func selectionBar(review: DashboardReviewRows, loading: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(review.selected.count) of \(review.totalCount) selected")
                    .font(.headline)
                    .accessibilityIdentifier("dashboard.selection")
                if !review.selected.isEmpty {
                    Text("Estimated size: \(ByteCountFormatter.string(fromByteCount: review.selectedBytes, countStyle: .file))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if review.hiddenSelected > 0 {
                    Label("Selected outside filters: \(review.hiddenSelected)", systemImage: "line.3.horizontal.decrease.circle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Tint.orange)
                        .accessibilityIdentifier("dashboard.hiddenSelection")
                }
            }
            Spacer(minLength: 4)
            // Both actions share the same height/width and visual weight.
            Button("Cancel") { appState.scanState = .idle }
                .buttonStyle(NinjaButtonStyle(kind: .secondary, fullWidth: true))
                .frame(width: 116)
                .accessibilityIdentifier("dashboard.finish")
            Button("Delete now") {
                guard !review.selected.isEmpty else { return }
                pendingReview = CleanupSelection(items: review.selected)
            }
            .buttonStyle(NinjaButtonStyle(kind: .destructive, fullWidth: true))
            .frame(width: 132)
            .disabled(loading || review.selected.isEmpty || appState.deviceBackupRemovalInProgress)
            .accessibilityIdentifier("dashboard.review")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 11)
        .background(NinjaTheme.barSurface)
        .overlay(alignment: .top) { Rectangle().fill(NinjaTheme.hairline).frame(height: 1) }
    }

    private func resultsContent(review: DashboardReviewRows, categories: [CategoryResult], loading: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !categories.isEmpty {
                // All categories are always included; no category scope
                // selector or estimates strip.
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField("Search names or paths", text: $filters.query)
                        .textFieldStyle(.plain)
                        .accessibilityIdentifier("dashboard.search")
                    if !filters.query.isEmpty {
                        Button { filters.query = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.white.opacity(0.62))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 11)
                .frame(height: 36)
                .background(NinjaTheme.fieldSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(NinjaTheme.hairline, lineWidth: 1) }
                HStack(spacing: 10) {
                    Picker("Review by", selection: $filters.byCategory) {
                        Text("Largest items").tag(false)
                        Text("By category").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    Spacer(minLength: 2)
                    if hasFilters {
                        Button("Clear filters", action: clearFilters)
                            .buttonStyle(.ninjaText)
                            .accessibilityIdentifier("dashboard.clearFilters")
                    }
                    if !loading {
                        Text("Matching items: \(review.visible.count)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("dashboard.visibleCount")
                    }
                }
                if loading {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity)
                } else if review.visible.isEmpty {
                    Text("No matching files").font(.headline).padding(.vertical, 8)
                } else if filters.byCategory {
                    categoryRows(review: review)
                } else {
                    itemRows(review.visible)
                }
            } else {
                Label(appState.scanWasCancelled ? "No results yet" : "Nothing to clean",
                      systemImage: appState.scanWasCancelled ? "stop.circle" : "checkmark.circle")
                    .font(.title3.weight(.semibold))
                Text(appState.scanWasCancelled
                     ? "No reclaimable items were found before the scan stopped."
                     : "No reclaimable items were found in the areas checked.")
                    .foregroundStyle(.secondary)
            }
            Button("Scan again", action: startScan)
                .buttonStyle(.ninjaSecondary)
                .disabled(appState.deviceBackupRemovalInProgress)
                .accessibilityIdentifier("dashboard.rescan")
        }
    }

    private var hasFilters: Bool {
        !filters.query.isEmpty
    }

    private func clearFilters() {
        filters.clear()
    }

    /// Footer line under the results list: Full Disk Access prompt on the
    /// left (plain text, no Set up button) and Show more items on the right.
    private func resultsFooter(showMore: Bool, onShowMore: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            if !appState.hasFullDiskAccess {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .font(.caption)
                        .accessibilityHidden(true)
                    Text("Enable full disk access for a full scan")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("dashboard.fdaHint")
                }
            }
            Spacer(minLength: 8)
            if showMore {
                Button("Show more items", action: onShowMore)
                    .buttonStyle(.ninjaSecondary)
                    .accessibilityIdentifier("dashboard.showMore")
            }
        }
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private func itemRows(_ items: [CleanableItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text("Name").frame(maxWidth: .infinity, alignment: .leading)
                Text("Category").frame(width: 112, alignment: .leading)
                Text("Size").frame(width: 76, alignment: .trailing)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.leading, 42)
            .padding(.trailing, 4)
            .padding(.vertical, 4)
            Divider()
            ForEach(orderedLargestItems(items).prefix(visibleItemCount)) { item in
                DashboardItemRow(item: item, available: appState.isCleanupItemAvailable(item), selected: selectionBinding(for: item))
                Divider()
            }
            resultsFooter(showMore: items.count > visibleItemCount) {
                visibleItemCount += 20
            }
        }
    }

    /// Checked rows are grouped at the top in the order they were checked
    /// (first checked at the top, most recently checked at the bottom of
    /// the checked group); unchecked rows keep their size ranking below.
    private func orderedLargestItems(_ items: [CleanableItem]) -> [CleanableItem] {
        var byID: [UUID: CleanableItem] = [:]
        for item in items { byID[item.id] = item }
        let checkedSet = Set(items.filter { appState.cleanupRowSelection.isSelected($0) }.map(\.id))
        let trackedSet = Set(checkedOrder)
        let preChecked = items.filter { checkedSet.contains($0.id) && !trackedSet.contains($0.id) }
        let tracked = checkedOrder.compactMap { id -> CleanableItem? in
            guard checkedSet.contains(id) else { return nil }
            return byID[id]
        }
        let unchecked = items.filter { !checkedSet.contains($0.id) }
        return preChecked + tracked + unchecked
    }

    private func selectionBinding(for item: CleanableItem) -> Binding<Bool> {
        Binding(
            get: { appState.cleanupRowSelection.isSelected(item) },
            set: { newValue in
                appState.itemBinding(for: item).wrappedValue = newValue
                checkedOrder.removeAll { $0 == item.id }
                if newValue { checkedOrder.append(item.id) }
            }
        )
    }

    private func categoryRows(review: DashboardReviewRows) -> some View {
        let grouped = Dictionary(grouping: review.visible, by: \.category)
        return VStack(spacing: 0) {
            ForEach(rankedCategories) { result in
                if let items = grouped[result.category] {
                    let chosen = items.filter { review.selectedIDs.contains($0.id) }.count
                    Button {
                        onNavigate(.cleaning(result.category))
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(LocalizedStringKey(result.category.rawValue))
                                    .font(.system(size: 14, weight: .semibold))
                                Text("\(chosen) of \(items.count) selected")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Text(ByteCountFormatter.string(fromByteCount: items.reduce(0) { $0 + $1.size }, countStyle: .file))
                                .monospacedDigit()
                            Image(systemName: "chevron.forward")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 10)
                    .accessibilityIdentifier("dashboard.category.\(result.category.id)")
                    Divider()
                }
            }
            resultsFooter(showMore: false) {}
        }
    }

    private var receiptContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                if !appState.allResults.isEmpty {
                    Button("Return to results") { appState.scanState = .completed }
                        .buttonStyle(.ninjaPrimary)
                        .tint(Tint.accent)
                        .accessibilityIdentifier("dashboard.remaining")
                }
                Button("Done") { appState.scanState = .idle }
                    .buttonStyle(.ninjaSecondary)
                    .accessibilityIdentifier("dashboard.finish")
            }
            if let receipt = appState.lastCleanupReceipt {
                CleanupReceiptView(receipt: receipt)
            } else if let error = appState.cleanError {
                Text(error).foregroundStyle(.secondary)
            }
        }
    }
}

private struct DashboardItemRow: View {
    let item: CleanableItem
    let available: Bool
    @Binding var selected: Bool
    @State private var expanded = false
    @Environment(\.interfaceMotionEnabled) private var motionEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                // 25% larger checkbox.
                Toggle(item.name, isOn: $selected)
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                    .scaleEffect(1.25)
                    .padding(.trailing, 2)
                    .disabled(!available)

                // The whole row (name / category / size) is clickable and
                // toggles the detail expansion.
                Button {
                    withAnimation(motionEnabled ? .easeOut(duration: 0.15) : nil) {
                        expanded.toggle()
                    }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                            .frame(width: 12)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: item.name)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(item.name)
                            if !available {
                                Text("Changed since review. Scan again to review this item.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(LocalizedStringKey(item.category.rawValue))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(width: 112, alignment: .leading)
                        Text(item.formattedSize)
                            .monospacedDigit()
                            .frame(width: 76, alignment: .trailing)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: item.name))
                .accessibilityValue(Text(LocalizedStringKey(expanded ? "Expanded" : "Collapsed")))
                .accessibilityAddTraits(.isButton)
            }

            if expanded {
                VStack(alignment: .leading, spacing: 3) {
                    Text(LocalizedStringKey(item.category.description))
                    if !item.path.isEmpty {
                        Text(verbatim: item.path)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 42)
                .padding(.top, 5)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

private struct ScanPathTicker: View {
    @ObservedObject var ticker: ScanProgressTicker

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "folder.fill")
            Text(ticker.path.isEmpty ? String(localized: "Preparing the next area…") : ticker.path)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(.caption.monospaced())
        .foregroundStyle(.secondary)
        .accessibilityLabel("Current scan path")
        .accessibilityValue(ticker.path)
    }
}

struct DashboardSearchKey: Equatable {
    let categories: [UUID]
    let scope: CleaningCategory?
    let text: String
}

struct DashboardSearchResult {
    let key: DashboardSearchKey
    let items: [CleanableItem]
    let matchingIDs: Set<UUID>?
}

actor DashboardResultIndex {
    private var sourceIDs: [UUID] = []
    private var sorted: [CleanableItem] = []

    func match(key: DashboardSearchKey, categories: [CategoryResult]) -> DashboardSearchResult? {
        guard !Task.isCancelled else { return nil }
        if key.categories != sourceIDs {
            let items = categories.flatMap(\.items).sorted { left, right in
                if left.size != right.size { return left.size > right.size }
                let comparison = left.name.localizedStandardCompare(right.name)
                return comparison == .orderedSame ? left.path < right.path : comparison == .orderedAscending
            }
            guard !Task.isCancelled else { return nil }
            sorted = items
            sourceIDs = key.categories
        }
        if key.scope == nil && key.text.isEmpty {
            return DashboardSearchResult(key: key, items: sorted, matchingIDs: nil)
        }
        var items: [CleanableItem] = []
        var ids: Set<UUID> = []
        for item in sorted {
            if Task.isCancelled { return nil }
            guard key.scope == nil || item.category == key.scope else { continue }
            if !key.text.isEmpty && !item.name.localizedStandardContains(key.text) && !item.path.localizedStandardContains(key.text) {
                continue
            }
            items.append(item)
            ids.insert(item.id)
        }
        return DashboardSearchResult(key: key, items: items, matchingIDs: ids)
    }
}

struct DashboardReviewRows {
    let totalCount: Int
    let selected: [CleanableItem]
    let selectedIDs: Set<UUID>
    let selectedBytes: Int64
    let hiddenSelected: Int
    let visible: [CleanableItem]

    init(categories: [CategoryResult], matches: DashboardSearchResult?, selectedOnly: Bool = false, isSelected: (CleanableItem) -> Bool) {
        totalCount = categories.reduce(0) { $0 + $1.itemCount }
        let chosen = categories.flatMap { $0.items.filter(isSelected) }
        let ids = Set(chosen.map(\.id))
        selected = chosen
        selectedIDs = ids
        selectedBytes = chosen.reduce(0) { $0 + $1.size }
        if let matchingIDs = matches?.matchingIDs {
            hiddenSelected = ids.reduce(0) { $0 + (matchingIDs.contains($1) ? 0 : 1) }
        } else {
            hiddenSelected = 0
        }
        let items = matches?.items ?? []
        visible = selectedOnly ? items.filter { ids.contains($0.id) } : items
    }
}

private struct DashboardCategoryEstimates: View {
    let results: [CategoryResult]
    @Binding var scope: CleaningCategory?

    var body: some View {
        let ranked = results.sorted {
            if $0.totalSize == $1.totalSize { return $0.category.rawValue < $1.category.rawValue }
            return $0.totalSize > $1.totalSize
        }
        let largest = max(ranked.first?.totalSize ?? 0, 1)
        let featured = featuredCategories(ranked)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text("Category estimates")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Picker("By category", selection: $scope) {
                    Text("All categories").tag(Optional<CleaningCategory>.none)
                    ForEach(ranked) { result in
                        Text(LocalizedStringKey(result.category.rawValue)).tag(Optional(result.category))
                    }
                }
                .pickerStyle(.menu)
                .tint(NinjaTheme.controlGrey)
                .labelsHidden()
                .fixedSize()
                .accessibilityIdentifier("dashboard.category")
            }
            ForEach(featured) { result in
                let category = result.category
                let focused = category == scope
                Button {
                    scope = focused ? nil : category
                } label: {
                    HStack(spacing: 10) {
                        HStack(spacing: 7) {
                            Image(systemName: focused ? "checkmark" : category.icon)
                                .font(.caption)
                                .frame(width: 15)
                                .accessibilityHidden(true)
                            Text(LocalizedStringKey(category.rawValue)).lineLimit(1)
                        }
                        .frame(width: 154, alignment: .leading)
                        .foregroundStyle(focused ? Color.accentColor : .primary)
                        GeometryReader { geometry in
                            Rectangle()
                                .fill(focused ? Color.accentColor : Color(nsColor: .secondaryLabelColor))
                                .frame(width: geometry.size.width * CGFloat(result.totalSize) / CGFloat(largest))
                        }
                        .frame(height: 5)
                        .accessibilityHidden(true)
                        Text(result.formattedSize)
                            .monospacedDigit()
                            .frame(width: 76, alignment: .trailing)
                    }
                    .font(.callout)
                    .padding(.vertical, 3)
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(focused ? .isSelected : [])
                .accessibilityIdentifier("dashboard.scope.\(category.id)")
            }
        }
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) { Divider() }
        .help("Each bar compares its category with the largest estimate. Categories can overlap.")
    }

    private func featuredCategories(_ ranked: [CategoryResult]) -> [CategoryResult] {
        var featured = Array(ranked.prefix(3))
        if let scope, !featured.contains(where: { $0.category == scope }),
           let scoped = ranked.first(where: { $0.category == scope }) {
            featured[featured.count - 1] = scoped
        }
        return featured
    }
}

final class DashboardResultsFilters: ObservableObject {
    @Published var query = ""
    /// Retained for upstream test/API compatibility; the MacNinja results
    /// UI always shows all categories and exposes no "Selected only" toggle.
    @Published var categoryScope: CleaningCategory?
    @Published var selectedOnly = false
    @Published var byCategory = false
    let index = DashboardResultIndex()
    private var lastScanDate: Date?

    func clear() {
        if !query.isEmpty { query = "" }
        if selectedOnly { selectedOnly = false }
        if categoryScope != nil { categoryScope = nil }
    }

    func synchronize(scanDate: Date?) {
        guard lastScanDate != scanDate else { return }
        lastScanDate = scanDate
        clear()
    }
}
