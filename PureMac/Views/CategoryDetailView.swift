import SwiftUI

struct CategoryDetailView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.interfaceMotionEnabled) private var motionEnabled
    let category: CleaningCategory

    @State private var filter = CleanupReviewFilter()
    @StateObject private var browser = CategoryFilterState()
    @State private var pendingReview: CleanupSelection?
    @State private var showingReceipt = false

    private var result: CategoryResult? { appState.categoryResults[category] }
    private var filterKey: CategoryFilterKey? {
        result.map { CategoryFilterKey(resultID: $0.id, filter: filter) }
    }

    private var hasResultsList: Bool {
        guard let result else { return false }
        return !result.items.isEmpty
    }

    /// The round Scan/Rescan CTA is shown only when there is no results
    /// list: first-time scans and the "No files found" state. Once files are
    /// found, the bottom bar's Cancel/Delete now actions replace it.
    private var showsScanCTA: Bool {
        !appState.scanState.isActive && !hasResultsList
    }

    var body: some View {
        let key = filterKey
        let ready = browser.rows(for: key)
        return Group {
            if case .scanning = appState.scanState {
                // Same crystal-ball scanning screen as Smart Scan, tinted
                // with this category page's palette.
                NinjaCrystalScanningView(category: category)
            } else {
                pageContent(key: key, ready: ready)
            }
        }
        .navigationTitle(Text(LocalizedStringKey(category.rawValue)))
        .animation(motionEnabled ? .easeOut(duration: 0.16) : nil, value: showingReceipt)
        .sheet(item: $pendingReview) { selection in
            CleanupReviewSheet(selection: selection, cancel: { pendingReview = nil }, confirm: {
                pendingReview = nil
                appState.cleanReviewed(selection, category: category)
            })
        }
        .task(id: key) {
            guard key == filterKey else { return }
            await browser.update(key, items: result?.items ?? [])
        }
        .onChange(of: category) { _ in
            showingReceipt = false
            filter = CleanupReviewFilter()
            pendingReview = nil
        }
    }

    private func pageContent(key: CategoryFilterKey?, ready: CategoryFilteredRows?) -> some View {
        GeometryReader { _ in
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    header
                    if case .cleaning(let progress) = appState.scanState {
                        HStack {
                            Label(appState.isAuthorizingCleanup ? "Waiting for administrator approval" : "Cleaning",
                                  systemImage: appState.isAuthorizingCleanup ? "lock" : "trash")
                                .font(.callout.weight(.medium))
                            ProgressView(value: progress)
                            Text(progress, format: .percent.precision(.fractionLength(0)))
                                .font(.caption.monospacedDigit())
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 10)
                    }
                    if appState.lastCleanupCategory == category, let receipt = appState.lastCleanupReceipt {
                        if result?.items.isEmpty != false {
                            ScrollView { CleanupReceiptView(receipt: receipt).padding(28) }
                        } else {
                            DisclosureGroup("Cleanup receipt", isExpanded: $showingReceipt) {
                                ScrollView { CleanupReceiptView(receipt: receipt).padding(.top, 8) }
                                    .frame(maxHeight: 210)
                            }
                            .padding(.horizontal, 28)
                            .padding(.bottom, 12)
                        }
                    }
                    if let result, !result.items.isEmpty {
                        let summary = selectionSummary(for: result.items, visibleIDs: ready?.ids)
                        filters(ready, summary: summary)
                        Divider()
                        if let ready {
                            if ready.items.isEmpty {
                                EmptyStateView("No matching files", systemImage: "line.3.horizontal.decrease.circle.fill", description: "Try another name, size, or date range.", action: { filter = CleanupReviewFilter() }, actionLabel: "Clear filters", tint: .accentColor)
                            } else {
                                List(ready.items) { item in
                                    CleanupFileRow(item: item)
                                        .listRowSeparator(.visible)
                                }
                                .listStyle(.inset)
                                .scrollContentBackground(.hidden)
                                .disabled(appState.scanState.isActive)
                            }
                        } else {
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityLabel("Filter cleanup files")
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        selectionBar(summary, rows: ready)
                    } else if appState.lastCleanupCategory == category {
                        Spacer(minLength: 0)
                    } else if result != nil {
                        EmptyStateView("No files found", systemImage: "checkmark.circle.fill", description: appState.hasFullDiskAccess ? "There are no cleanup items in this category." : "Some protected locations are unavailable. Full Disk Access allows a more complete scan.", tint: .accentColor)
                            .padding(.bottom, showsScanCTA ? 118 : 0)
                    } else if !appState.scanState.isActive {
                        EmptyStateView(
                            "See what is taking up space",
                            systemImage: category.icon,
                            description: "Scan first, then review the exact files before removing anything.",
                            tint: .accentColor
                        )
                        .padding(.bottom, showsScanCTA ? 118 : 0)
                    } else {
                        Spacer()
                    }
                }

                // First-time and "No files found" states use Smart Scan's round
                // bottom-centre Scan/Rescan button; results use the bottom bar.
                if showsScanCTA {
                    NinjaRoundCTA(
                        title: result == nil ? "Scan" : "Rescan",
                        tint: category.ninjaTint,
                        diameter: 112
                    ) {
                        appState.scanSingleCategory(category)
                    }
                    .accessibilityIdentifier("category.scan")
                    .padding(.bottom, 10)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                NinjaPageTitle(LocalizedStringKey(category.rawValue))
                Text(LocalizedStringKey(category.description))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let result {
                    Text("\(result.itemCount) items · \(result.formattedSize) found")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 12)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func filters(_ rows: CategoryFilteredRows?, summary: SelectionSummary) -> some View {
        VStack(spacing: 9) {
            HStack(spacing: 6) {
                TextField("Find a file or path", text: $filter.query)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(NinjaTheme.fieldSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(NinjaTheme.hairline, lineWidth: 1))
                    .accessibilityLabel("Filter cleanup files")
                if !filter.query.isEmpty {
                    Button { filter.query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.62))
                    }
                    .buttonStyle(.plain)
                    .help("Clear search")
                    .accessibilityLabel("Clear search")
                }
            }
            HStack(spacing: 12) {
                Picker("Size", selection: $filter.size) {
                    ForEach(CleanupSizeFilter.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                }
                .tint(NinjaTheme.controlGrey)
                .frame(maxWidth: 180)
                Picker("Modified", selection: $filter.age) {
                    ForEach(CleanupAgeFilter.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                }
                .tint(NinjaTheme.controlGrey)
                .frame(maxWidth: 210)
                Spacer(minLength: 0)
                Picker("Sort", selection: $filter.order) {
                    ForEach(CleanupSortOrder.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                }
                .tint(NinjaTheme.controlGrey)
                .frame(maxWidth: 185)
            }
            .controlSize(.small)
            HStack {
                if let rows {
                    Text("\(rows.items.count) of \(result?.itemCount ?? 0) items shown")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(summary.canSelectMore ? "Select visible" : "Deselect visible") {
                    guard let rows, rows.key == filterKey else { return }
                    appState.setSelection(summary.canSelectMore, for: rows.items)
                }
                .disabled(rows == nil || (!summary.canSelectMore && !summary.canDeselect) || appState.scanState.isActive)
                .buttonStyle(.ninjaText)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
    }

    private struct SelectionSummary {
        var count = 0
        var size: Int64 = 0
        var hidden = 0
        var canSelectMore = false
        var canDeselect = false
    }

    private func selectionSummary(for items: [CleanableItem], visibleIDs: Set<UUID>?) -> SelectionSummary {
        var summary = SelectionSummary()
        let selection = appState.cleanupRowSelection
        for item in items {
            let isVisible = visibleIDs?.contains(item.id) == true
            if selection.isSelected(item) {
                summary.count += 1
                summary.size += item.size
                if isVisible { summary.canDeselect = true }
                else if visibleIDs != nil { summary.hidden += 1 }
            } else if isVisible && !item.selectOnlyByHand && selection.isAvailable(item) {
                summary.canSelectMore = true
            }
        }
        return summary
    }

    private func selectionBar(_ summary: SelectionSummary, rows: CategoryFilteredRows?) -> some View {
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(summary.count) selected · \(ByteCountFormatter.string(fromByteCount: summary.size, countStyle: .file))")
                    .font(.headline.monospacedDigit())
                Text("Cleanup permanently removes files unless marked Move to Trash.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if summary.hidden > 0 {
                    Text("Includes \(summary.hidden) selected items hidden by filters.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Button("Cancel") { cancelCategoryResults() }
                .buttonStyle(NinjaButtonStyle(kind: .secondary, fullWidth: true))
                .frame(width: 116)
                .disabled(appState.scanState.isActive)
                .accessibilityIdentifier("category.cancel")
            Button {
                guard let rows, rows.key == filterKey, let result else { return }
                let selected = result.items.filter(appState.cleanupRowSelection.isSelected)
                guard !selected.isEmpty else { return }
                pendingReview = CleanupSelection(items: selected)
            } label: {
                Text("Delete now")
            }
            .buttonStyle(NinjaButtonStyle(kind: .destructive, fullWidth: true))
            .frame(width: 132)
            .disabled(rows == nil || summary.count == 0 || appState.scanState.isActive)
            .accessibilityIdentifier("category.deleteNow")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(NinjaTheme.barSurface)
        .animation(motionEnabled ? .easeOut(duration: 0.14) : nil, value: summary.count == 0)
        .overlay(alignment: .top) { Rectangle().fill(NinjaTheme.hairline).frame(height: 1) }
    }

    /// Bottom-bar Cancel: returns this category page to its original
    /// pre-scan state (empty-state copy + round Scan button).
    private func cancelCategoryResults() {
        filter = CleanupReviewFilter()
        showingReceipt = false
        pendingReview = nil
        appState.resetCategory(category)
    }

}

struct CategoryFilterKey: Equatable {
    let resultID: UUID
    let filter: CleanupReviewFilter
}

struct CategoryFilteredRows {
    let key: CategoryFilterKey
    let items: [CleanableItem]
    let ids: Set<UUID>
}

@MainActor
final class CategoryFilterState: ObservableObject {
    @Published private var snapshot: CategoryFilteredRows?
    private(set) var requested: CategoryFilterKey?
    private let worker = CategoryFilterWorker()

    func rows(for key: CategoryFilterKey?) -> CategoryFilteredRows? {
        guard let snapshot, snapshot.key == key else { return nil }
        return snapshot
    }

    func update(_ key: CategoryFilterKey?, items: [CleanableItem]) async {
        guard !Task.isCancelled else { return }
        requested = key
        guard let key else {
            snapshot = nil
            await worker.clear()
            return
        }
        guard snapshot?.key != key else { return }
        if !key.filter.query.isEmpty {
            do { try await Task.sleep(nanoseconds: 100_000_000) }
            catch { return }
        }
        guard requested == key, let rows = await worker.resolve(key, items: items),
              !Task.isCancelled, requested == key else { return }
        snapshot = rows
    }
}

private actor CategoryFilterWorker {
    private var resultID: UUID?
    private var order: CleanupSortOrder?
    private var ranked: [CleanableItem] = []

    func clear() {
        resultID = nil
        order = nil
        ranked = []
    }

    func resolve(_ key: CategoryFilterKey, items: [CleanableItem]) -> CategoryFilteredRows? {
        guard !Task.isCancelled else { return nil }
        if resultID != key.resultID || order != key.filter.order {
            ranked = key.filter.sorted(items)
            resultID = key.resultID
            order = key.filter.order
        }
        guard !Task.isCancelled else { return nil }
        let matches = key.filter.matching(ranked, isCancelled: { Task.isCancelled })
        guard !Task.isCancelled else { return nil }
        return CategoryFilteredRows(key: key, items: matches, ids: Set(matches.map(\.id)))
    }
}

private struct CleanupFileRow: View {
    @EnvironmentObject var appState: AppState
    let item: CleanableItem

    var body: some View {
        let available = appState.isCleanupItemAvailable(item)
        return HStack(spacing: 10) {
            Toggle("Select \(item.name)", isOn: appState.itemBinding(for: item))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .accessibilityLabel("Select \(item.name)")
                .disabled(!available)
            Image(systemName: available ? (item.isActionItem ? "terminal" : "doc") : "exclamationmark.triangle")
                .foregroundStyle(.secondary)
                .frame(width: 17)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(item.name)
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !item.isSelected && available {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(.secondary)
                            .help("Personal data or an optional cleanup action. Left unselected by default.")
                            .accessibilityLabel("Personal data or an optional cleanup action. Left unselected by default.")
                    }
                }
                Text(item.isActionItem ? String(localized: "Managed cleanup action") : (item.path as NSString).abbreviatingWithTildeInPath)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.path)
                if !available {
                    Text("Changed since review. Scan again to review this item.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 12)
            if let date = item.lastModified {
                Text(date.formatted(date: .numeric, time: .omitted))
                    .accessibilityLabel(date.formatted(date: .complete, time: .omitted))
                    .help(date.formatted(date: .complete, time: .shortened))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 78, alignment: .trailing)
            }
            Text(item.formattedSize)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .frame(width: 85, alignment: .trailing)
            if !item.isActionItem {
                Button { reveal() } label: { Image(systemName: "arrow.up.forward.square") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.68))
                    .help("Reveal in Finder")
                    .accessibilityLabel("Reveal \(item.name) in Finder")
            }
        }
        .padding(.vertical, 5)
        .contextMenu {
            if !item.isActionItem {
                Button("Reveal in Finder") { reveal() }
                Button("Copy path") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.path, forType: .string)
                }
                Divider()
                Button("Always exclude from cleanup") { appState.excludeFromCleanup(item) }
                    .disabled(appState.scanState.isActive)
            }
        }
    }

    private func reveal() {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
    }
}
