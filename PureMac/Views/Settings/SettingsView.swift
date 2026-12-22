import AppKit
import SwiftUI
import ServiceManagement
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    /// The dedicated macOS Settings window owns its permission sheet. The main
    /// window already presents the shared coordinator's sheet for every page.
    var standalone = false
    @ObservedObject private var permission = PermissionCoordinator.shared
    @State private var selectedTab = SettingsTab.general
    @Environment(\.interfaceMotionEnabled) private var motionEnabled

    private enum SettingsTab: String, CaseIterable, Identifiable {
        case general = "General"
        case notifications = "Notifications"
        case tray = "Tray"
        case cleaning = "Cleaning"
        case about = "Updates"

        var id: String { rawValue }
        var icon: String {
            switch self {
            case .general: return "slider.horizontal.3"
            case .notifications: return "bell"
            case .tray: return "menubar.rectangle"
            case .cleaning: return "trash"
            case .about: return "arrow.triangle.2.circlepath"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // The standard Settings window already carries the title; only the
            // sidebar page repeats it as a header.
            if !standalone {
                HStack(spacing: 14) {

                    NinjaPageTitle("Settings")
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(String(format: String(localized: "Version %@"), NinjaUpdater.installedVersion))
                        Text(String(format: String(localized: "Build %@"), NinjaUpdater.installedBuild))
                            .foregroundStyle(.tertiary)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                }
                .padding(.horizontal, 4)
            }

            // Same frosted tab component used across Protection, Performance,
            // and the other MacNinja pages.
            NinjaTabBar(
                tabs: SettingsTab.allCases.map {
                    NinjaTab(value: $0, title: LocalizedStringKey($0.rawValue), systemImage: $0.icon)
                },
                selection: $selectedTab
            )
            .accessibilityIdentifier("settings.tabs")

            Group {
                switch selectedTab {
                case .general: GeneralSettingsView(permissionPresentation: standalone ? .settingsWindow : .mainWindow)
                case .notifications: NotificationSettingsView()
                case .tray: TraySettingsView()
                case .cleaning: CleaningSettingsView()
                case .about: AboutSettingsView()
                }
            }
            .id(selectedTab)
            .transition(.opacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .animation(motionEnabled ? .easeOut(duration: 0.18) : nil, value: selectedTab)
        }
        .padding(24)
        .frame(maxWidth: 960)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // In the main window Settings sits transparently over the shared
        // animated section canvas like every other page; only the standalone
        // Settings window paints its own canvas.
        .background {
            if standalone {
                NinjaCanvas(palette: .blue)
            }
        }
        .tint(Color(ninjaHex: NinjaPalette.blue.iconHex))
        .navigationTitle("Settings")
        .onAppear { showRequestedUpdates() }
        .onChange(of: appState.showUpdateSettings) { _ in showRequestedUpdates() }
        .sheet(isPresented: Binding(
            get: { standalone && permission.isRequesting && permission.presentation == .settingsWindow },
            set: { if !$0 && standalone && permission.presentation == .settingsWindow { permission.dismiss(callRetry: false) } }
        )) { PermissionSheet() }
    }

    private func showRequestedUpdates() {
        if !standalone && appState.showUpdateSettings {
            selectedTab = .about
            appState.showUpdateSettings = false
        }
    }
}

// MARK: - General

enum SearchSensitivity: String, CaseIterable, Identifiable, Codable {
    case strict = "Strict"
    case enhanced = "Enhanced"
    case deep = "Deep"

    var id: String { rawValue }

    var description: String {
        switch self {
        case .strict: return "Exact bundle ID and name matches only. Safest option."
        case .enhanced: return "Includes partial name matching and bundle ID components."
        case .deep: return "Includes company name, entitlements, and team identifier matching."
        }
    }
}

struct GeneralSettingsView: View {
    var permissionPresentation: PermissionCoordinator.Presentation = .mainWindow
    @EnvironmentObject private var appState: AppState
    @ObservedObject private var permission = PermissionCoordinator.shared
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?
    @AppStorage("settings.general.searchSensitivity") private var sensitivity: SearchSensitivity = .enhanced
    @AppStorage("settings.general.animateInterface") private var animateInterface = true
    @AppStorage("settings.general.menuBarMonitor") private var menuBarMonitor = false
    @AppStorage(Haptics.soundEffectsKey) private var soundEffects = true
    @AppStorage(AppLanguage.preferenceKey) private var appLanguageRaw = AppLanguage.current.rawValue
    private var languageNeedsRelaunch: Bool { appState.settingsNeedLanguageRestart }
    @Environment(\.interfaceMotionEnabled) private var motionEnabled

    var body: some View {
        Form {
            // MacNinja is dark-only — the upstream Light/Dark/System
            // appearance picker is intentionally not shown.
            Section("Appearance") {
                Toggle("Animate interface transitions", isOn: $animateInterface)
                    .accessibilityLabel(Text("Animate interface transitions"))
                    .accessibilityIdentifier("settings.animateInterface")
            }

            Section("Full Disk Access") {
                HStack(spacing: 12) {
                    ToolSymbol(systemName: appState.hasFullDiskAccess ? "checkmark.shield.fill" : "lock.shield",
                             tint: appState.hasFullDiskAccess ? Tint.green : Tint.orange, size: 32)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(LocalizedStringKey(appState.hasFullDiskAccess ? "Full access" : "Limited access"))
                            .font(.system(size: 13, weight: .semibold))
                        Text(LocalizedStringKey(appState.hasFullDiskAccess ? "Ready for protected locations" : "Some locations are unavailable"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Check access") { refreshAccess() }
                        .buttonStyle(.ninjaSecondary)
                    if !appState.hasFullDiskAccess {
                        Button("Set up") {
                            permission.requestAccess(context: .general, presentation: permissionPresentation) { refreshAccess() }
                        }
                        .buttonStyle(.ninjaPrimary)
                    }
                }
            }

            Section("Language") {
                Picker("Language", selection: appLanguageBinding) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(LocalizedStringKey(language.displayName)).tag(language)
                    }
                }
                .tint(NinjaTheme.controlGrey)

                if languageNeedsRelaunch {
                    Text("Restart PureMac to apply the selected language.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .transition(.opacity.combined(with: .move(edge: .top)))

                    Button("Relaunch Now") {
                        relaunchApp()
                    }
                    .buttonStyle(.ninjaSecondary)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }

            Section("Startup") {
                Toggle("Launch PureMac at login", isOn: launchAtLoginBinding)
                if loginStatus == .requiresApproval {
                    LabeledContent("Approval required") {
                        Button("Login Items Settings") { SMAppService.openSystemSettingsLoginItems() }
                            .buttonStyle(.ninjaSecondary)
                    }
                }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }

            Section("App Scanning") {
                Picker("Search sensitivity", selection: $sensitivity) {
                    ForEach(SearchSensitivity.allCases) { level in
                        VStack(alignment: .leading) {
                            Text(LocalizedStringKey(level.rawValue))
                            Text(LocalizedStringKey(level.description))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .tag(level)
                    }
                }
                .pickerStyle(.radioGroup)
            }

            Section("System Monitor") {
                Toggle("Show system monitor in menu bar", isOn: menuBarMonitorBinding)
                Text("Live CPU, memory, and disk meters in the menu bar. PureMac keeps running in the background while this is on.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Sound") {
                Toggle("Play sound effects", isOn: $soundEffects)
            }

        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onAppear { refreshAccess() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshAccess()
        }
        .animation(motionEnabled ? .easeInOut(duration: 0.22) : nil,
                   value: languageNeedsRelaunch)
    }

    private func refreshAccess() {
        loginStatus = SMAppService.mainApp.status
        appState.checkFullDiskAccess()
        permission.refreshStatus()
    }

    private var menuBarMonitorBinding: Binding<Bool> {
        Binding(
            get: { menuBarMonitor },
            set: { newValue in
                menuBarMonitor = newValue
                // Tell AppDelegate to add/remove the status item without relaunch.
                NotificationCenter.default.post(name: .pureMacMenuBarMonitorChanged, object: nil)
            }
        )
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { loginStatus == .enabled || loginStatus == .requiresApproval },
            set: toggleLaunchAtLogin
        )
    }

    private var appLanguageBinding: Binding<AppLanguage> {
        Binding(
            get: { AppLanguage(rawValue: appLanguageRaw) ?? .system },
            set: { newValue in
                appLanguageRaw = newValue.rawValue
                applyLanguage(newValue)
            }
        )
    }

    private func toggleLaunchAtLogin(_ enabled: Bool) {
        loginError = nil
        defer { loginStatus = SMAppService.mainApp.status }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            Logger.shared.log("Failed to \(enabled ? "enable" : "disable") launch at login: \(error.localizedDescription)", level: .error)
            loginError = error.localizedDescription
        }
    }

    private func applyLanguage(_ language: AppLanguage) {
        AppLanguagePreferences.apply(language)
        appState.settingsNeedLanguageRestart = language != appState.languageAtLaunch
    }

    private func relaunchApp() {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            NSApp.terminate(nil)
            return
        }

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        task.arguments = ["-n", Bundle.main.bundleURL.path]

        do {
            try task.run()
            NSApp.terminate(nil)
        } catch {
            Logger.shared.log("Failed to relaunch PureMac: \(error.localizedDescription)", level: .error)
        }
    }
}

// MARK: - Notifications

struct NotificationSettingsView: View {
    @StateObject private var preferences = NinjaNotificationPreferences()
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined

    var body: some View {
        Form {
            Section("Notifications") {
                Text("MacNinja can alert you when an app needs security approval, a scheduled clean is due, storage reaches a milestone, memory is over 75% or a new port opens.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                notificationRow
            }

            Section("Notification Types") {
                Text("Choose which alerts MacNinja can send. Changes apply immediately.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(NinjaNotificationKind.allCases) { kind in
                    Toggle(isOn: Binding(
                        get: { preferences.isEnabled(kind) },
                        set: { preferences.setEnabled(kind, $0) }
                    )) {
                        HStack(spacing: 10) {
                            Image(systemName: kind.systemImage)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color(ninjaHex: 0x67E8F9))
                                .frame(width: 22)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.title)
                                    .font(.system(size: 13, weight: .medium))
                                Text(kind.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .toggleStyle(.switch)
                    .tint(NinjaTheme.accent)
                    .accessibilityLabel(Text(kind.title))
                    .accessibilityIdentifier("settings.notifications.\(kind.rawValue)")
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onAppear {
            preferences.reload()
            refreshNotificationStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshNotificationStatus()
        }
    }

    private func refreshNotificationStatus() {
        Task {
            notificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        }
    }

    @ViewBuilder
    private var notificationRow: some View {
        switch notificationStatus {
        case .authorized, .provisional, .ephemeral:
            Label("Notifications are on", systemImage: "checkmark.circle.fill")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Color(ninjaHex: 0x34D399))
                .accessibilityIdentifier("settings.notifications.on")
        case .denied:
            HStack {
                Text("Notifications are off.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Open Notification Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.ninjaSecondary)
                .accessibilityIdentifier("settings.notifications.openSystemSettings")
            }
        default:
            HStack {
                Text("Notifications are off.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Allow notifications") {
                    Task {
                        notificationStatus = await NinjaNotifier.requestAuthorization()
                    }
                }
                .buttonStyle(.ninjaSecondary)
                .accessibilityIdentifier("settings.notifications.allow")
            }
        }
    }
}

// MARK: - Tray

struct TraySettingsView: View {
    @StateObject private var preferences = NinjaTrayCardPreferences()

    var body: some View {
        Form {
            Section("Tray Cards") {
                Text("Choose which cards appear in the menu-bar tray panel. Changes apply immediately.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(NinjaTrayCard.allCases) { card in
                    Toggle(isOn: Binding(
                        get: { preferences.isVisible(card) },
                        set: { preferences.setVisible(card, $0) }
                    )) {
                        HStack(spacing: 10) {
                            Image(systemName: card.systemImage)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color(ninjaHex: 0x67E8F9))
                                .frame(width: 22)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(card.title)
                                    .font(.system(size: 13, weight: .medium))
                                Text(card.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .toggleStyle(.switch)
                    .tint(NinjaTheme.accent)
                    .accessibilityLabel(Text(card.title))
                    .accessibilityIdentifier("settings.tray.card.\(card.rawValue)")
                }
            }

            Section("Reset") {
                HStack {
                    Text(verbatim: "\(preferences.visible.count) of \(NinjaTrayCard.allCases.count) cards visible")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Show All Cards") {
                        preferences.resetAll()
                    }
                    .buttonStyle(.ninjaSecondary)
                    .disabled(preferences.visible.count == NinjaTrayCard.allCases.count)
                    .accessibilityIdentifier("settings.tray.showAll")
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onAppear { preferences.reload() }
    }
}

// MARK: - Cleaning

struct CleaningSettingsView: View {
    @EnvironmentObject var appState: AppState
    @AppStorage("settings.cleaning.skipHiddenFiles") private var skipHiddenFiles = true
    @AppStorage("settings.cleaning.largeFileThreshold") private var largeFileThresholdMB: Int = 100
    @AppStorage("settings.cleaning.oldFileMonths") private var oldFileMonths: Int = 12

    private static let excludedFoldersKey = "settings.cleaning.largeFileExcludedFolders"
    @State private var excludedFolders: [String] = []

    var body: some View {
        Form {
            Section("File Discovery") {
                Toggle("Skip hidden files during scan", isOn: $skipHiddenFiles)
            }

            Section("Large Files") {
                Stepper(
                    String(format: String(localized: "Minimum size: %lld MB"), Int64(largeFileThresholdMB)),
                    value: $largeFileThresholdMB,
                    in: 10...1000,
                    step: 10
                )
                Stepper(
                    String(format: String(localized: "Files older than: %lld months"), Int64(oldFileMonths)),
                    value: $oldFileMonths,
                    in: 1...60
                )
            }

            Section("Excluded Folders") {
                if excludedFolders.isEmpty {
                    Text("Files inside these folders are skipped from the Large & Old Files scan (Downloads, Documents, Desktop).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(excludedFolders, id: \.self) { folder in
                        HStack(spacing: 8) {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(.secondary)
                            Text((folder as NSString).abbreviatingWithTildeInPath)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(folder)
                            Spacer()
                            Button {
                                removeExcludedFolder(folder)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.white.opacity(0.68))
                            }
                            .buttonStyle(.plain)
                            .help(String(localized: "Remove from exclusions"))
                        }
                    }
                }
                Button("Add Folder…") { addExcludedFolder() }
                    .buttonStyle(.ninjaSecondary)
            }

            Section("Cleanup Exclusions") {
                Text("Excluded paths and folders containing them stay out of manual and scheduled cleanup. Right-click a cleanup result to exclude it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if appState.excludedCleanupPaths.isEmpty {
                    Text("No excluded paths").foregroundStyle(.secondary)
                }
                ForEach(appState.excludedCleanupPaths, id: \.self) { path in
                    HStack {
                        Text((path as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(path)
                        Spacer()
                        Button("Remove") { appState.removeCleanupExclusion(path) }
                            .buttonStyle(.ninjaTextDestructive)
                            .disabled(appState.scanState.isActive)
                    }
                }
            }

            Section("Orphan Finder") {
                HStack {
                    // Read the live count directly (it's a UserDefaults-backed
                    // computed property on AppState) so it stays correct when
                    // orphans are ignored from the Orphans view while this tab
                    // is open. AppState fires objectWillChange on both ignore
                    // (via @Published orphanedFiles) and clear, re-rendering this.
                    Text(String(format: String(localized: "Ignored orphans: %lld"), Int64(appState.ignoredOrphanCount)))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Forget Ignored") {
                        appState.clearIgnoredOrphans()
                    }
                    .buttonStyle(.ninjaText)
                    .disabled(appState.ignoredOrphanCount == 0)
                }
                Text("Ignored files won't appear in future orphan scans.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onAppear {
            excludedFolders = UserDefaults.standard.stringArray(forKey: Self.excludedFoldersKey) ?? []
        }
    }

    private func persistExcludedFolders() {
        UserDefaults.standard.set(excludedFolders, forKey: Self.excludedFoldersKey)
    }

    private func addExcludedFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Add Folder…")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !excludedFolders.contains(url.path) {
            excludedFolders.append(url.path)
        }
        persistExcludedFolders()
    }

    private func removeExcludedFolder(_ folder: String) {
        excludedFolders.removeAll { $0 == folder }
        persistExcludedFolders()
    }
}

// MARK: - About

struct AboutSettingsView: View {
    @State private var showingNotices = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    NinjaBrandMark(size: 68, glows: true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("MacNinja")
                            .font(.title2.bold())
                        Text(
                            String(
                                format: String(localized: "Version %@"),
                                NinjaUpdater.installedVersion
                            )
                        )
                            .foregroundStyle(.secondary)
                        Text("Free, open-source Mac care app. A reskin of PureMac.")
                            .foregroundStyle(.secondary)
                            .font(.caption)
                    }
                }
            }

            Section("Updates") {
                AppUpdateSettingsView()
            }

            Section {
                Link("GitHub Repository", destination: NinjaUpdater.releasesURL)
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.86))
                Link("Report an Issue", destination: URL(string: "https://github.com/\(NinjaUpdater.releasesRepository)/issues")!)
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.86))
            }

            Section("License & Credits") {
                Text("Built on PureMac (MIT), PureFence (MIT), RemoveMacAI & pared (MIT) and Phosphor Icons (MIT).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    showingNotices = true
                } label: {
                    Label("Third-Party Notices & Disclaimer", systemImage: "doc.text")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.86))
                .accessibilityIdentifier("about.thirdPartyNotices")
                Text("MIT License · Provided as is, without warranty. Use at your own risk.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .sheet(isPresented: $showingNotices) {
            NoticesSheet()
        }
    }
}

/// Scrollable copy of the bundled THIRD-PARTY-NOTICES.txt (MIT licence texts
/// for PureMac, PureFence, RemoveMacAI, pared and Phosphor Icons plus the
/// warranty/liability disclaimer).
private struct NoticesSheet: View {
    @Environment(\.dismiss) private var dismiss

    private var noticesText: String {
        if let url = Bundle.main.url(forResource: "THIRD-PARTY-NOTICES", withExtension: "txt"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            return text
        }
        return "Third-party notices are available in the MacNinja repository under docs/THIRD-PARTY-NOTICES.txt."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                Text("Third-Party Notices & Disclaimer")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                Button("Close") { dismiss() }
                    .buttonStyle(NinjaButtonStyle(kind: .secondary, fixedHeight: 30))
                    .keyboardShortcut(.cancelAction)
            }
            ScrollView {
                Text(verbatim: noticesText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.86))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
            .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
            )
        }
        .padding(20)
        .frame(width: 660, height: 540)
        .background(
            ZStack {
                Color(ninjaHex: 0x14082E)
                LinearGradient(
                    colors: [Color(ninjaHex: 0x0F5F52).opacity(0.35), Color(ninjaHex: 0x2E1065).opacity(0.45)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            }
        )
        .preferredColorScheme(.dark)
        .tint(NinjaTheme.accent)
    }
}
