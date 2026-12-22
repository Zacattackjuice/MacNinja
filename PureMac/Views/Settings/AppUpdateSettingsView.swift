import AppKit
import SwiftUI

struct AppUpdateSettingsView: View {
    @ObservedObject private var updater = NinjaUpdater.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Keep PureMac up to date")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Checks the official app releases on GitHub.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if updater.isChecking { ProgressView().controlSize(.small) }
                Button("Check for Updates") { updater.checkForUpdates() }
                    .buttonStyle(.ninjaSecondary)
                    .disabled(updater.isChecking || updater.isInstalling)
                    .accessibilityIdentifier("settings.checkForUpdates")
            }

            status

            if let checked = updater.lastChecked {
                Text(String(format: String(localized: "Last checked: %@"), checked.formatted(date: .abbreviated, time: .shortened)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()
            HStack(spacing: 16) {
                Link("View releases", destination: NinjaUpdater.releasesURL)
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.86))
                Text(String(format: String(localized: "Version %@"), NinjaUpdater.installedVersion))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var status: some View {
        switch updater.state {
        case .idle:
            EmptyView()
        case .checking:
            Label("Checking for updates…", systemImage: "arrow.down.circle.fill")
                .foregroundStyle(.secondary)
        case .available(let release):
            VStack(alignment: .leading, spacing: 10) {
                Label(
                    String(format: String(localized: "PureMac %@ is available"), release.displayVersion),
                    systemImage: "arrow.down.circle.fill"
                )
                .foregroundStyle(NinjaTheme.accentBright)

                if let notes = release.notes, !notes.isEmpty {
                    Text(notes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 12) {
                    Button("Download & Install") { updater.downloadAndInstall() }
                        .buttonStyle(.ninjaPrimary)
                        .accessibilityIdentifier("settings.installUpdate")
                    Button("Skip this version") { updater.skipAvailableVersion() }
                        .buttonStyle(.ninjaText)
                    if let notesURL = release.notesURL {
                        Link("Release notes", destination: notesURL)
                            .buttonStyle(.plain)
                            .foregroundStyle(.white.opacity(0.86))
                    }
                }
            }
        case .downloading:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Downloading update…")
                    .foregroundStyle(.secondary)
            }
        case .installing:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Installing update… MacNinja will relaunch.")
                    .foregroundStyle(.secondary)
            }
        case .upToDate:
            Label("You're using the latest available version of PureMac.", systemImage: "checkmark.circle.fill")
                .foregroundStyle(NinjaTheme.mint)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Label("Couldn't check for updates", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Tint.orange)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Retry") { updater.checkForUpdates() }
                    .buttonStyle(.ninjaText)
                    .disabled(updater.isChecking || updater.isInstalling)
            }
        }
    }
}
