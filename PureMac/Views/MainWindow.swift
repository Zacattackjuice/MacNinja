import SwiftUI

struct MainWindow: View {
    @EnvironmentObject var appState: AppState
    @StateObject private var dashboardFilters = DashboardResultsFilters()
    @StateObject private var spaceExplorer = SpaceExplorerViewModel()
    @StateObject private var duplicateFinder = DuplicateFinderViewModel()
    @StateObject private var similarPhotos = SimilarPhotosViewModel()
    @ObservedObject private var permission = PermissionCoordinator.shared
    @ObservedObject private var updater = NinjaUpdater.shared
    @State private var selectedSection: AppSection? = .smartScan
    @State private var navigationHistory: [AppSection] = []
    // Page-transition choreography: `selectedSection` is the logical
    // selection (sidebar, palette, hints); `displayedSection` is the page
    // currently on screen, swapped between the slide-out and slide-in phases.
    @State private var displayedSection: AppSection? = .smartScan
    @State private var pageOffset: CGFloat = 0
    @State private var pageOpacity: Double = 1
    @State private var pageTransitionGeneration = 0
    @State private var showsToolSwitcher = false
    @State private var toolDestination: AppSection?
    @State private var returnFocus: ToolReturnFocus?
    @State private var cleanupExpanded = false
    @State private var advancedToolsExpanded = false
    @FocusState private var focusedSection: AppSection?
    @Environment(\.interfaceMotionEnabled) private var motionEnabled

    private static let cleanupCategories: [CleaningCategory] = [
        .systemJunk,
        .userCache,
        .mailAttachments,
        .trashBins,
        .largeFiles
    ]

    private static let advancedCategories: [CleaningCategory] =
        CleaningCategory.scannable.filter(\.isDeveloperCleanup)

    var body: some View {
        // MacNinja shell: ONE canvas spans sidebar + detail (both paint
        // transparent over it), and the whole window is clipped to a
        // large continuous radius over a transparent window (see
        // NinjaWindowChrome / hiddenTitleBar in PureMacApp) — the
        // one-piece window feel. Selection/focus/accessibility
        // behaviour is unchanged from the upstream split view.
        ZStack {
            NinjaCanvas(palette: selectedSection?.ninjaPalette ?? .brand)
            HStack(spacing: 0) {
                sidebar
                    .frame(width: NinjaTheme.sidebarWidth)
                // Subtle hairline that fades out top and bottom.
                NinjaSidebarDivider()
                detailContainer
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay(alignment: .topLeading) {
            // Custom traffic lights drawn inside the gradient
            // surface (the stock NSWindow buttons float outside the
            // rounded clip, so NinjaWindowChrome hides them).
            NinjaTrafficLights()
                .frame(width: 58, height: 14)
                .padding(.leading, 20)
                .padding(.top, 17)
        }
        .clipShape(RoundedRectangle(cornerRadius: NinjaTheme.radiusWindow, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: NinjaTheme.radiusWindow, style: .continuous)
                .strokeBorder(NinjaTheme.glassBorder, lineWidth: 1)
                .accessibilityHidden(true)
        )
        .background(NinjaWindowChrome())
        .frame(minWidth: 960, minHeight: 640)
        .tint(NinjaTheme.accent)
        // MacNinja is dark-only: no day/night appearance switching.
        .preferredColorScheme(.dark)
        // Up/Down arrow navigation across sidebar sections. Applied to the
        // root so it works whichever part of the custom sidebar holds
        // focus (upstream attached it to the sidebar List). Text fields
        // consume arrow keys before this fires.
        .onMoveCommand(perform: moveSelection)
        .appRemovalReviewPresentation()
        .sheet(isPresented: $showsToolSwitcher, onDismiss: finishToolSwitch) {
            ToolSwitcher(sections: sections(includingCollapsed: true), current: selectedSection) { section in
                toolDestination = section
                showsToolSwitcher = false
            } cancel: {
                showsToolSwitcher = false
            }
        }
        .onDisappear {
            spaceExplorer.cancel()
            duplicateFinder.cancelScan()
            duplicateFinder.leaveReview()
            similarPhotos.cancel()
        }
        .onChange(of: selectedSection) { section in
            if section != .duplicates { duplicateFinder.leaveReview() }
            transitionPage(to: section)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            appState.checkFullDiskAccess()
            permission.refreshStatus()
        }
        .onChange(of: appState.pendingExternalApp) { app in
            guard app != nil else { return }
            selectSection(.apps)
            appState.pendingExternalApp = nil
        }
        .onChange(of: appState.showUpdateSettings) { showUpdates in
            if showUpdates { selectSection(.settings) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ninjaOpenSection)) { notification in
            guard let section = notification.object as? AppSection else { return }
            WindowOpener.shared.clearPendingSection()
            navigationHistory.removeAll()
            selectSection(section)
        }
        .onAppear {
            if let pending = WindowOpener.shared.consumePendingSection() {
                navigationHistory.removeAll()
                selectSection(pending)
            } else if appState.showUpdateSettings {
                selectSection(.settings)
            } else if appState.pendingExternalApp != nil {
                selectSection(.apps)
                appState.pendingExternalApp = nil
            } else if let selectedSection {
                focusedSection = selectedSection
            }
        }
        .onChange(of: appState.cleanErrorIsFDAFixable) { isFDAFixable in
            guard isFDAFixable else { return }
            let pending = appState.pendingPermissionRetryItems
            appState.cleanError = nil
            appState.cleanErrorIsFDAFixable = false
            appState.requestFullDiskAccessAndRetry(
                items: pending,
                context: .cleanup(failedCount: pending.count)
            )
        }
        .alert("Couldn't clean everything", isPresented: Binding(
            get: { appState.cleanError != nil && !appState.cleanErrorIsFDAFixable },
            set: { if !$0 { appState.cleanError = nil } }
        )) {
            Button("OK", role: .cancel) { appState.cleanError = nil }
        } message: {
            Text(appState.cleanError ?? "")
        }
        .sheet(isPresented: Binding(
            get: { permission.isRequesting && permission.presentation == .mainWindow },
            set: { if !$0 && permission.presentation == .mainWindow { permission.dismiss(callRetry: false) } }
        )) {
            PermissionSheet()
        }
        // Extend the reskinned shell under the (hidden) title bar so the
        // visible rounded window reaches the top edge of the window frame —
        // no invisible dead strip above it.
        .ignoresSafeArea()
    }

    private var sidebar: some View {
        // Custom sidebar column: large glossy-tile rows in a
        // plain scroll stack (a system sidebar List constrained row
        // widths and clipped labels). Transparent over the shared root
        // canvas; Settings is pinned in the footer below the scroll area.
        VStack(spacing: 0) {
            Spacer(minLength: 0)
                .frame(height: 52) // clear of the floating traffic lights
            ScrollViewReader { scrollProxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 2) {
                        Color.clear
                            .frame(height: 0)
                            .id("sidebarTop")
                        // Care — Smart Scan is the first option; the
                        // original dashboard is now "Overview".
                        NinjaSidebarSectionHeader(title: "Care")
                        navRow(.smartScan, progress: smartScanProgress)
                        navRow(.cleaning(.smartScan))
                        navRow(.protection)
                        navRow(.webConnections)
                        navRow(.performance)
                        navRow(.apps, badge: appState.installedApps.isEmpty ? nil : appState.installedApps.count.formatted())

                        // Tools comes before Clean. My Tools hub: Space
                        // Explorer, Duplicate Finder, Similar Photos, Apple
                        // Features, App Updates and Time Machine live inside
                        // its body as containers.
                        NinjaSidebarSectionHeader(title: "Tools")
                            .padding(.top, 14)
                        navRow(.toolsHub, badge: toolsHubBadge)

                        // Clean — static caption; Cleanup (including
                        // Leftovers) and Developer Cleanup are collapsible
                        // parent items.
                        NinjaSidebarSectionHeader(title: "Clean")
                            .padding(.top, 14)
                        cleanupGroup("Cleanup", phosphor: "broom", categories: Self.cleanupCategories, expanded: $cleanupExpanded, includesLeftovers: true)
                        cleanupGroup("Developer Cleanup", phosphor: "wrench", categories: Self.advancedCategories, expanded: $advancedToolsExpanded)
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 16)
                }
                .onAppear {
                    // Always open with Smart Scan at the top; focuses and
                    // restored scroll offsets could otherwise leave the
                    // selected row clipped under the traffic lights.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        withAnimation(nil) {
                            scrollProxy.scrollTo("sidebarTop", anchor: .top)
                        }
                    }
                }
            }
            sidebarFooter
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onMoveCommand(perform: moveSelection)
        // Keyboard focus moves between custom sidebar rows with the arrow
        // keys; follow it with selection so Up/Down navigates like the
        // upstream List sidebar did.
        .onChange(of: focusedSection) { focused in
            guard let focused, focused != selectedSection else { return }
            selectSection(focused)
        }
        // Parent items Cleanup / Developer Cleanup expand automatically
        // when one of their children becomes the active section.
        .onChange(of: selectedSection) { section in
            guard let section else { return }
            withAnimation(motionEnabled ? MotionTokens.gentle : nil) {
                switch section {
                case .orphans:
                    cleanupExpanded = true
                case .cleaning(let category):
                    if Self.cleanupCategories.contains(category) { cleanupExpanded = true }
                    if Self.advancedCategories.contains(category) { advancedToolsExpanded = true }
                default:
                    break
                }
            }
        }
    }

    /// Collapsible parent item (Cleanup / Developer Cleanup) with its
    /// Phosphor glyph, label and chevron; children are indented rows.
    private func cleanupGroup(
        _ title: LocalizedStringKey, phosphor: String, categories: [CleaningCategory],
        expanded: Binding<Bool>, includesLeftovers: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                withAnimation(motionEnabled ? MotionTokens.gentle : nil) {
                    expanded.wrappedValue.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    NinjaPhosphorIcon(name: phosphor, fallbackSymbol: title == "Cleanup" ? "trash.fill" : "wrench.and.screwdriver.fill", size: 16)
                        .foregroundStyle(Color.white.opacity(0.8))
                        .frame(width: 18)
                        .accessibilityHidden(true)
                    Text(title)
                        .font(.system(size: 13.5, weight: .regular))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .rotationEffect(.degrees(expanded.wrappedValue ? 0 : -90))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 10)
                .frame(height: 38)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(title))
            .accessibilityValue(Text(LocalizedStringKey(expanded.wrappedValue ? "Expanded" : "Collapsed")))
            .accessibilityAddTraits(.isHeader)

            if expanded.wrappedValue {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(categories) { category in
                        let status = categoryScanProgress(for: category)
                        navRow(
                            .cleaning(category),
                            badge: sizeBadge(for: category),
                            isNested: true,
                            progress: status.progress,
                            progressIsIndeterminate: status.indeterminate
                        )
                    }
                    if includesLeftovers {
                        // Leftovers (orphaned files) lives inside Cleanup.
                        navRow(
                            .orphans,
                            badge: appState.orphanedFiles.isEmpty ? nil : appState.orphanedFiles.count.formatted(),
                            isNested: true,
                            progress: appState.isSearchingOrphans ? 0 : nil,
                            progressIsIndeterminate: appState.isSearchingOrphans
                        )
                    }
                }
                .padding(.leading, 22)
            }
        }
    }

    /// Inner pages reachable from the My Tools hub — the hub row stays
    /// highlighted as the parent while any of them is open.
    private static let myToolsChildren: [AppSection] = [
        .spaceExplorer, .duplicates, .similarPhotos, .appleFeatures, .appUpdates, .timeMachine, .schedule, .speedTest, .ports, .appleIntelligence
    ]

    /// Live Smart Scan progress for the sidebar row (visible on every page
    /// while a scan or cleanup is running).
    private var smartScanProgress: Double? {
        switch appState.scanState {
        case .scanning:
            // Single-category scans show their progress on the category row.
            return appState.activeCategoryScan == nil ? appState.scanProgress : nil
        case .cleaning:
            return appState.cleanProgress
        default:
            return nil
        }
    }

    /// Inline progress shown on the specific Developer Cleanup menu item
    /// while a single-category scan is running. Single-category scans do not
    /// report a per-file fraction, so the bar runs indeterminate until done.
    private func categoryScanProgress(for category: CleaningCategory) -> (progress: Double?, indeterminate: Bool) {
        guard case .scanning = appState.scanState,
              appState.activeCategoryScan == category else { return (nil, false) }
        return (0, true)
    }

    private func navRow(_ section: AppSection, badge: String? = nil, isNested: Bool = false,
                        progress: Double? = nil, progressIsIndeterminate: Bool = false) -> some View {
        // MacNinja reskin: large custom row with a bare Phosphor-fill
        // glyph. Selection, focus and accessibility behaviour unchanged;
        // identifiers preserved for UI tests (sidebar.<tool id>).
        let isSelected: Bool = {
            if section == .toolsHub, let selectedSection {
                return selectedSection == .toolsHub || Self.myToolsChildren.contains(selectedSection)
            }
            return selectedSection == section
        }()
        return NinjaSidebarRow(
            title: LocalizedStringKey(section.tool.name),
            phosphor: section.ninjaPhosphor,
            fallbackSymbol: section.tool.symbol,
            tint: section.ninjaTint,
            badge: badge,
            isSelected: isSelected,
            isFocused: focusedSection == section,
            isNested: isNested,
            accessibilityID: "sidebar.\(section.tool.id)",
            focus: $focusedSection,
            focusValue: section,
            progress: progress,
            progressIsIndeterminate: progressIsIndeterminate
        ) {
            selectSection(section)
        }
        .accessibilityLabel(Text(LocalizedStringKey(section.tool.name)))
        .accessibilityValue(Text(verbatim: badge ?? ""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func sections(includingCollapsed: Bool) -> [AppSection] {
        // Labels are never collapsible, so every sidebar row is always
        // visible. `includingCollapsed` only controls whether My Tools
        // children (not sidebar rows) are listed for the tool switcher.
        var sections: [AppSection] = [
            .smartScan,
            .cleaning(.smartScan),
            .protection,
            .webConnections,
            .performance,
            .apps
        ]
        sections.append(.toolsHub)
        if includingCollapsed {
            sections.append(contentsOf: Self.myToolsChildren)
        }
        sections.append(contentsOf: Self.cleanupCategories.map(AppSection.cleaning))
        sections.append(.orphans)
        sections.append(contentsOf: Self.advancedCategories.map(AppSection.cleaning))
        sections.append(.settings)
        return sections
    }

    private func selectSection(_ section: AppSection) {
        navigationHistory.removeAll()
        selectedSection = section
        focusedSection = section
    }

    private func navigateFromCurrentSection(to section: AppSection) {
        guard selectedSection != section else { return }
        if let selectedSection { navigationHistory.append(selectedSection) }
        selectedSection = section
        focusedSection = section
    }

    private func showToolSwitcher() {
        guard !showsToolSwitcher, let window = NSApp.keyWindow,
              window.attachedSheet == nil, window.sheetParent == nil else { return }
        returnFocus = ToolReturnFocus(window: window)
        showsToolSwitcher = true
    }

    private func finishToolSwitch() {
        if let section = toolDestination {
            selectSection(section)
        } else {
            returnFocus?.restore()
        }
        toolDestination = nil
        returnFocus = nil
    }

    private func moveSelection(_ direction: MoveCommandDirection) {
        let sections = sections(includingCollapsed: false)
        guard !sections.isEmpty else { return }
        let current = focusedSection ?? selectedSection
        let currentIndex = current.flatMap(sections.firstIndex(of:))
        let targetIndex: Int

        switch direction {
        case .up:
            targetIndex = max(0, (currentIndex ?? sections.count) - 1)
        case .down:
            targetIndex = min(sections.count - 1, (currentIndex ?? -1) + 1)
        default:
            return
        }

        selectSection(sections[targetIndex])
    }

    private var dashboardBadge: String? {
        switch appState.scanState {
        case .scanning: return String(localized: "Scanning")
        case .cleaning: return String(localized: "Cleaning")
        default: return nil
        }
    }

    private var toolsHubBadge: String? {
        if spaceExplorer.isScanning || duplicateFinder.state == .scanning || similarPhotos.isScanning {
            return String(localized: "Scanning")
        }
        return nil
    }

    private func sizeBadge(for category: CleaningCategory) -> String? {
        guard let size = appState.categoryResults[category]?.totalSize, size > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    private var sidebarFooter: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(NinjaTheme.hairline)
                .frame(height: 1)
                .padding(.horizontal, 18)
            if case .available(let release) = updater.state {
                Button {
                    appState.showUpdateSettings = true
                    selectSection(.settings)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(NinjaTheme.accentBright)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Update available")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.white)
                            Text(String(format: String(localized: "PureMac %@ is available"), release.displayVersion))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white.opacity(0.70))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.white.opacity(0.10))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(NinjaTheme.accent.opacity(0.45), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .accessibilityIdentifier("sidebar.update")
            }
            navRow(.settings)
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 14)
        }
    }

    // MARK: - Directional page transition (motion tokens: NinjaPageMotion in NinjaNavigation.swift)

    /// Visual sidebar order used to pick the slide direction: moving to a
    /// later item slides the content up, moving to an earlier item slides it
    /// down.
    private static let navigationOrder: [AppSection] = {
        var order: [AppSection] = [.smartScan, .cleaning(.smartScan), .protection, .webConnections, .performance, .apps, .toolsHub]
        order.append(contentsOf: myToolsChildren)
        order.append(contentsOf: cleanupCategories.map(AppSection.cleaning))
        order.append(.orphans)
        order.append(contentsOf: advancedCategories.map(AppSection.cleaning))
        order.append(.settings)
        return order
    }()

    private static func navigationRank(_ section: AppSection) -> Int? {
        navigationOrder.firstIndex(of: section)
    }

    /// Choreographs the page transition: the outgoing page slides (up when
    /// moving down the sidebar, down when moving up) and fades out, then the
    /// incoming page enters from the opposite edge and settles with a small
    /// spring bounce. With motion off the swap is instant.
    private func transitionPage(to section: AppSection?) {
        pageTransitionGeneration &+= 1
        let generation = pageTransitionGeneration

        func swapInstantly(to target: AppSection?) {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                displayedSection = target
                pageOffset = 0
                pageOpacity = 1
            }
        }

        guard let section, let current = displayedSection, current != section, motionEnabled else {
            if displayedSection != section {
                swapInstantly(to: section)
            } else if pageOpacity < 1 || pageOffset != 0 {
                // Re-selected the page that was on its way out: bring it back.
                withAnimation(motionEnabled ? NinjaPageMotion.enterSpring : nil) {
                    pageOffset = 0
                    pageOpacity = 1
                }
            }
            return
        }

        let goingDown: Bool
        if let fromRank = Self.navigationRank(current), let toRank = Self.navigationRank(section) {
            goingDown = toRank >= fromRank
        } else {
            goingDown = true
        }
        let exitOffset: CGFloat = goingDown ? -NinjaPageMotion.exitOffset : NinjaPageMotion.exitOffset
        let entryOffset: CGFloat = goingDown ? NinjaPageMotion.enterOffset : -NinjaPageMotion.enterOffset

        // 1. Outgoing page slides out and fades away.
        withAnimation(.easeIn(duration: NinjaPageMotion.exitDuration)) {
            pageOffset = exitOffset
            pageOpacity = 0
        }
        // 2. Swap in the new page at the entry edge (invisible, no animation),
        //    then glide it home with the springy bounce on the next runloop tick.
        DispatchQueue.main.asyncAfter(deadline: .now() + NinjaPageMotion.exitDuration) {
            guard generation == pageTransitionGeneration else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                displayedSection = section
                pageOffset = entryOffset
                pageOpacity = 0
            }
            DispatchQueue.main.async {
                guard generation == pageTransitionGeneration else { return }
                withAnimation(NinjaPageMotion.enterSpring) {
                    pageOffset = 0
                    pageOpacity = 1
                }
            }
        }
    }

    @ViewBuilder
    private var detailContainer: some View {
        detailView
            .id(displayedSection)
            // Keep the same top inset as before (the removed Search button
            // and relocated FDA container no longer occupy the top row):
            // page content must NOT shift upward when the search button
            // is gone.
            .padding(.top, 40)
            .environment(\.ninjaBackAction, backAction)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Directional slide + fade with a springy settle (never a hard
            // cut); the FDA pill below stays pinned while pages move.
            .offset(y: pageOffset)
            .opacity(pageOpacity)
            .allowsHitTesting(pageOpacity > 0.5)
            // No canvas here: the single root NinjaCanvas shows through, so
            // the gradient is continuous across sidebar and detail.
            .tint(NinjaTheme.accent)
            // Full Disk Access reminder: top-right corner of the body,
            // occupying the spot the removed Search button used to hold.
            .overlay(alignment: .topTrailing) {
                if showsFDAHint {
                    fdaPill
                        .padding(.top, 12)
                        .padding(.trailing, 16)
                        .transition(motionEnabled ? .opacity : .identity)
                }
            }
    }

    /// Pages where the Full Disk Access reminder is shown (hidden on
    /// Settings and Overview, as before).
    private var showsFDAHint: Bool {
        selectedSection != .settings && selectedSection != .cleaning(.smartScan) && !appState.hasFullDiskAccess
    }

    /// Back action handed to My Tools inner pages so their Back button can
    /// sit inline at the left of the page title.
    private var backAction: (() -> Void)? {
        guard !navigationHistory.isEmpty else { return nil }
        return {
            guard let previous = navigationHistory.popLast() else { return }
            selectedSection = previous
            focusedSection = previous
        }
    }

    @ViewBuilder
    private var detailView: some View {
        switch displayedSection {
        case .smartScan:
            NinjaSmartScanView(filters: dashboardFilters) { destination in
                navigateFromCurrentSection(to: destination)
            }
        case .apps:
            AppListView()
        case .orphans:
            OrphanListView()
        case .spaceExplorer:
            SpaceExplorerView(
                model: spaceExplorer,
                findDuplicates: { folder in
                    duplicateFinder.startScan(folder)
                    navigateFromCurrentSection(to: .duplicates)
                },
                canFindDuplicates: !duplicateFinder.isMovingToTrash
            )
        case .duplicates:
            DuplicateFinderView(model: duplicateFinder)
        case .similarPhotos:
            SimilarPhotosView(model: similarPhotos)
        case .protection:
            ProtectionView()
        case .webConnections:
            NinjaWebConnectionsView(store: .shared)
        case .speedTest:
            NinjaSpeedTestView()
        case .ports:
            NinjaPortsView()
        case .appleIntelligence:
            NinjaAppleIntelligenceView()
        case .performance:
            PerformanceView()
        case .appleFeatures:
            AppleFeaturesView()
        case .toolsHub:
            NinjaToolsHubView { destination in
                navigateFromCurrentSection(to: destination)
            }
        case .appUpdates:
            AppUpdatesView()
        case .timeMachine:
            NinjaTimeMachineView()
        case .schedule:
            NinjaScheduleView(scheduler: appState.scheduler)
        case .settings:
            SettingsView()
        case .cleaning(let category):
            if category == .smartScan {
                // Overview is a static dashboard: scan progress/results
                // belong to the dedicated Smart Scan page, never here.
                DashboardView(
                    filters: dashboardFilters,
                    onNavigate: { navigateFromCurrentSection(to: $0) },
                    overviewOnly: true
                )
            } else {
                CategoryDetailView(category: category)
            }
        case nil:
            EmptyStateView(
                "MacNinja",
                systemImage: "internaldrive.fill",
                description: "Select a tool from the sidebar."
            )
        }
    }

    /// Bottom-right Full Disk Access reminder: fully rounded frosted pill,
    /// red importance dot, small muted label and an underlined text action.
    private var fdaPill: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Color(ninjaHex: 0xFF453A))
                .frame(width: 7, height: 7)
                .shadow(color: Color(ninjaHex: 0xFF453A).opacity(0.6), radius: 3)
                .accessibilityHidden(true)
            Text("Enable full disk access")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.58))
                .lineLimit(1)
            Button {
                permission.requestAccess(context: .general) {
                    appState.checkFullDiskAccess()
                }
            } label: {
                Text("Enable")
                    .font(.system(size: 11, weight: .semibold))
                    .underline()
                    .foregroundStyle(.white.opacity(0.92))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("fda.enable")
            .accessibilityLabel(Text("Enable full disk access"))
        }
        .padding(.horizontal, 13)
        .frame(height: 34)
        .ninjaGlass(in: Capsule(), tier: .pill)
        .accessibilityElement(children: .contain)
    }
}

private struct ToolReturnFocus {
    weak var window: NSWindow?
    weak var view: NSView?

    init(window: NSWindow) {
        self.window = window
        if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor,
           let control = editor.delegate as? NSView {
            view = control
        } else {
            view = window.firstResponder as? NSView
        }
    }

    func restore() {
        guard let window, let view, view.window === window else { return }
        window.makeFirstResponder(view)
    }
}
