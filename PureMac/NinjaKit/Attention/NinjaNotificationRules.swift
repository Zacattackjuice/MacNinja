import Foundation

// MARK: - Notification rules (pure, unit-testable)
//
// The attention center samples the machine periodically and asks these small
// value types whether a user-facing notification should be sent. Keeping the
// thresholds and de-duplication rules pure makes them easy to test without
// touching UserNotifications or the live system.

enum NinjaStorageMilestones {
    static let milestones = [25, 50, 75, 100]

    static func reachedMilestone(usedFraction: Double) -> Int {
        let percent = min(100, max(0, usedFraction * 100))
        return milestones.last(where: { percent >= Double($0) }) ?? 0
    }

    /// Returns the milestone to notify (if a new one was crossed) and the
    /// updated persisted milestone. Dropping 5 percentage points below the
    /// last notified milestone re-arms the crossing so oscillating around a
    /// threshold doesn't spam notifications.
    static func evaluate(usedFraction: Double, lastNotified: Int) -> (notify: Int?, lastNotified: Int) {
        let percent = min(100, max(0, usedFraction * 100))
        let reached = reachedMilestone(usedFraction: usedFraction)
        if reached > lastNotified {
            return (reached, reached)
        }
        if lastNotified > 0 && percent <= Double(lastNotified) - 5 {
            return (nil, reached)
        }
        return (nil, lastNotified)
    }
}

struct NinjaMemoryAlertRule: Equatable {
    static let threshold = 0.75
    static let resetThreshold = 0.68
    static let cooldown: TimeInterval = 30 * 60

    var isAbove: Bool
    var lastNotified: Date?

    mutating func evaluate(fraction: Double, now: Date) -> Bool {
        if fraction > Self.threshold {
            let cooldownElapsed = lastNotified.map { now.timeIntervalSince($0) >= Self.cooldown } ?? true
            let shouldNotify = !isAbove || cooldownElapsed
            isAbove = true
            if shouldNotify {
                lastNotified = now
                return true
            }
            return false
        }
        if fraction < Self.resetThreshold {
            isAbove = false
        }
        return false
    }
}

enum NinjaScheduleDueRule {
    /// A scheduled clean counts as due when its next run is within `leadTime`
    /// of now (or already past). Returns the due date so callers can de-dupe
    /// per scheduled occurrence.
    static func dueDate(schedule: NinjaTraySchedule, now: Date, leadTime: TimeInterval = 120) -> Date? {
        guard schedule.isEnabled, let next = schedule.nextRun else { return nil }
        return next.timeIntervalSince(now) <= leadTime ? next : nil
    }
}

enum NinjaPortNotificationRule {
    /// Presence is keyed by port number + transport (not PID) so a dev server
    /// restarting on the same port doesn't re-notify, while a port that was
    /// closed and opened again is treated as newly created.
    static func presenceKey(for binding: NinjaPortBinding) -> String {
        "\(binding.port)/\(binding.transport.rawValue)"
    }

    static func presenceKeys(for bindings: [NinjaPortBinding]) -> Set<String> {
        Set(bindings.map(presenceKey(for:)))
    }

    /// `previous == nil` means this is the first scan baseline: nothing is
    /// reported as new so launching MacNinja doesn't alert for existing ports.
    static func newlyOpened(previous: Set<String>?, bindings: [NinjaPortBinding]) -> [NinjaPortBinding] {
        guard let previous else { return [] }
        var emitted = Set<String>()
        var result: [NinjaPortBinding] = []
        for binding in bindings {
            let key = presenceKey(for: binding)
            guard !previous.contains(key), emitted.insert(key).inserted else { continue }
            result.append(binding)
        }
        return result
    }
}
