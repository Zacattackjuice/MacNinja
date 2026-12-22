import Combine
import Foundation
import SwiftUI

// MARK: - Tray card preferences (Settings → Tray)
//
// Every card in the menu-bar tray panel can be switched on or off from
// Settings. Visibility is stored per card in UserDefaults (default: on) so
// existing users keep the full panel until they opt out, and changes apply
// the next time the tray opens (and live if it is already open).

enum NinjaTrayCard: String, CaseIterable, Identifiable, Sendable {
    case attention
    case storage
    case battery
    case memory
    case cpu
    case wifi
    case ports
    case schedule

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .attention: return "Needs attention"
        case .storage: return "Storage"
        case .battery: return "Battery"
        case .memory: return "Memory"
        case .cpu: return "CPU"
        case .wifi: return "Wi-Fi"
        case .ports: return "Open Ports"
        case .schedule: return "Schedule"
        }
    }

    var detail: LocalizedStringKey {
        switch self {
        case .attention: return "Apps waiting for approval in Privacy & Security."
        case .storage: return "Disk usage and free space."
        case .battery: return "Battery charge, health and cycle count."
        case .memory: return "Memory pressure and the apps using the most memory."
        case .cpu: return "Processor load, core count and chip name."
        case .wifi: return "Live download and upload throughput, plus Speed Test."
        case .ports: return "Local TCP and UDP ports currently in use."
        case .schedule: return "Next automatic Smart Scan."
        }
    }

    var systemImage: String {
        switch self {
        case .attention: return "exclamationmark.triangle.fill"
        case .storage: return "internaldrive.fill"
        case .battery: return "battery.75"
        case .memory: return "memorychip.fill"
        case .cpu: return "cpu.fill"
        case .wifi: return "wifi"
        case .ports: return "server.rack"
        case .schedule: return "calendar.badge.clock"
        }
    }

    var defaultsKey: String { "settings.tray.show.\(rawValue)" }

    static func isVisible(_ card: NinjaTrayCard, defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: card.defaultsKey) != nil else { return true }
        return defaults.bool(forKey: card.defaultsKey)
    }

    static func setVisible(_ card: NinjaTrayCard, _ visible: Bool, defaults: UserDefaults = .standard) {
        defaults.set(visible, forKey: card.defaultsKey)
    }

    static func visibleCards(in defaults: UserDefaults = .standard) -> [NinjaTrayCard] {
        allCases.filter { isVisible($0, defaults: defaults) }
    }

    static func resetAll(defaults: UserDefaults = .standard) {
        for card in allCases {
            defaults.removeObject(forKey: card.defaultsKey)
        }
    }
}

@MainActor
final class NinjaTrayCardPreferences: ObservableObject {
    @Published private(set) var visible: Set<NinjaTrayCard>

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.visible = Set(NinjaTrayCard.visibleCards(in: defaults))
    }

    func isVisible(_ card: NinjaTrayCard) -> Bool {
        visible.contains(card)
    }

    func setVisible(_ card: NinjaTrayCard, _ isVisible: Bool) {
        NinjaTrayCard.setVisible(card, isVisible, defaults: defaults)
        reload()
    }

    func resetAll() {
        NinjaTrayCard.resetAll(defaults: defaults)
        reload()
    }

    func reload() {
        let updated = Set(NinjaTrayCard.visibleCards(in: defaults))
        if updated != visible {
            visible = updated
        }
    }
}
