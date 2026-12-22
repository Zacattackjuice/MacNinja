import SwiftUI

/// View-side grouping of discovered leftovers into readable buckets.
/// Purely presentational — AppState's flat `discoveredFiles` stays the source
/// of truth so the removal/selection logic is untouched.
enum LeftoverGroup: String, CaseIterable, Identifiable {
    case application = "Application"
    case caches = "Caches"
    case appSupport = "Application Support"
    case preferences = "Preferences"
    case logs = "Logs"
    case containers = "Containers"
    case launchAgents = "Launch Agents"
    case other = "Other Files"

    var id: String { rawValue }

    static func categorize(_ url: URL) -> LeftoverGroup {
        let path = url.path
        if path.hasSuffix(".app") { return .application }
        if path.contains("/Caches/") { return .caches }
        if path.contains("/Application Support/") { return .appSupport }
        if path.contains("/Preferences/") { return .preferences }
        if path.contains("/Logs/") || path.contains("/DiagnosticReports/") { return .logs }
        if path.contains("/Containers/") || path.contains("/Group Containers/") { return .containers }
        if path.contains("/LaunchAgents/") || path.contains("/LaunchDaemons/") { return .launchAgents }
        return .other
    }
}

/// Uninstaller inner page for one installed app.
///
/// Full page layout (inline Back button left of the page title,
/// frosted-glass file panel, top-right Select All / Deselect All and a
/// footer with the selection summary + one "Remove" action). Selection and
/// removal logic is unchanged: it still drives `appState.selectedFiles` and
/// `appState.reviewSelectedAppFiles`, which presents the shared removal
/// review sheet. Individual rows have no per-file delete button — removal
/// happens in bulk through the checked selection.
struct AppFilesView: View {
    @EnvironmentObject var appState: AppState
    let app: InstalledApp
    /// Inline Back action (set when shown as the Uninstaller inner page).
    var onBack: (() -> Void)? = nil

    @State private var collapsedGroups: Set<LeftoverGroup> = []
    /// One-pass size cache so group headers and the selected-size counter
    /// don't re-stat the disk on every render.
    @State private var sizeCache: [URL: Int64] = [:]
    @Environment(\.interfaceMotionEnabled) private var motionEnabled

    private var totalSelectedSize: Int64 {
        appState.selectedFiles.reduce(Int64(0)) { total, url in
            total + (cachedSize(url) ?? 0)
        }
    }

    /// Discovered files bucketed for display, preserving the sorted order
    /// inside each bucket. Only non-empty groups are shown.
    private var groupedFiles: [(group: LeftoverGroup, urls: [URL])] {
        let buckets = Dictionary(grouping: appState.discoveredFiles, by: LeftoverGroup.categorize)
        return LeftoverGroup.allCases.compactMap { group in
            guard let urls = buckets[group], !urls.isEmpty else { return nil }
            return (group, urls)
        }
    }

    private var allSelected: Bool {
        !appState.discoveredFiles.isEmpty &&
        appState.discoveredFiles.allSatisfy { appState.selectedFiles.contains($0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 26)
                .padding(.top, 16)
                .padding(.bottom, 14)

            Rectangle()
                .fill(NinjaTheme.hairline)
                .frame(height: 1)

            if appState.isScanningAppFiles {
                scanningState
            } else if appState.discoveredFiles.isEmpty {
                EmptyStateView(
                    "No Related Files",
                    systemImage: "checkmark.circle.fill",
                    description: LocalizedStringKey(
                        String(format: String(localized: "No additional files found for %@."), app.appName)
                    ),
                    tint: Tint.green
                )
            } else {
                filesPanel
                    .disabled(!appState.canBeginAppRemoval)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: appState.discoveredFiles) {
            let urls = appState.discoveredFiles
            let task = Task.detached(priority: .utility) {
                var sizes: [URL: Int64] = [:]
                for url in urls {
                    guard !Task.isCancelled else { break }
                    sizes[url] = FileSizeCalculator.size(of: url)
                }
                return sizes
            }
            let sizes = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
            guard !Task.isCancelled else { return }
            sizeCache = sizes
        }
    }

    // MARK: - Header (inline Back · app identity · Select All / Deselect All)

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            if let onBack {
                NinjaBackButton(action: onBack)
                    .accessibilityIdentifier("apps.back")
            }

            appIconTile

            VStack(alignment: .leading, spacing: 3) {
                NinjaPageTitle(verbatim: app.appName)
                HStack(spacing: 8) {
                    Text(verbatim: app.bundleIdentifier)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Text(verbatim: "·")
                        .foregroundStyle(.white.opacity(0.4))
                        .accessibilityHidden(true)
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([app.path])
                    } label: {
                        Label((app.path.path as NSString).abbreviatingWithTildeInPath, systemImage: "folder.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.86))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.plain)
                    .help("Reveal in Finder")
                    .accessibilityLabel(Text("Reveal in Finder"))
                    .accessibilityValue(Text(verbatim: app.path.path))
                }
            }

            Spacer(minLength: 16)

            // Bulk selection controls sit at the top right of the page.
            HStack(spacing: 8) {
                Button {
                    appState.selectedFiles = Set(appState.discoveredFiles)
                } label: {
                    Text("Select All")
                }
                .buttonStyle(NinjaButtonStyle(kind: .secondary, fixedHeight: 32))
                .disabled(appState.discoveredFiles.isEmpty || allSelected)
                .accessibilityIdentifier("apps.selectAll")

                Button {
                    appState.selectedFiles.removeAll()
                } label: {
                    Text("Deselect All")
                }
                .buttonStyle(NinjaButtonStyle(kind: .secondary, fixedHeight: 32))
                .disabled(appState.selectedFiles.isEmpty)
                .accessibilityIdentifier("apps.deselectAll")
            }
        }
    }

    private var appIconTile: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.24), Color.white.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.42), Color.white.opacity(0.10)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
                .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
            Image(nsImage: app.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)
        }
        .frame(width: 52, height: 52)
    }

    // MARK: - Scanning state

    private var scanningState: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.regular)
            Text("Scanning for related files...")
                .font(.system(size: 15, weight: .semibold))
            Text(checkingLocationsText(count: appState.currentAppFileSearchLocationCount))
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 36)
        .padding(.vertical, 28)
        .ninjaGlass(cornerRadius: 20, tier: .card)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Files panel (clipped scroll area + footer)

    private var filesPanel: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(groupedFiles.enumerated()), id: \.element.group) { index, entry in
                        if index > 0 {
                            Rectangle()
                                .fill(NinjaTheme.hairline)
                                .frame(height: 1)
                                .padding(.leading, 16)
                        }
                        groupSection(entry.group, urls: entry.urls)
                    }
                }
                .padding(.vertical, 2)
            }
            footer
        }
        // Rows are clipped above the footer bar (the bar is a sibling, not
        // an overlay), and the whole panel sits on a frosted glass surface.
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .ninjaGlass(cornerRadius: 18, tier: .card)
        .padding(.horizontal, 26)
        .padding(.top, 16)
        .padding(.bottom, 20)
    }

    // MARK: - Grouped rows

    @ViewBuilder
    private func groupSection(_ group: LeftoverGroup, urls: [URL]) -> some View {
        let expanded = !collapsedGroups.contains(group)
        let groupSize = urls.reduce(Int64(0)) { $0 + (cachedSize($1) ?? 0) }
        let groupAllSelected = urls.allSatisfy { appState.selectedFiles.contains($0) }

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Toggle(isOn: Binding(
                    get: { groupAllSelected },
                    set: { selected in
                        if selected {
                            appState.selectedFiles.formUnion(urls)
                        } else {
                            appState.selectedFiles.subtract(urls)
                        }
                    }
                )) {
                    EmptyView()
                }
                .toggleStyle(.checkbox)
                .labelsHidden()
                .scaleEffect(1.15)
                .padding(.trailing, 2)
                .accessibilityLabel(Text(LocalizedStringKey(group.rawValue)))

                Button {
                    toggleExpansion(group)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.62))
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                            .frame(width: 12)
                            .accessibilityHidden(true)
                        Text(LocalizedStringKey(group.rawValue))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(urls.count.formatted())
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.72))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.10), in: Capsule())
                        Spacer(minLength: 8)
                        if urls.allSatisfy({ sizeCache[$0] != nil }) {
                            Text(ByteCountFormatter.string(fromByteCount: groupSize, countStyle: .file))
                                .font(.system(size: 13, weight: .medium).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.84))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(LocalizedStringKey(group.rawValue)))
                .accessibilityValue(Text(LocalizedStringKey(expanded ? "Expanded" : "Collapsed")))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(Color.white.opacity(0.055))

            if expanded {
                VStack(spacing: 0) {
                    ForEach(Array(urls.enumerated()), id: \.element) { index, fileURL in
                        if index > 0 {
                            Rectangle()
                                .fill(NinjaTheme.hairline)
                                .frame(height: 1)
                                .padding(.leading, 48)
                        }
                        FileRow(
                            fileURL: fileURL,
                            isSelected: fileSelectionBinding(for: fileURL),
                            fileSize: cachedSize(fileURL),
                            showsRemoveButton: false
                        )
                        .padding(.horizontal, 6)
                        .transition(
                            !motionEnabled
                                ? .identity
                                : .asymmetric(
                                    insertion: .opacity,
                                    removal: .move(edge: .leading).combined(with: .opacity)
                                )
                        )
                    }
                }
            }
        }
    }

    private func toggleExpansion(_ group: LeftoverGroup) {
        let change = {
            if collapsedGroups.contains(group) {
                collapsedGroups.remove(group)
            } else {
                collapsedGroups.insert(group)
            }
        }
        if motionEnabled {
            withAnimation(.easeOut(duration: 0.16)) { change() }
        } else {
            change()
        }
    }

    // MARK: - Footer (selection summary · Remove)

    private var footer: some View {
        let selected = appState.selectedFiles.count
        let all = appState.discoveredFiles.count
        let sizesReady = selected > 0 && appState.selectedFiles.allSatisfy { sizeCache[$0] != nil }
        let selectedSize = sizesReady ? ByteCountFormatter.string(fromByteCount: totalSelectedSize, countStyle: .file) : nil

        return HStack(spacing: 10) {
            HStack(spacing: 6) {
                Text("\(selected) of \(all) selected")
                    .accessibilityIdentifier("apps.selectionSummary")
                if let selectedSize {
                    Text(verbatim: "·").accessibilityHidden(true)
                    Text(selectedSize)
                }
            }
            .font(.system(size: 12, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.78))

            Spacer(minLength: 8)

            // "Review Selected Files" was renamed to the clearer "Remove";
            // it still opens the shared removal review sheet. Destructive
            // actions share the subtle red-tinted frosted style everywhere.
            Button {
                appState.reviewSelectedAppFiles(appState.selectedFiles)
            } label: {
                Text("Remove")
            }
            .buttonStyle(.ninjaDestructive)
            .disabled(appState.selectedFiles.isEmpty)
            .accessibilityIdentifier("apps.remove")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(NinjaTheme.barSurface)
        .overlay(alignment: .top) { Rectangle().fill(NinjaTheme.hairline).frame(height: 1) }
    }

    private func checkingLocationsText(count: Int) -> String {
        String(format: String(localized: "Checking %lld locations..."), Int64(count))
    }

    private func fileSelectionBinding(for url: URL) -> Binding<Bool> {
        Binding(
            get: { appState.selectedFiles.contains(url) },
            set: { selected in
                if selected {
                    appState.selectedFiles.insert(url)
                } else {
                    appState.selectedFiles.remove(url)
                }
            }
        )
    }

    private func cachedSize(_ url: URL) -> Int64? {
        sizeCache[url]
    }
}

/// File row shared by the Uninstaller inner page (bulk selection — no per-row
/// delete button) and the Leftovers page (keeps its per-row review button).
struct FileRow: View {
    let fileURL: URL
    @Binding var isSelected: Bool
    let fileSize: Int64?
    var onRemove: (() -> Void)? = nil
    var onReveal: (() -> Void)? = nil
    /// The Uninstaller inner page hides the bin button: removal happens only
    /// through the checked selection + footer Remove action.
    var showsRemoveButton: Bool = true

    var body: some View {
        HStack(spacing: 10) {
            // 25% larger checkbox, matching the Smart Scan results rows.
            Toggle(isOn: $isSelected) { EmptyView() }
                .toggleStyle(.checkbox)
                .labelsHidden()
                .scaleEffect(1.25)
                .padding(.trailing, 2)
                .accessibilityLabel(Text(verbatim: fileURL.lastPathComponent))
                .accessibilityIdentifier("apps.fileSelect.\(fileURL.lastPathComponent)")

            // Name, location and size form one clickable area that toggles
            // the row's checkbox.
            Button {
                isSelected.toggle()
            } label: {
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: fileURL.path))
                        .resizable()
                        .frame(width: 18, height: 18)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fileURL.lastPathComponent)
                            .font(.system(size: 13.5))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(fileURL.lastPathComponent)
                            .accessibilityIdentifier("apps.fileName.\(fileURL.lastPathComponent)")
                        Text((fileURL.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.56))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(fileURL.path)
                            .accessibilityLabel(Text(verbatim: fileURL.path))
                    }
                    Spacer(minLength: 8)
                    if let size = fileSize {
                        Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                            .font(.system(size: 12.5).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.78))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: fileURL.lastPathComponent))
            .accessibilityValue(Text(LocalizedStringKey(isSelected ? "Selected" : "Not selected")))

            Button {
                if let onReveal { onReveal() } else { NSWorkspace.shared.activateFileViewerSelecting([fileURL]) }
            } label: {
                Label("Reveal in Finder", systemImage: "folder.fill")
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(.white.opacity(0.60))
            .buttonStyle(.plain)
            .help("Reveal in Finder")
            .accessibilityLabel(Text("Reveal in Finder"))

            if showsRemoveButton, let onRemove {
                Button(action: onRemove) {
                    Label("Review this file", systemImage: "trash.fill")
                }
                .labelStyle(.iconOnly)
                .foregroundStyle(Color(ninjaHex: 0xFCA5A5).opacity(0.90))
                .buttonStyle(.plain)
                .help("Review this file")
                .accessibilityIdentifier("apps.fileReview.\(fileURL.lastPathComponent)")
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
    }
}
