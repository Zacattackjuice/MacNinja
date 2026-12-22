#if DEBUG
import SwiftUI

// MARK: - MacNinja dev previews (DEBUG only)
//
// Hot-reload surface for UI iteration: open this file (or any view below)
// in Xcode and resume previews — edits to SwiftUI bodies, NinjaKit tokens
// and components re-render in the canvas without building or launching
// the app. This file is compiled out of Release builds (`#if DEBUG`) and
// is not referenced by production code, so upstream merges cannot conflict
// here. See docs/DEV-WORKFLOW.md.

@MainActor
enum PreviewFixture {
    /// Idle Dashboard state with a synthetic disk (previews only — these
    /// numbers never reach the real app).
    static func dashboardState() -> AppState {
        let state = AppState(performStartupTasks: false)
        state.diskInfo = DiskInfo(
            totalSpace: 245_000_000_000,
            freeSpace: 51_000_000_000,
            usedSpace: 192_000_000_000,
            purgeableSpace: 1_600_000_000
        )
        state.fdaBannerDismissed = true
        let app = InstalledApp(
            id: UUID(),
            appName: "Finder",
            bundleIdentifier: "com.apple.finder",
            path: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app", isDirectory: true),
            icon: NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app"),
            size: 0
        )
        state.installedApps = Array(repeating: app, count: 28)
        return state
    }

    static var theme: ThemeManager { ThemeManager.shared }
}

private struct DashboardPreview: PreviewProvider {
    @MainActor static var previews: some View {
        DashboardView()
            .environmentObject(PreviewFixture.dashboardState())
            .environmentObject(PreviewFixture.theme)
            .frame(width: 1120, height: 740)
    }
}

private struct NinjaComponentsPreview: PreviewProvider {
    static var previews: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 16) {
                NinjaHeroTile(systemImage: "sparkles", size: 84)
                NinjaHeroTile(
                    systemImage: "folder.fill",
                    tint: Color.ninja(lightHex: 0x0284C7, darkHex: 0x38BDF8),
                    size: 84
                )
                NinjaHeroTile(
                    systemImage: "shield.checkered",
                    tint: Color.ninja(lightHex: 0x7C3AED, darkHex: 0xA78BFA),
                    size: 84
                )
                NinjaRoundCTA(title: "Scan", systemImage: "magnifyingglass") {}
            }
            HStack(spacing: 8) {
                NinjaChip(systemImage: "gearshape.fill", label: "System Junk")
                NinjaChip(systemImage: "internaldrive.fill", label: "User Cache", tint: Tint.blue)
                NinjaChip(systemImage: "cpu.fill", label: "AI Apps", tint: Tint.teal)
            }
            Image("NinjaMascot", bundle: .main)
                .resizable()
                .scaledToFit()
                .frame(height: 160)
        }
        .padding(24)
        .frame(width: 760, height: 340)
        .background(NinjaCanvas())
    }
}

private struct NinjaCanvasPreview: PreviewProvider {
    static var previews: some View {
        NinjaCanvas(palette: .amber)
            .frame(width: 800, height: 500)
    }
}

private struct NinjaSidebarPreview: PreviewProvider {
    static var previews: some View {
        VStack(alignment: .leading, spacing: 2) {
            NinjaSidebarSectionHeader(title: "Care")
            NinjaSidebarRow(title: "Overview", phosphor: "sparkle", fallbackSymbol: "internaldrive",
                            tint: NinjaTheme.accent, badge: "Scanning", isSelected: true) {}
            NinjaSidebarRow(title: "Protection", phosphor: "shield-checkered", fallbackSymbol: "shield",
                            tint: Color.ninja(lightHex: 0x7C3AED, darkHex: 0xA78BFA)) {}
            NinjaSidebarRow(title: "Performance", phosphor: "gauge", fallbackSymbol: "gauge.with.dots.needle.67percent",
                            tint: Color.ninja(lightHex: 0xB45309, darkHex: 0xFBBF24), badge: "142") {}
            NinjaSidebarRow(title: "System Junk", phosphor: "gear", fallbackSymbol: "gearshape.fill",
                            tint: Color.ninja(lightHex: 0x7C3AED, darkHex: 0xA78BFA),
                            isNested: true) {}
            NinjaSidebarRow(title: "Settings", phosphor: "gear-six", fallbackSymbol: "gearshape") {}
        }
        .padding(12)
        .frame(width: NinjaTheme.sidebarWidth, height: 420)
        .background(NinjaCanvas())
        .clipShape(RoundedRectangle(cornerRadius: NinjaTheme.radiusWindow, style: .continuous))
    }
}
#endif
