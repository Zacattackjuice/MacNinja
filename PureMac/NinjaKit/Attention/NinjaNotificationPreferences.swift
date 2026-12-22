import Combine
import Foundation
import SwiftUI

// MARK: - Notification preferences (Settings → Notifications)
//
// Every kind of local alert can be muted independently from Settings. The
// preference is stored per kind in UserDefaults (default: on) and checked by
// NinjaAttentionCenter right before posting. Detection and de-duplication
// keep running while a kind is muted, so switching it back on never replays
// events that happened while it was off.

enum NinjaNotificationKind: String, CaseIterable, Identifiable, Sendable {
    case security
    case schedule
    case storage
    case memory
    case ports

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .security: return "Security approvals"
        case .schedule: return "Scheduled scans"
        case .storage: return "Storage milestones"
        case .memory: return "High memory use"
        case .ports: return "New ports"
        }
    }

    var detail: LocalizedStringKey {
        switch self {
        case .security: return "An app needs approval in Privacy & Security."
        case .schedule: return "A scheduled scan is due or finishes."
        case .storage: return "Disk usage crosses 25%, 50%, 75% or 100%."
        case .memory: return "Memory use rises above 75%."
        case .ports: return "A local TCP or UDP port starts listening."
        }
    }

    var systemImage: String {
        switch self {
        case .security: return "checkmark.shield.fill"
        case .schedule: return "calendar.badge.clock"
        case .storage: return "internaldrive.fill"
        case .memory: return "memorychip.fill"
        case .ports: return "server.rack"
        }
    }

    var defaultsKey: String { "settings.notifications.\(rawValue)" }

    var destination: NinjaNotificationDestination {
        switch self {
        case .security: return .security
        case .schedule: return .schedule
        case .storage: return .storage
        case .memory: return .memory
        case .ports: return .ports
        }
    }

    static func isEnabled(_ kind: NinjaNotificationKind, defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: kind.defaultsKey) != nil else { return true }
        return defaults.bool(forKey: kind.defaultsKey)
    }

    static func setEnabled(_ kind: NinjaNotificationKind, _ enabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: kind.defaultsKey)
    }

    static func enabledKinds(in defaults: UserDefaults = .standard) -> Set<NinjaNotificationKind> {
        Set(allCases.filter { isEnabled($0, defaults: defaults) })
    }
}

@MainActor
final class NinjaNotificationPreferences: ObservableObject {
    @Published private(set) var enabled: Set<NinjaNotificationKind>

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.enabled = NinjaNotificationKind.enabledKinds(in: defaults)
    }

    func isEnabled(_ kind: NinjaNotificationKind) -> Bool {
        enabled.contains(kind)
    }

    func setEnabled(_ kind: NinjaNotificationKind, _ isEnabled: Bool) {
        NinjaNotificationKind.setEnabled(kind, isEnabled, defaults: defaults)
        reload()
    }

    func reload() {
        let updated = NinjaNotificationKind.enabledKinds(in: defaults)
        if updated != enabled {
            enabled = updated
        }
    }
}
