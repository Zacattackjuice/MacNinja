import SwiftUI

// MARK: - Tools hub (MacNinja)
//
// The sidebar's Tools section opens this page instead of listing every
// utility inline. Four large frosted containers open the existing tool
// views (Space Explorer, Duplicate Finder, Similar Photos, Apple Features)
// via the caller's navigation closure, so MainWindow's history/back button
// works exactly like upstream navigation. Presentation only.

struct NinjaToolsHubView: View {
    let open: (AppSection) -> Void

    private struct ToolItem: Identifiable {
        let section: AppSection
        let title: LocalizedStringKey
        let detail: LocalizedStringKey
        let glyph: String
        let caption: LocalizedStringKey
        var id: String { section.tool.id }
    }

    private let tools: [ToolItem] = [
        ToolItem(
            section: .spaceExplorer,
            title: "Space Explorer",
            detail: "See what's using disk space, folder by folder.",
            glyph: "folder-open",
            caption: "Disk usage"
        ),
        ToolItem(
            section: .duplicates,
            title: "Duplicate Finder",
            detail: "Find exact copies and keep the protected original.",
            glyph: "copy",
            caption: "Exact copies"
        ),
        ToolItem(
            section: .similarPhotos,
            title: "Similar Photos",
            detail: "Review visually related shots side by side.",
            glyph: "images",
            caption: "Photo review"
        ),
        ToolItem(
            section: .appleFeatures,
            title: "Apple Features",
            detail: "Explore Apple features and manage downloads and backups.",
            glyph: "toggle-right",
            caption: "macOS features"
        ),
        ToolItem(
            section: .appUpdates,
            title: "App Updates",
            detail: "Review and update apps installed as Homebrew casks.",
            glyph: "arrows-clockwise",
            caption: "Homebrew updates"
        ),
        ToolItem(
            section: .timeMachine,
            title: "Time Machine",
            detail: "Review local snapshots and remove the ones you no longer need.",
            glyph: "clock-clockwise",
            caption: "Local snapshots"
        ),
        ToolItem(
            section: .schedule,
            title: "Schedule",
            detail: "Run Smart Scans automatically on a schedule.",
            glyph: "clock-clockwise",
            caption: "Automatic scans"
        ),
        ToolItem(
            section: .speedTest,
            title: "Speed Test",
            detail: "Measure ping, download and upload against Cloudflare's edge network.",
            glyph: "lightning",
            caption: "Internet speed"
        ),
        ToolItem(
            section: .ports,
            title: "Ports",
            detail: "See which local TCP and UDP ports are in use right now.",
            glyph: "plugs-connected",
            caption: "Local ports"
        ),
        ToolItem(
            section: .appleIntelligence,
            title: "Apple Intelligence",
            detail: "Turn off Apple Intelligence, delete its on-device models and stop them downloading again.",
            glyph: "sparkle",
            caption: "AI model removal"
        )
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    NinjaPageTitle("My Tools")
                    Text("Specialised utilities for space, duplicates, photos, Apple features, updates and snapshots.")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.72))
                        .fixedSize(horizontal: false, vertical: true)
                }

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 310), spacing: 18)],
                    alignment: .leading,
                    spacing: 18
                ) {
                    ForEach(tools) { tool in
                        toolCard(tool)
                    }
                }
            }
            .padding(.horizontal, 30)
            .padding(.top, 16)
            .padding(.bottom, 28)
            .frame(maxWidth: 1040, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .accessibilityIdentifier("toolsHub")
    }

    private func toolCard(_ tool: ToolItem) -> some View {
        let tint = tool.section.ninjaTint
        return Button {
            open(tool.section)
        } label: {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    toolGlyph(tool, tint: tint)
                    Spacer(minLength: 8)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white.opacity(0.72))
                        .frame(width: 32, height: 32)
                        .background(Color.white.opacity(0.10), in: Circle())
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(tool.title)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(tool.detail)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                HStack(spacing: 6) {
                    Circle()
                        .fill(tint)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                    Text(tool.caption)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(tint)
                    Spacer(minLength: 6)
                    Text("Open tool")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.88))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.primary.opacity(0.6))
                        .accessibilityHidden(true)
                }
            }
            .padding(20)
            .frame(minHeight: 196, alignment: .topLeading)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(NinjaCardButtonStyle(tint: tint))
        .accessibilityLabel(Text(tool.title))
        .accessibilityIdentifier("toolsHub.\(tool.section.tool.id)")
    }

    private func toolGlyph(_ tool: ToolItem, tint: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [tint, tint.opacity(0.58)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.white.opacity(0.38), .white.opacity(0)],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(.white.opacity(0.35), lineWidth: 1)
                )
                .shadow(color: tint.opacity(0.40), radius: 14, y: 6)
            NinjaPhosphorIcon(name: tool.glyph, fallbackSymbol: tool.section.tool.symbol, size: 26)
                .foregroundStyle(.white)
                .accessibilityHidden(true)
        }
        .frame(width: 54, height: 54)
    }
}
