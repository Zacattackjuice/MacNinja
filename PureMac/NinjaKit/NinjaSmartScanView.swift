import SwiftUI

// MARK: - Smart Scan (MacNinja dedicated page)
//
// Intro layout in MacNinja's own violet
// palette: large mascot on the left, title + description + three filled
// capability tiles on the right, and the signature round Scan CTA
// centred at the bottom. Starting the scan hands over to the existing
// DashboardView results/progress UI (the same view model logic as the
// upstream overview), so scan/clean behaviour is unchanged.

struct NinjaSmartScanView: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject var filters: DashboardResultsFilters
    var onNavigate: (AppSection) -> Void = { _ in }
    @State private var showsScope = false
    @Environment(\.interfaceMotionEnabled) private var motionEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch appState.scanState {
        case .idle:
            intro
        case .scanning:
            // Live crystal-ball orbit animation + progress, centred in
            // the body. No Macintosh HD / overview container here.
            NinjaCrystalScanningView()
        default:
            // Progress/results/cleanup flow (no storage strip — that
            // belongs to the Overview page).
            DashboardView(filters: filters, onNavigate: onNavigate, showsStorageStrip: false)
        }
    }

    private var intro: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                HStack(alignment: .center, spacing: 28) {
                    // Live 3D ninja (Resources/NinjaMascot.glb) whose eyes and
                    // subtle turn follow the pointer. 25% smaller than the
                    // original hero size. Reduce Motion / motion off renders a
                    // single centred still frame.
                    NinjaMascotStage(animates: motionEnabled && !reduceMotion)
                        .aspectRatio(0.86, contentMode: .fit)
                        .frame(maxWidth: min(430, proxy.size.width * 0.46) * 0.75,
                               maxHeight: max(240, proxy.size.height * 0.60) * 0.75)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 16) {
                        NinjaPageTitle("Smart Scan")

                        Text("Quick maintenance that takes care of the essentials.")
                            .font(.system(size: 17))
                            .foregroundStyle(.white.opacity(0.82))
                            .fixedSize(horizontal: false, vertical: true)

                        Text("Check \(appState.scanCategories.count) areas for files you can remove.")
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.60))
                            .fixedSize(horizontal: false, vertical: true)

                        VStack(alignment: .leading, spacing: 14) {
                            capability(
                                glyph: "broom",
                                fallback: "trash.fill",
                                tint: Color(ninjaHex: 0xC084FC),
                                title: "System Junk & Caches",
                                detail: "Logs, caches and temporary files"
                            )
                            capability(
                                glyph: "envelope-simple",
                                fallback: "envelope.fill",
                                tint: Color(ninjaHex: 0xFB7185),
                                title: "Mail, Trash & Large Files",
                                detail: "Old attachments and files taking up space"
                            )
                            capability(
                                glyph: "wrench",
                                fallback: "wrench.and.screwdriver.fill",
                                tint: Color(ninjaHex: 0x2DD4BF),
                                title: "Developer Cleanup",
                                detail: "Build caches and tool leftovers"
                            )
                        }
                        .padding(.top, 4)

                        scopeDisclosure
                            .padding(.top, 2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 42)
                .padding(.top, 10)
                .padding(.bottom, 118) // room for the bottom-centred Scan CTA
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

                // Signature round Scan button, centred at the bottom of the page.
                NinjaRoundCTA(
                    title: "Scan",
                    tint: AppSection.smartScan.ninjaTint,
                    diameter: 112
                ) {
                    startScan()
                }
                .disabled(appState.deviceBackupRemovalInProgress)
                .accessibilityIdentifier("smartScan.scan")
                .padding(.bottom, 10)
            }
        }
    }

    private func capability(
        glyph: String, fallback: String, tint: Color, title: LocalizedStringKey, detail: LocalizedStringKey
    ) -> some View {
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [tint, tint.opacity(0.62)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [.white.opacity(0.36), .white.opacity(0)],
                                    startPoint: .top,
                                    endPoint: .center
                                )
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(.white.opacity(0.32), lineWidth: 1)
                    )
                    .shadow(color: tint.opacity(0.38), radius: 8, y: 3)
                NinjaPhosphorIcon(name: glyph, fallbackSymbol: fallback, size: 16)
                    .foregroundStyle(.white)
                    .accessibilityHidden(true)
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(.white)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.58))
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var scopeDisclosure: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(motionEnabled ? MotionTokens.snappy : nil) {
                    showsScope.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Text("Scan scope")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.78))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))
                        .rotationEffect(.degrees(showsScope ? 0 : -90))
                    Spacer(minLength: 0)
                    Text("\(appState.scanCategories.count) areas")
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.55))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("smartScan.scope")

            if showsScope {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 230), alignment: .leading)],
                          alignment: .leading, spacing: 8) {
                    ForEach(appState.scanCategories) { category in
                        HStack(spacing: 7) {
                            NinjaPhosphorIcon(name: category.ninjaPhosphor,
                                              fallbackSymbol: category.icon, size: 13)
                                .foregroundStyle(category.ninjaTint)
                                .frame(width: 16)
                                .accessibilityHidden(true)
                            Text(LocalizedStringKey(category.rawValue))
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.82))
                                .lineLimit(1)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: 520, alignment: .leading)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(NinjaTheme.hairline, lineWidth: 1))
            }
        }
    }

    private func startScan() {
        appState.startSmartScan()
    }
}
