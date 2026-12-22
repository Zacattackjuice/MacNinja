import AppKit
import SwiftUI

// MARK: - Time Machine (MacNinja My Tools page)
//
// Local Time Machine snapshots used to live at the bottom of Performance.
// They now have their own My Tools container/page (same inspector logic
// and confirmation dialogs as upstream; presentation only).

struct NinjaTimeMachineView: View {
    private let inspector = PerformanceInspector()
    @Environment(\.ninjaBackAction) private var backAction
    @State private var snapshots: [PerformanceSnapshot] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var snapshotPendingDeletion: PerformanceSnapshot?
    @State private var deletingSnapshotID: String?
    @State private var deletionError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header

                Text("Local snapshots are point-in-time copies macOS keeps on this Mac for Time Machine. Review them here and remove snapshots you no longer need.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                content
            }
            .frame(maxWidth: 920, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .navigationTitle("Time Machine")
        .task { await refresh() }
        .alert("Delete local snapshot?", isPresented: deletionConfirmationPresented) {
            Button("Cancel", role: .cancel) { snapshotPendingDeletion = nil }
            Button("Delete Snapshot", role: .destructive) {
                guard let snapshot = snapshotPendingDeletion else { return }
                snapshotPendingDeletion = nil
                Task { await delete(snapshot) }
            }
        } message: {
            Text(snapshotDeletionMessage)
        }
        .alert("Snapshot could not be deleted", isPresented: deletionErrorPresented) {
            Button("OK", role: .cancel) { deletionError = nil }
        } message: {
            Text(deletionError ?? String(localized: "Unknown error"))
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            if let backAction {
                NinjaBackButton(action: backAction)
            }
            NinjaPageTitle("Time Machine")
            Spacer(minLength: 12)
            Button("Time Machine Settings") { openTimeMachineSettings() }
                .buttonStyle(.ninjaPrimary)
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Reading local snapshots…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 24)
        } else if let loadError {
            VStack(alignment: .leading, spacing: 10) {
                Label("Snapshots could not be read", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                Text(loadError)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Button("Try Again") { Task { await refresh() } }
                    .buttonStyle(.ninjaSecondary)
            }
            .padding(.vertical, 12)
        } else if snapshots.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "clock.fill")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("No local snapshots")
                    .font(.headline)
                Text("macOS did not report any local Time Machine snapshots on this Mac.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 60)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("Local snapshots")
                        .font(.headline)
                    Text("\(snapshots.count) found")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 0) {
                    ForEach(Array(snapshots.enumerated()), id: \.element.id) { index, snapshot in
                        snapshotRow(snapshot)
                        if index < snapshots.count - 1 {
                            Rectangle().fill(NinjaTheme.hairline).frame(height: 1)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .ninjaGlass(cornerRadius: 16, tier: .card)

                Text("macOS does not report reliable per-snapshot sizes in this listing.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func snapshotRow(_ snapshot: PerformanceSnapshot) -> some View {
        let isDeleting = deletingSnapshotID == snapshot.id
        let deletionInProgress = deletingSnapshotID != nil
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(snapshot.kind.title)
                        .font(.system(size: 13, weight: .medium))
                    if let date = snapshot.date {
                        Text(date.formatted(date: .abbreviated, time: .shortened))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
                Text(snapshot.identifier)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 7) {
                Text("Size unavailable")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                if PerformanceInspector.deletionTimestamp(for: snapshot) != nil {
                    Button(role: .destructive) {
                        snapshotPendingDeletion = snapshot
                    } label: {
                        if isDeleting {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Delete", systemImage: "trash.fill")
                        }
                    }
                    .buttonStyle(NinjaButtonStyle(kind: .destructive))
                    .disabled(deletionInProgress)
                }
            }
        }
        .padding(.vertical, 12)
    }

    private var deletionConfirmationPresented: Binding<Bool> {
        Binding(
            get: { snapshotPendingDeletion != nil },
            set: { if !$0 { snapshotPendingDeletion = nil } }
        )
    }

    private var snapshotDeletionMessage: String {
        guard let snapshot = snapshotPendingDeletion else {
            return String(localized: "This permanently removes the selected Time Machine snapshot.")
        }
        return String(localized: "This permanently removes \(snapshot.identifier). Its size is unknown, and the action cannot be undone.")
    }

    private var deletionErrorPresented: Binding<Bool> {
        Binding(
            get: { deletionError != nil },
            set: { if !$0 { deletionError = nil } }
        )
    }

    @MainActor
    private func refresh() async {
        guard !isLoading || snapshots.isEmpty else { return }
        isLoading = true
        loadError = nil
        do {
            let inspection = try await inspector.inspect()
            snapshots = inspection.snapshots
        } catch is CancellationError {
            return
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }

    @MainActor
    private func delete(_ snapshot: PerformanceSnapshot) async {
        guard deletingSnapshotID == nil else { return }
        deletingSnapshotID = snapshot.id
        defer { deletingSnapshotID = nil }
        do {
            try await inspector.deleteSnapshot(snapshot)
            let inspection = try await inspector.inspect()
            snapshots = inspection.snapshots
        } catch is CancellationError {
            return
        } catch {
            deletionError = error.localizedDescription
        }
    }

    private func openTimeMachineSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.TimeMachine-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }
}
