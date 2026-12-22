import AppKit
import Foundation
import UserNotifications

// MARK: - Local notifications + click routing (MacNinja)

enum NinjaNotificationDestination: String, Sendable {
    case security
    case schedule
    case storage
    case memory
    case ports
}

@MainActor
enum NinjaNotifier {
    @discardableResult
    static func requestAuthorization() async -> UNAuthorizationStatus {
        let center = UNUserNotificationCenter.current()
        let current = await center.notificationSettings().authorizationStatus
        if current == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        return await center.notificationSettings().authorizationStatus
    }

    static func post(
        identifier: String,
        title: String,
        body: String,
        destination: NinjaNotificationDestination
    ) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = "MacNinja"
        content.userInfo = ["ninja.destination": destination.rawValue]
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// Brings the user to the screen that resolves the notification.
    @MainActor
    static func open(_ destination: NinjaNotificationDestination) {
        switch destination {
        case .security:
            NinjaSecurityAttention.openSecuritySettings()
        case .schedule:
            WindowOpener.shared.openSection(.schedule)
        case .storage:
            WindowOpener.shared.openSection(.smartScan)
        case .memory:
            WindowOpener.shared.openSection(.performance)
        case .ports:
            WindowOpener.shared.openSection(.ports)
        }
    }
}

/// Routes notification clicks to the right MacNinja page or System Settings
/// pane. Kept separate from AppDelegate so the delegate methods stay
/// nonisolated and safe to call from UserNotifications' queue.
final class NinjaNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let raw = response.notification.request.content.userInfo["ninja.destination"] as? String
        let destination = raw.flatMap(NinjaNotificationDestination.init(rawValue:))
        Task { @MainActor in
            if let destination {
                NinjaNotifier.open(destination)
            } else {
                WindowOpener.shared.showMainWindow()
            }
            completionHandler()
        }
    }
}
