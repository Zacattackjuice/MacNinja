import AppKit
import QuartzCore
import SwiftUI

// MARK: - Sliding tray panel window

/// Borderless, non-activating panel that slides out from the right edge of
/// the screen. It floats above normal windows and can join
/// every Space, but never steals focus from the app the user is working in.
final class NinjaTrayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isMovable = false
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        // The SwiftUI root draws its own rounded 24pt chrome + shadow.
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
    }

    override func cancelOperation(_ sender: Any?) {
        // Esc dismisses the panel.
        (delegate as? NinjaTrayController)?.hide()
    }
}

// MARK: - Frame maths (pure, unit-testable)

enum NinjaTrayLayout {
    static let width: CGFloat = 420
    static let edgeInset: CGFloat = 10
    static let topInset: CGFloat = 8
    static let maxHeight: CGFloat = 820
    static let minHeight: CGFloat = 520

    /// Visible (on-screen) frame: right edge inset, top below the menu bar.
    static func targetFrame(screenFrame: NSRect, visibleFrame: NSRect) -> NSRect {
        let height = min(maxHeight, max(minHeight, visibleFrame.height - topInset * 2))
        return NSRect(
            x: screenFrame.maxX - width - edgeInset,
            y: visibleFrame.maxY - height - topInset,
            width: width,
            height: height
        )
    }

    /// Off-screen frame used as the slide origin: just past the right edge.
    static func hiddenFrame(for target: NSRect, screenFrame: NSRect) -> NSRect {
        NSRect(x: screenFrame.maxX + 24, y: target.minY, width: target.width, height: target.height)
    }
}

// MARK: - Panel controller

/// Owns the tray panel, the telemetry observer and the outside-click/Esc
/// dismissal monitors. `MenuBarController` forwards the status item toggle.
@MainActor
final class NinjaTrayController: NSObject, NSWindowDelegate {
    let panel: NinjaTrayPanel
    let telemetry = NinjaTrayTelemetry()
    var onTelemetryChange: (() -> Void)?

    private(set) var isShown = false
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var isAnimating = false
    private weak var statusButtonWindow: NSWindow?
    private var screenFrame: NSRect = .zero
    private var targetFrame: NSRect = .zero

    /// Called when the user picks a destination in the tray. The closure
    /// receives nil for "Open MacNinja" (just show the window) or a section.
    var onOpenSection: ((AppSection?) -> Void)?

    override init() {
        let initial = NSRect(x: 0, y: 0, width: NinjaTrayLayout.width, height: NinjaTrayLayout.maxHeight)
        panel = NinjaTrayPanel(contentRect: initial)
        super.init()
        panel.delegate = self

        let root = NinjaTrayView(
            telemetry: telemetry,
            onOpenSection: { [weak self] section in
                self?.hide(completion: { self?.onOpenSection?(section) })
            },
            onDismiss: { [weak self] in self?.hide() },
            onQuit: { NSApp.terminate(nil) }
        )
        .frame(width: NinjaTrayLayout.width)
        let hosting = NSHostingView(rootView: root)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
    }

    // MARK: Show / hide

    func toggle(relativeTo buttonWindow: NSWindow?) {
        statusButtonWindow = buttonWindow
        if isShown {
            hide()
        } else {
            show()
        }
    }

    func show() {
        guard !isShown, !isAnimating else { return }
        isShown = true
        let screen = screenForPresentation()
        screenFrame = screen.frame
        targetFrame = NinjaTrayLayout.targetFrame(screenFrame: screen.frame, visibleFrame: screen.visibleFrame)
        let hidden = NinjaTrayLayout.hiddenFrame(for: targetFrame, screenFrame: screenFrame)

        NinjaAttentionCenter.shared.refreshSecurityNow()
        panel.setFrame(hidden, display: false)
        panel.alphaValue = 0
        panel.contentView?.frame = NSRect(origin: .zero, size: hidden.size)
        panel.orderFrontRegardless()
        // Bring the app forward just for the panel and make it key up front.
        // Without this, SwiftUI buttons swallow the first click as a
        // "focus the window" click whenever another app was frontmost.
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKey()

        telemetry.start()
        installMonitors()
        isAnimating = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.34
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(targetFrame, display: true)
            panel.animator().alphaValue = 1
        } completionHandler: { [weak self] in
            Task { @MainActor in
                self?.isAnimating = false
            }
        }
    }

    func hide(completion: (() -> Void)? = nil) {
        guard isShown, !isAnimating else {
            if !isShown { completion?() }
            return
        }
        isShown = false
        removeMonitors()
        isAnimating = true
        let hidden = NinjaTrayLayout.hiddenFrame(for: targetFrame, screenFrame: screenFrame)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(hidden, display: true)
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self else { completion?(); return }
                self.isAnimating = false
                if !self.isShown {
                    self.panel.orderOut(nil)
                    self.telemetry.stop()
                }
                completion?()
            }
        }
    }

    func closePanel() {
        hide()
    }

    func teardown() {
        removeMonitors()
        telemetry.shutdown()
        panel.orderOut(nil)
        isShown = false
    }

    private func screenForPresentation() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
            return screen
        }
        if let statusScreen = statusButtonWindow?.screen { return statusScreen }
        return NSScreen.main ?? NSScreen.screens.first!
    }

    // MARK: Dismissal monitors

    private func installMonitors() {
        removeMonitors()
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { [weak self] event in
            Task { @MainActor [weak self] in
                guard let self, self.isShown else { return }
                if event.type == .keyDown {
                    if event.keyCode == 53 { self.hide() }
                    return
                }
                self.handleOutsideClick(event)
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { [weak self] event in
            guard let self, self.isShown else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53 {
                    self.hide()
                    return nil
                }
                return event
            }
            self.handleOutsideClick(event)
            return event
        }
    }

    private func removeMonitors() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
    }

    private func handleOutsideClick(_ event: NSEvent) {
        guard isShown else { return }
        // A click in the panel itself keeps it open.
        if event.window === panel { return }
        // A click on the status item is handled by the button action, which
        // toggles the panel closed; don't race it here.
        if let buttonWindow = statusButtonWindow, event.window === buttonWindow { return }
        // Global monitors report location in screen coordinates; local ones
        // report window coordinates in `event.locationInWindow`.
        let screenLocation: NSPoint
        if event.window != nil {
            guard let window = event.window else { return }
            screenLocation = window.convertPoint(toScreen: event.locationInWindow)
        } else {
            screenLocation = NSEvent.mouseLocation
        }
        if panel.frame.contains(screenLocation) { return }
        if let buttonWindow = statusButtonWindow, buttonWindow.frame.contains(screenLocation) { return }
        hide()
    }
}
