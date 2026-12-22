import AppKit

/// Captures SwiftUI's `openWindow` action so AppKit surfaces (the menu-bar
/// tray panel, which lives outside the scene graph and has no working
/// `openWindow` environment) can reopen the main window after it has been
/// closed. The main window records the action on appear; the closure stays
/// valid for the app's lifetime even once the window is gone.
@MainActor
final class WindowOpener {
    static let shared = WindowOpener()
    var open: ((String) -> Void)?
    weak var mainWindow: NSWindow?
    /// Invoked before any window is shown so the AppDelegate can leave its
    /// tray-only background mode (restore Dock icon, resume normal sampling).
    var onForegroundRequested: (() -> Void)?

    /// Section requested by the tray before the main window (or its
    /// `MainWindow` view) existed. Drained in `MainWindow.onAppear`.
    private var pendingSection: AppSection?
    private var hasPendingSection = false

    func showMainWindow() {
        onForegroundRequested?()
        if let mainWindow, mainWindow.isVisible || mainWindow.isMiniaturized {
            mainWindow.deminiaturize(nil)
            mainWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        } else {
            open?("main")
            // Switching back from accessory (tray-only) mode to regular can
            // take a runloop turn; make sure the newly created window ends up
            // frontmost instead of behind the app that was active.
            bringForwardAfterCreation()
        }
    }

    private func bringForwardAfterCreation() {
        DispatchQueue.main.async { [weak self] in
            NSApp.activate(ignoringOtherApps: true)
            self?.mainWindow?.makeKeyAndOrderFront(nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self, let window = self.mainWindow, window.isVisible else { return }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
    }

    /// Opens the main window focused on `section`. With nil it simply brings
    /// the app + window forward. When the window is already on screen the
    /// section is delivered immediately through `.ninjaOpenSection`; when it
    /// has to be created first, `MainWindow.onAppear` drains the pending value.
    func openSection(_ section: AppSection?) {
        onForegroundRequested?()
        NSApp.activate(ignoringOtherApps: true)
        guard let section else {
            showMainWindow()
            return
        }
        pendingSection = section
        hasPendingSection = true
        let windowIsAlive = mainWindow != nil && mainWindow?.isVisible == true
        showMainWindow()
        if windowIsAlive {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.hasPendingSection, self.pendingSection == section else { return }
                self.hasPendingSection = false
                self.pendingSection = nil
                NotificationCenter.default.post(name: .ninjaOpenSection, object: section)
            }
        }
    }

    /// Returns (and clears) the section requested before the window appeared.
    func consumePendingSection() -> AppSection? {
        guard hasPendingSection else { return nil }
        hasPendingSection = false
        let section = pendingSection
        pendingSection = nil
        return section
    }

    func clearPendingSection() {
        hasPendingSection = false
        pendingSection = nil
    }

    private init() {}
}

/// AppKit-backed menu-bar system monitor. A SwiftUI `MenuBarExtra` was avoided
/// here: a conditional `.window`-style `MenuBarExtra` fails to type-check, and
/// an unconditional one stalls the XCTest host's run loop. An `NSStatusItem`
/// driving the MacNinja sliding tray panel gives full create/destroy control
/// and no test-host impact.
@MainActor
final class MenuBarController: NSObject {
    private let statusItem: NSStatusItem
    private let tray = NinjaTrayController()

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        // Persist the user's show/hide choice and ensure the item is requested
        // visible (it defaults hidden when restored from a prior autosave state).
        statusItem.autosaveName = "PureMacSystemMonitor"
        statusItem.isVisible = true

        if let button = statusItem.button {
            button.image = Self.statusIcon()
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyDown
            button.title = ""
            button.target = self
            button.action = #selector(toggleTray)
            button.toolTip = "MacNinja"
            button.setAccessibilityLabel("MacNinja")
        }

        // Header requests from the tray open the main window on the chosen
        // section (Care, Tools hub, Schedule, Speed Test…).
        tray.onOpenSection = { section in
            WindowOpener.shared.openSection(section)
        }
    }

    /// Remove the status item and release the tray observers. Called by
    /// AppDelegate before dropping the controller so teardown runs on the main
    /// actor (a `@MainActor` deinit cannot touch isolated state safely).
    func teardown() {
        tray.teardown()
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    /// Template ninja mark for the menu bar (rasterised from the supplied
    /// MacninjaTemplate.svg). Template rendering lets macOS tint it for light
    /// and dark menu bars automatically.
    private static func statusIcon() -> NSImage? {
        if let source = NSImage(named: "MacNinjaTrayIcon") {
            let image = (source.copy() as? NSImage) ?? source
            image.size = NSSize(width: 18, height: 18)
            image.isTemplate = true
            return image
        }
        return NSImage(
            systemSymbolName: "figure.martial.arts",
            accessibilityDescription: "MacNinja"
        )
    }

    @objc private func toggleTray() {
        tray.toggle(relativeTo: statusItem.button?.window)
    }
}
