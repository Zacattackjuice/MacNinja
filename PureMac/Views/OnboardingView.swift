import SwiftUI

struct OnboardingView: View {
    let onFinish: () -> Void
    @State private var hasAccess = FullDiskAccessManager.shared.hasFullDiskAccess
    @State private var openedSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // MacNinja reskin: brand header (tile + wordmark). The guide
            // content and Full Disk Access flow below are unchanged.
            HStack(spacing: 14) {
                NinjaBrandMark(size: 58, glows: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("MacNinja")
                        .font(.system(size: 26, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Text("Free Mac care — cleanup, apps, storage, checks.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Text("Setup guide")
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Choose Scan this Mac in Overview to start a scan.")
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text(LocalizedStringKey(hasAccess ? "Full Disk Access granted" : "Full Disk Access is off"))
                        .font(.headline)
                } icon: {
                    Image(systemName: hasAccess ? "checkmark.shield" : "lock.shield")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                if !hasAccess {
                    Text("Some protected locations are unavailable. Full Disk Access allows a more complete scan.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Privacy & Security → Full Disk Access")
                        .font(.callout)
                    HStack(spacing: 16) {
                        AppBundleDragHandle()
                        VStack(alignment: .leading, spacing: 8) {
                            Button(LocalizedStringKey(openedSettings ? "Reopen Settings" : "Open Settings & reveal PureMac"), action: openSettings)
                                .buttonStyle(.ninjaPrimary)
                            if openedSettings {
                                Button("Reveal app again") { FullDiskAccessManager.shared.revealAppInFinder() }
                                    .buttonStyle(.ninjaSecondary)
                                Button("Reset permissions") {
                                    _ = FullDiskAccessManager.shared.resetFullDiskAccess()
                                    FullDiskAccessManager.shared.triggerRegistration()
                                    refresh()
                                }
                                .buttonStyle(.ninjaText)
                            }
                        }
                    }
                    .padding(.top, 3)
                }
            }
            Divider()
            HStack(spacing: 10) {
                Button("Check again", action: refresh)
                    .buttonStyle(.ninjaSecondary)
                Spacer()
                Button("Done", action: onFinish)
                    .buttonStyle(.ninjaPrimary)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 490, alignment: .leading)
        .background(NinjaCanvas().opacity(0.65))
        .onAppear {
            FullDiskAccessManager.shared.triggerRegistration()
            refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
    }

    private func refresh() {
        hasAccess = FullDiskAccessManager.shared.hasFullDiskAccess
    }

    private func openSettings() {
        openedSettings = true
        FullDiskAccessManager.shared.openFullDiskAccessSettings()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            FullDiskAccessManager.shared.revealAppInFinder()
        }
    }
}
