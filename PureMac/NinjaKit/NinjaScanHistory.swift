import Combine
import Foundation

// MARK: - Smart Scan history (MacNinja)
//
// Lightweight, persistent log of completed Smart Scans shown on the
// Overview page. Kept in NinjaKit so upstream ViewModels only need a
// single record(...) call at scan completion.

struct NinjaScanHistoryEntry: Codable, Identifiable, Equatable {
    let id: UUID
    let completedAt: Date
    let itemCount: Int
    let totalSize: Int64

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file)
    }
}

@MainActor
final class NinjaScanHistory: ObservableObject {
    static let shared = NinjaScanHistory()

    /// Newest first.
    @Published private(set) var entries: [NinjaScanHistoryEntry] = []

    var latest: NinjaScanHistoryEntry? { entries.first }

    private let defaults: UserDefaults
    private let storageKey = "MacNinja.SmartScanHistory"
    private let limit = 20

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([NinjaScanHistoryEntry].self, from: data) {
            entries = decoded.sorted { $0.completedAt > $1.completedAt }
        }
    }

    @discardableResult
    func record(completedAt: Date, itemCount: Int, totalSize: Int64) -> NinjaScanHistoryEntry {
        let entry = NinjaScanHistoryEntry(
            id: UUID(),
            completedAt: completedAt,
            itemCount: itemCount,
            totalSize: totalSize
        )
        entries.insert(entry, at: 0)
        if entries.count > limit {
            entries = Array(entries.prefix(limit))
        }
        save()
        return entry
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
