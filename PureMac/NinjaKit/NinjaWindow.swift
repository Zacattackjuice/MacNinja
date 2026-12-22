import AppKit
import SwiftUI

// MARK: - Main-window chrome (heavily rounded, borderless feel)
//
// The MacNinja window uses a much larger corner radius than a stock
// NSWindow. macOS gives apps no public API for that radius, so MacNinja
// reaches the same look legitimately: the window is made transparent
// (`.windowStyle(.hiddenTitleBar)` keeps the drag region, see
// PureMacApp), and the SwiftUI root clips itself to a 26pt continuous
// rounded rectangle (NinjaTheme.radiusWindow in MainWindow). The corner
// triangles outside the clip are therefore transparent and the desktop
// shows through — a large, soft window radius with no private API.
//
// The stock traffic lights sit ~10pt from the window bounds, i.e. inside
// the rounded corner cut-out, so they appear to float above the app.
// MacNinja hides the stock buttons and draws its own
// red/yellow/green dots INSIDE the clipped gradient surface (top-leading,
// 20pt/18pt inset), wired to the same window actions.

final class ChromeView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        configure()
    }

    override func updateLayer() {
        super.updateLayer()
        configure()
    }

    private func configure() {
        guard let window,
              NSClassFromString("XCTestCase") == nil else { return }
        window.isOpaque = false
        window.backgroundColor = .clear
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        // Extend the SwiftUI content underneath the hidden title bar. Without
        // `.fullSizeContentView` the invisible ~35pt title bar stays above the
        // visible rounded canvas — it leaves a dead strip below the menu bar
        // and still drags the window if clicked.
        if !window.styleMask.contains(.fullSizeContentView) {
            window.styleMask.insert(.fullSizeContentView)
        }
        if #available(macOS 11.0, *) {
            window.titlebarSeparatorStyle = .none
        }
        window.hasShadow = true
        window.toolbar?.isVisible = false
        // The stock drag strip is only the hidden title bar; make the
        // window background draggable too so the whole top band (and
        // empty gradient areas) can be used to move the window.
        window.isMovableByWindowBackground = true
        // Stock traffic lights would float in the transparent corner
        // outside the clipped shape; NinjaTrafficLights replaces them.
        window.standardWindowButton(.closeButton)?.isHidden = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
    }
}

/// Makes the hosting window transparent/chromeless so the clipped
/// SwiftUI root defines the window's visible shape. Configuration runs
/// when the view enters a window (updateNSView alone can fire before
/// `window` is assigned, which would leave the titlebar strip opaque).
struct NinjaWindowChrome: NSViewRepresentable {
    func makeNSView(context: Context) -> ChromeView { ChromeView() }

    func updateNSView(_ view: ChromeView, context: Context) {
        // `viewDidMoveToWindow` does the main work; this covers the
        // window being assigned after the first update.
        DispatchQueue.main.async { [weak view] in
            guard let view else { return }
            view.viewDidMoveToWindow()
        }
    }
}

// MARK: - Glass sheet chrome (PermissionSheet and other translucent sheets)

/// Makes the hosting sheet window transparent so the glass material can
/// sample the page and desktop colours behind it (the sheet adopts the
/// palette of whatever page it was opened over).
final class SheetChromeView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        configure()
    }

    private func configure() {
        guard let window, NSClassFromString("XCTestCase") == nil else { return }
        window.isOpaque = false
        window.backgroundColor = .clear
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.hasShadow = true
    }
}

struct NinjaSheetChrome: NSViewRepresentable {
    func makeNSView(context: Context) -> SheetChromeView { SheetChromeView() }

    func updateNSView(_ view: SheetChromeView, context: Context) {
        DispatchQueue.main.async { [weak view] in view?.viewDidMoveToWindow() }
    }
}

/// Behind-window glass material for neutral, see-through sheets/popovers.
struct NinjaGlassBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.isEmphasized = false
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
    }
}

// MARK: - In-app traffic lights

/// Red / yellow / green window dots drawn inside the app surface.
/// AppKit-backed so each dot can reach its own NSWindow reliably and keep
/// native behaviours: click to close / minimise / zoom (or full screen),
/// hover to reveal the glyphs (×, −, ⤢), VoiceOver labels, 12pt hit targets.
struct NinjaTrafficLights: NSViewRepresentable {
    func makeNSView(context: Context) -> TrafficLightsView { TrafficLightsView() }
    func updateNSView(_ view: TrafficLightsView, context: Context) {}
}

final class TrafficLightsView: NSView {
    private let closeDot = TrafficLightDot(kind: .close)
    private let miniDot = TrafficLightDot(kind: .minimize)
    private let zoomDot = TrafficLightDot(kind: .zoom)
    private var hoverTrackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        for dot in [closeDot, miniDot, zoomDot] {
            addSubview(dot)
        }
        closeDot.target = self
        closeDot.action = #selector(closeWindow)
        miniDot.target = self
        miniDot.action = #selector(minimizeWindow)
        zoomDot.target = self
        zoomDot.action = #selector(zoomWindow)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: NSSize { NSSize(width: 58, height: 14) }

    override func layout() {
        super.layout()
        // Non-flipped AppKit coordinates: centre the 14pt dots vertically
        // rather than pinning them to y=0 (which is the view's bottom).
        let y = (bounds.height - 14) / 2
        closeDot.frame = NSRect(x: 0, y: y, width: 14, height: 14)
        miniDot.frame = NSRect(x: 22, y: y, width: 14, height: 14)
        zoomDot.frame = NSRect(x: 44, y: y, width: 14, height: 14)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { setGlyphsVisible(true) }
    override func mouseExited(with event: NSEvent) { setGlyphsVisible(false) }

    private func setGlyphsVisible(_ visible: Bool) {
        for dot in [closeDot, miniDot, zoomDot] { dot.showsGlyph = visible }
    }

    @objc private func closeWindow() {
        window?.performClose(nil)
    }

    @objc private func minimizeWindow() {
        window?.miniaturize(nil)
    }

    @objc private func zoomWindow() {
        // Delegate to the (hidden) stock zoom button so the behaviour is
        // exactly macOS's: zoom, or full screen when the window supports it.
        if let zoom = window?.standardWindowButton(.zoomButton) {
            zoom.performClick(nil)
        } else {
            window?.toggleFullScreen(nil)
        }
    }
}

/// One custom-drawn traffic-light dot.
final class TrafficLightDot: NSButton {
    enum Kind {
        case close, minimize, zoom

        var color: NSColor {
            switch self {
            case .close: return NSColor(ninjaHex: 0xFF5F57)
            case .minimize: return NSColor(ninjaHex: 0xFEBC2E)
            case .zoom: return NSColor(ninjaHex: 0x28C840)
            }
        }

        var accessibilityLabel: String {
            switch self {
            case .close: return "Close"
            case .minimize: return "Minimize"
            case .zoom: return "Zoom"
            }
        }
    }

    let kind: Kind
    var showsGlyph = false {
        didSet { if showsGlyph != oldValue { needsDisplay = true } }
    }

    init(kind: Kind) {
        self.kind = kind
        super.init(frame: .zero)
        isBordered = false
        title = ""
        setButtonType(.momentaryChange)
        focusRingType = .none
        setAccessibilityLabel(kind.accessibilityLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        let outer = bounds.insetBy(dx: 0.5, dy: 0.5)
        let circle = NSBezierPath(ovalIn: outer)
        let light = kind.color.blended(withFraction: 0.14, of: .white) ?? kind.color
        let dark = kind.color.blended(withFraction: 0.10, of: .black) ?? kind.color
        NSGradient(starting: light, ending: dark)?.draw(in: circle, angle: -90)
        NSColor.black.withAlphaComponent(0.18).setStroke()
        circle.lineWidth = 0.75
        circle.stroke()

        guard showsGlyph else { return }
        let center = NSPoint(x: bounds.midX, y: bounds.midY)
        let glyph = NSBezierPath()
        glyph.lineWidth = 1.3
        glyph.lineCapStyle = .round
        glyph.lineJoinStyle = .round
        switch kind {
        case .close:
            glyph.move(to: NSPoint(x: center.x - 2.6, y: center.y - 2.6))
            glyph.line(to: NSPoint(x: center.x + 2.6, y: center.y + 2.6))
            glyph.move(to: NSPoint(x: center.x - 2.6, y: center.y + 2.6))
            glyph.line(to: NSPoint(x: center.x + 2.6, y: center.y - 2.6))
        case .minimize:
            glyph.move(to: NSPoint(x: center.x - 2.8, y: center.y))
            glyph.line(to: NSPoint(x: center.x + 2.8, y: center.y))
        case .zoom:
            // Outward diagonal chevrons (⤢) like the stock green button.
            glyph.move(to: NSPoint(x: center.x - 2.8, y: center.y - 1.0))
            glyph.line(to: NSPoint(x: center.x - 2.8, y: center.y - 2.8))
            glyph.line(to: NSPoint(x: center.x - 1.0, y: center.y - 2.8))
            glyph.move(to: NSPoint(x: center.x + 2.8, y: center.y + 1.0))
            glyph.line(to: NSPoint(x: center.x + 2.8, y: center.y + 2.8))
            glyph.line(to: NSPoint(x: center.x + 1.0, y: center.y + 2.8))
        }
        NSColor.black.withAlphaComponent(0.55).setStroke()
        glyph.stroke()
    }
}
