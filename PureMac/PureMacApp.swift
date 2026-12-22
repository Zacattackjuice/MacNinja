import AppKit
import SwiftUI
import UserNotifications

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    /// Owns the optional menu-bar status item. Nil until the monitor is enabled.
    private var menuBarController: MenuBarController?
    private let notificationDelegate = NinjaNotificationDelegate()
    private var isInBackgroundMode = false
    private var windowObservers: [NSObjectProtocol] = []

    /// Normally MacNinja quits when its window closes. When the menu-bar system
    /// monitor is enabled the app stays resident, drops out of the Dock/Cmd-Tab
    /// and keeps running from the menu-bar tray in a low-power mode; "Open
    /// MacNinja" in that tray brings the window (and Dock icon) back.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !UserDefaults.standard.bool(forKey: "settings.general.menuBarMonitor")
    }

    /// Clicking the Dock icon while the app is regular but windowless reopens
    /// the main window instead of doing nothing.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            WindowOpener.shared.showMainWindow()
            NSApp.activate(ignoringOtherApps: true)
        }
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        // MacNinja is dark-only: force the dark appearance regardless of
        // the system setting or any legacy stored PureMac.Appearance value.
        NSApp.appearance = NSAppearance(named: .darkAqua)
#if DEBUG
        if CleanupUITestFixture.home != nil { return }
#endif

        // Install the menu-bar monitor if the user has it enabled. Never under
        // XCTest — the status-item machinery would stall the test-host run loop.
        if NSClassFromString("XCTestCase") == nil {
            NinjaUpdater.shared.startAutomaticChecks()
            UNUserNotificationCenter.current().delegate = notificationDelegate
            NinjaAttentionCenter.shared.start()
            syncMenuBarMonitor()
            NotificationCenter.default.addObserver(
                self, selector: #selector(syncMenuBarMonitor),
                name: .pureMacMenuBarMonitorChanged, object: nil
            )
            // Any tray / menu action that reopens the main window first exits
            // the background (accessory) mode so the Dock icon and normal app
            // menus return.
            WindowOpener.shared.onForegroundRequested = { [weak self] in
                self?.enterForegroundMode()
            }
            // Crossing off the window while the tray is enabled should leave
            // MacNinja running in the menu bar only — no Dock icon.
            windowObservers.append(NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: nil, queue: .main
            ) { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.updateBackgroundModeIfNeeded()
                }
            })
        }
        // Touch TCC-protected paths so macOS registers PureMac in the
        // Full Disk Access pane on first launch (fixes issue #75).
        FullDiskAccessManager.shared.triggerRegistration()
        // Register the Finder Services provider so "Uninstall with PureMac"
        // appears when an .app bundle is right-clicked (issue #109).
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
    }

    /// Finder Services entry point. Declared in Info.plist as NSMessage
    /// `uninstallApp`; receives the right-clicked .app via the pasteboard and
    /// hands it to AppState through a notification. Brings PureMac forward so
    /// the user lands on the uninstall scan.
    @objc func uninstallApp(_ pboard: NSPasteboard,
                            userData: String?,
                            error: AutoreleasingUnsafeMutablePointer<NSString>?) {
        let urls = (pboard.readObjects(forClasses: [NSURL.self],
                                       options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        guard let appURL = urls.first(where: { $0.pathExtension == "app" }) else {
            error?.pointee = String(localized: "Select an application (.app) to uninstall.") as NSString
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        // Buffer the path for the cold-launch case (AppState may not exist yet,
        // and NotificationCenter does not replay); AppState drains it in init.
        ExternalUninstallBuffer.pendingPath = appURL.path
        NotificationCenter.default.post(
            name: .pureMacExternalUninstall,
            object: nil,
            userInfo: ["path": appURL.path]
        )
    }

    /// Create or tear down the menu-bar status item to match the current
    /// Settings toggle. Posted to whenever the toggle flips so it takes effect
    /// without a relaunch.
    @objc func syncMenuBarMonitor() {
        let enabled = UserDefaults.standard.bool(forKey: "settings.general.menuBarMonitor")
        if enabled, menuBarController == nil {
            menuBarController = MenuBarController()
        } else if !enabled, let controller = menuBarController {
            controller.teardown()
            menuBarController = nil
            enterForegroundMode()
        }
    }

    // MARK: Background (tray-only) mode

    private func updateBackgroundModeIfNeeded() {
        guard menuBarController != nil else { return }
        let hasVisibleContentWindow = NSApp.windows.contains { window in
            window.isVisible && window.styleMask.contains(.titled) && window.canBecomeMain
        }
        if !hasVisibleContentWindow {
            enterBackgroundMode()
        }
    }

    /// Drop the Dock icon and Cmd-Tab entry while the tray item keeps the app
    /// resident. No periodic CPU sampler runs while the panel is closed, so
    /// background mode is idle until the user opens the tray.
    private func enterBackgroundMode() {
        guard menuBarController != nil, !isInBackgroundMode else { return }
        isInBackgroundMode = true
        NSApp.setActivationPolicy(.accessory)
    }

    /// Called before any window/tray action brings the main window back.
    private func enterForegroundMode() {
        isInBackgroundMode = false
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
    }
}

extension Notification.Name {
    /// Posted when the "Show system monitor in menu bar" Settings toggle flips,
    /// so AppDelegate can add/remove the status item live.
    static let pureMacMenuBarMonitorChanged = Notification.Name("PureMac.MenuBarMonitorChanged")
}

@main
struct PureMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var appState = PureMacApp.makeAppState()
    @StateObject private var theme = ThemeManager.shared
    @State private var showingSetupGuide = false

    private static let interfaceDirection: LayoutDirection = {
        if UserDefaults.standard.bool(forKey: "NSForceRightToLeftWritingDirection") { return .rightToLeft }
        let language = Locale.Language(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        return language.characterDirection == .rightToLeft ? .rightToLeft : .leftToRight
    }()

    @MainActor
    private static func makeAppState() -> AppState {
#if DEBUG
        if let home = CleanupUITestFixture.home {
            return CleanupUITestFixture.makeState(home: home)
        }
#endif
        return AppState(performStartupTasks: NSClassFromString("XCTestCase") == nil)
    }

    init() {
        // Enter CLI mode only when the first arg is a known command. Xcode and
        // LaunchServices inject args like -NSDocumentRevisionsDebugMode and
        // -psn_<pid> that must not be interpreted as CLI commands.
        if let first = CommandLine.arguments.dropFirst().first,
           CLI.isKnownCommand(first) {
            CLI.run()
        }
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            MainWindow()
                .environmentObject(appState)
                .sheet(isPresented: $showingSetupGuide) {
                    OnboardingView { showingSetupGuide = false }
                }
                .environmentObject(theme)
                // Record the openWindow action so the menu-bar popover can reopen
                // this window after it's been closed (the popover lives outside the
                // scene graph and can't use openWindow itself).
                .background(WindowOpenerCapture())
                .modifier(InterfaceMotion())
                .environment(\.layoutDirection, Self.interfaceDirection)
        }
        // MacNinja reskin: hidden title bar + transparent window let the
        // clipped root canvas define a large-radius window shape (see
        // NinjaWindowChrome). Traffic lights and toolbar remain.
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1120, height: 740)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .help) {
                Button("Setup guide…") {
                    WindowOpener.shared.showMainWindow()
                    showingSetupGuide = true
                }
            }
            CommandMenu("Updates") {
                Button("Check for Updates") {
                    appState.showUpdateSettings = true
                    WindowOpener.shared.showMainWindow()
                    NSApp.activate(ignoringOtherApps: true)
                    NinjaUpdater.shared.checkForUpdates()
                }
                .keyboardShortcut("u", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView(standalone: true)
                .modifier(InterfaceMotion())
                .environmentObject(appState)
                .environmentObject(theme)
                .environment(\.layoutDirection, Self.interfaceDirection)
                .preferredColorScheme(.dark)
                .frame(minWidth: 680, idealWidth: 760, minHeight: 580, idealHeight: 700)
        }

        // The opt-in menu-bar system monitor is an AppKit NSStatusItem managed
        // by AppDelegate/MenuBarController rather than a SwiftUI MenuBarExtra:
        // a conditional `.window`-style MenuBarExtra fails to type-check, and an
        // unconditional one sets up status-item machinery that hangs the XCTest
        // host. The AppKit controller is only created when enabled and never
        // under tests, sidestepping both problems.
    }
}
