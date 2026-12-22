import SwiftUI

/// Uninstaller landing page: the full-width list of installed applications
/// with an explicit "View" column at the end. Choosing View on a row opens
/// that app's dedicated inner page (AppFilesView) where its related files
/// and folders are reviewed and removed — no more split-screen side panel.
struct AppListView: View {
    @EnvironmentObject var appState: AppState
    @State private var searchText = ""
    @Environment(\.interfaceMotionEnabled) private var motionEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum AppSortColumn { case name, size }
    @State private var sortColumn: AppSortColumn = .name
    @State private var sortAscending = true

    // Page transition between the installed-apps list and an app's inner page,
    // using the same directional slide + fade + springy settle as the sidebar
    // pages (tokens live in NinjaKit/NinjaNavigation.swift).
    @State private var viewingApp: InstalledApp?
    @State private var displayedApp: InstalledApp?
    @State private var pageOffset: CGFloat = 0
    @State private var pageOpacity: Double = 1
    @State private var pageGeneration = 0

    private var animates: Bool { motionEnabled && !reduceMotion }

    private var filteredApps: [InstalledApp] {
        let base: [InstalledApp]
        if searchText.isEmpty {
            base = appState.installedApps
        } else {
            let query = searchText.lowercased()
            base = appState.installedApps.filter {
                $0.appName.lowercased().contains(query) ||
                $0.bundleIdentifier.lowercased().contains(query)
            }
        }
        return base.sorted { lhs, rhs in
            switch sortColumn {
            case .name:
                let order = lhs.appName.localizedStandardCompare(rhs.appName)
                if order != .orderedSame {
                    return sortAscending ? order == .orderedAscending : order == .orderedDescending
                }
                return lhs.bundleIdentifier.localizedCaseInsensitiveCompare(rhs.bundleIdentifier) == .orderedAscending
            case .size:
                if lhs.size != rhs.size {
                    return sortAscending ? lhs.size < rhs.size : lhs.size > rhs.size
                }
                return lhs.appName.localizedStandardCompare(rhs.appName) == .orderedAscending
            }
        }
    }

    var body: some View {
        let matches = filteredApps
        ZStack {
            Group {
                if let app = displayedApp {
                    AppFilesView(app: app, onBack: { closeApp() })
                        .id(app.id)
                } else {
                    listPage(matches)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(y: pageOffset)
            .opacity(pageOpacity)
            .allowsHitTesting(pageOpacity > 0.5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Uninstaller")
        .onAppear {
            // A Finder Services "Uninstall with MacNinja" request (or returning
            // to Uninstaller while an app page was open) selects the app and
            // starts its scan outside this view — surface its inner page.
            if displayedApp == nil, viewingApp == nil, let app = appState.selectedApp {
                viewingApp = app
                displayedApp = app
            }
        }
        .onChange(of: appState.selectedApp?.id) { _ in
            guard let app = appState.selectedApp, viewingApp?.id != app.id else { return }
            viewingApp = app
            animate(to: app, goingDown: true)
        }
        .onDisappear {
            // Leaving the Uninstaller section mid-review: opening Uninstaller
            // again later should land on the installed-apps list, not the old
            // app's files. (Finder Services requests set selectedApp while
            // this view is off-screen and still open the app page onAppear.)
            guard viewingApp != nil else { return }
            pageGeneration &+= 1
            viewingApp = nil
            displayedApp = nil
            pageOffset = 0
            pageOpacity = 1
            appState.selectedApp = nil
            appState.discoveredFiles = []
            appState.selectedFiles = []
        }
    }

    // MARK: - Installed apps list page

    private func listPage(_ matches: [InstalledApp]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Title, count pill, expanding search and refresh share one row.
            HStack(spacing: 10) {
                NinjaPageTitle("Installed Apps")
                countPill(matches.count)
                Spacer(minLength: 12)
                NinjaExpandableSearch(
                    text: $searchText,
                    placeholder: "Search apps",
                    fieldIdentifier: "apps.search",
                    buttonIdentifier: "apps.searchButton",
                    width: 250,
                    height: 34
                )
                Button {
                    appState.loadInstalledApps()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise.circle.fill").labelStyle(.iconOnly)
                }
                .buttonStyle(NinjaIconButtonStyle(diameter: 34, fillOpacity: 0.10))
                .help("Refresh")
                .accessibilityLabel(Text("Refresh"))
            }
            .padding(.top, 16)
            .padding(.bottom, 14)

            appTable(matches)
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func countPill(_ count: Int) -> some View {
        Text(count.formatted())
            .font(.system(size: 12, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white.opacity(0.86))
            .contentTransition(.numericText())
            .padding(.horizontal, 9)
            .frame(minWidth: 28, minHeight: 22)
            .ninjaGlass(in: Capsule(), tier: .pill)
            .accessibilityLabel(Text(count.formatted()))
            .accessibilityIdentifier("apps.count")
    }

    private func appTable(_ matches: [InstalledApp]) -> some View {
        Group {
            if appState.isLoadingApps {
                VStack(spacing: 12) {
                    ProgressView(LocalizedStringKey("Loading installed apps..."))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if appState.installedApps.isEmpty {
                EmptyStateView(
                    "No Apps Found",
                    systemImage: "square.grid.2x2.fill",
                    description: "Could not find any installed applications.",
                    action: { appState.loadInstalledApps() },
                    actionLabel: "Retry"
                )
            } else if matches.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.title).foregroundStyle(.secondary).accessibilityHidden(true)
                    Text("No matching apps").font(.headline)
                    Button("Clear search") { searchText = "" }
                        .buttonStyle(.ninjaSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    tableHeader
                    Rectangle()
                        .fill(NinjaTheme.hairline)
                        .frame(height: 1)
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(matches.enumerated()), id: \.element.id) { index, app in
                                appRow(app)
                                if index < matches.count - 1 {
                                    Rectangle()
                                        .fill(NinjaTheme.hairline)
                                        .frame(height: 1)
                                        .padding(.leading, 46)
                                }
                            }
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .ninjaGlass(cornerRadius: 18, tier: .card)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Frosted table header matching the inner app-files grouped headers
    /// (translucent white tint over the glass panel, never the native grey
    /// NSTableView header). Application and Size are clickable sort headers.
    private var tableHeader: some View {
        HStack(spacing: 0) {
            sortHeader("Application", column: .name)
                .frame(maxWidth: .infinity, alignment: .leading)
            sortHeader("Size", column: .size)
                .frame(width: 120, alignment: .leading)
            Text("View")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.68))
                .frame(width: 104, alignment: .center)
        }
        .padding(.horizontal, 16)
        .frame(height: 34)
        .background(Color.white.opacity(0.055))
    }

    private func sortHeader(_ title: LocalizedStringKey, column: AppSortColumn) -> some View {
        let active = sortColumn == column
        return Button {
            if active {
                sortAscending.toggle()
            } else {
                sortColumn = column
                sortAscending = column == .name
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: active
                      ? (sortAscending ? "chevron.up" : "chevron.down")
                      : "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white.opacity(active ? 0.78 : 0.30))
                    .accessibilityHidden(true)
            }
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.white.opacity(active ? 0.88 : 0.68))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(title))
        .accessibilityLabel(Text(title))
        .accessibilityIdentifier("apps.sort.\(column == .name ? "name" : "size")")
    }

    private func appRow(_ app: InstalledApp) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(nsImage: app.icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 22, height: 22)
                    .accessibilityHidden(true)
                Text(app.appName)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(app.appName)
                    .accessibilityIdentifier("apps.name.\(app.bundleIdentifier)")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(app.formattedSize)
                .font(.system(size: 12.5).monospacedDigit())
                .foregroundStyle(.white.opacity(0.76))
                .frame(width: 120, alignment: .leading)

            // Explicit trailing action column: opens the app's own page for
            // selecting and removing its related files.
            Button {
                // Defer out of the row's event handling so the click finishes
                // cleanly before this list is swapped out for the app page.
                DispatchQueue.main.async { openApp(app) }
            } label: {
                HStack(spacing: 5) {
                    Text("View")
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(NinjaButtonStyle(kind: .secondary, fixedHeight: 28))
            .accessibilityIdentifier("apps.view.\(app.bundleIdentifier)")
            .accessibilityLabel(Text("View"))
            .help("View files for \(app.appName)")
            .frame(width: 104, alignment: .center)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 16)
        .frame(height: 40)
    }

    // MARK: - List ⇄ inner page navigation

    private func openApp(_ app: InstalledApp) {
        guard viewingApp?.id != app.id else { return }
        appState.selectedApp = app
        appState.scanForAppFiles(app)
        viewingApp = app
        animate(to: app, goingDown: true)
    }

    private func closeApp() {
        viewingApp = nil
        animate(to: nil, goingDown: false) {
            // Back on the list: clear the selection so a later visit (or an
            // onAppear) starts cleanly from the installed-apps list.
            appState.selectedApp = nil
            appState.discoveredFiles = []
            appState.selectedFiles = []
        }
    }

    /// Two-phase directional transition: outgoing page slides out + fades,
    /// then the incoming page enters from the opposite edge with a springy
    /// settle. With motion off the swap is instant.
    private func animate(to target: InstalledApp?, goingDown: Bool, onSwapped: (() -> Void)? = nil) {
        pageGeneration &+= 1
        let generation = pageGeneration

        func swapInstantly() {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                displayedApp = target
                pageOffset = 0
                pageOpacity = 1
            }
            onSwapped?()
        }

        guard animates else {
            swapInstantly()
            return
        }

        let exitOffset: CGFloat = goingDown ? -NinjaPageMotion.exitOffset : NinjaPageMotion.exitOffset
        let entryOffset: CGFloat = goingDown ? NinjaPageMotion.enterOffset : -NinjaPageMotion.enterOffset

        // 1. Outgoing page slides out and fades away.
        withAnimation(.easeIn(duration: NinjaPageMotion.exitDuration)) {
            pageOffset = exitOffset
            pageOpacity = 0
        }
        // 2. Swap in the new page at the entry edge (invisible, no animation),
        //    then glide it home with the springy bounce on the next tick.
        DispatchQueue.main.asyncAfter(deadline: .now() + NinjaPageMotion.exitDuration) {
            guard generation == pageGeneration else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                displayedApp = target
                pageOffset = entryOffset
                pageOpacity = 0
            }
            onSwapped?()
            DispatchQueue.main.async {
                guard generation == pageGeneration else { return }
                withAnimation(NinjaPageMotion.enterSpring) {
                    pageOffset = 0
                    pageOpacity = 1
                }
            }
        }
    }
}
