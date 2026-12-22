import Darwin
import XCTest
@testable import PureMac

final class NinjaAttentionTests: XCTestCase {
    // MARK: Storage milestones

    func testStorageMilestonesNotifyAtEachQuarter() {
        XCTAssertEqual(NinjaStorageMilestones.reachedMilestone(usedFraction: 0.24), 0)
        XCTAssertEqual(NinjaStorageMilestones.reachedMilestone(usedFraction: 0.26), 25)
        XCTAssertEqual(NinjaStorageMilestones.reachedMilestone(usedFraction: 0.51), 50)
        XCTAssertEqual(NinjaStorageMilestones.reachedMilestone(usedFraction: 0.76), 75)
        XCTAssertEqual(NinjaStorageMilestones.reachedMilestone(usedFraction: 1.0), 100)
        XCTAssertEqual(NinjaStorageMilestones.reachedMilestone(usedFraction: -1), 0)
        XCTAssertEqual(NinjaStorageMilestones.reachedMilestone(usedFraction: 2), 100)

        let first = NinjaStorageMilestones.evaluate(usedFraction: 0.26, lastNotified: 0)
        XCTAssertEqual(first.notify, 25)
        XCTAssertEqual(first.lastNotified, 25)

        let steady = NinjaStorageMilestones.evaluate(usedFraction: 0.49, lastNotified: 25)
        XCTAssertNil(steady.notify)
        XCTAssertEqual(steady.lastNotified, 25)

        let second = NinjaStorageMilestones.evaluate(usedFraction: 0.52, lastNotified: 25)
        XCTAssertEqual(second.notify, 50)
        XCTAssertEqual(second.lastNotified, 50)

        let third = NinjaStorageMilestones.evaluate(usedFraction: 0.77, lastNotified: 50)
        XCTAssertEqual(third.notify, 75)
        XCTAssertEqual(third.lastNotified, 75)

        let alreadyNotified = NinjaStorageMilestones.evaluate(usedFraction: 0.80, lastNotified: 75)
        XCTAssertNil(alreadyNotified.notify)
        XCTAssertEqual(alreadyNotified.lastNotified, 75)
    }

    func testStorageMilestonesReArmAfterDroppingBelowThreshold() {
        // 71% is still within the 5-point hysteresis band of 75.
        let close = NinjaStorageMilestones.evaluate(usedFraction: 0.71, lastNotified: 75)
        XCTAssertNil(close.notify)
        XCTAssertEqual(close.lastNotified, 75)

        // Dropping to 69% re-arms the 75% milestone.
        let dropped = NinjaStorageMilestones.evaluate(usedFraction: 0.69, lastNotified: 75)
        XCTAssertNil(dropped.notify)
        XCTAssertEqual(dropped.lastNotified, 50)

        // Rising past 75% again notifies once.
        let crossedAgain = NinjaStorageMilestones.evaluate(usedFraction: 0.76, lastNotified: 50)
        XCTAssertEqual(crossedAgain.notify, 75)
        XCTAssertEqual(crossedAgain.lastNotified, 75)

        // A fresh launch already above several milestones reports the highest one.
        let high = NinjaStorageMilestones.evaluate(usedFraction: 0.85, lastNotified: 0)
        XCTAssertEqual(high.notify, 75)
        XCTAssertEqual(high.lastNotified, 75)

        let full = NinjaStorageMilestones.evaluate(usedFraction: 1.0, lastNotified: 75)
        XCTAssertEqual(full.notify, 100)
    }

    // MARK: Memory alert

    func testMemoryAlertCrossesThresholdAndUsesHysteresis() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var rule = NinjaMemoryAlertRule(isAbove: false, lastNotified: nil)

        XCTAssertFalse(rule.evaluate(fraction: 0.70, now: start))
        XCTAssertTrue(rule.evaluate(fraction: 0.76, now: start))
        XCTAssertTrue(rule.isAbove)

        // Still above, inside cooldown → no repeat.
        XCTAssertFalse(rule.evaluate(fraction: 0.80, now: start.addingTimeInterval(60)))
        XCTAssertTrue(rule.isAbove)

        // Between reset and threshold stays armed, so no new crossing.
        XCTAssertFalse(rule.evaluate(fraction: 0.70, now: start.addingTimeInterval(120)))
        XCTAssertTrue(rule.isAbove)
        XCTAssertFalse(rule.evaluate(fraction: 0.77, now: start.addingTimeInterval(180)))

        // Dropping below the reset threshold re-arms the warning.
        XCTAssertFalse(rule.evaluate(fraction: 0.65, now: start.addingTimeInterval(240)))
        XCTAssertFalse(rule.isAbove)
        XCTAssertTrue(rule.evaluate(fraction: 0.76, now: start.addingTimeInterval(300)))
    }

    func testMemoryAlertRemindsAgainAfterCooldownWhileStillHigh() {
        let start = Date(timeIntervalSince1970: 2_000_000)
        var rule = NinjaMemoryAlertRule(isAbove: false, lastNotified: nil)
        XCTAssertTrue(rule.evaluate(fraction: 0.80, now: start))
        XCTAssertFalse(rule.evaluate(fraction: 0.80, now: start.addingTimeInterval(600)))
        XCTAssertTrue(rule.evaluate(fraction: 0.80, now: start.addingTimeInterval(NinjaMemoryAlertRule.cooldown + 1)))
    }

    // MARK: Schedule due

    func testScheduledCleanDueRule() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        var schedule = NinjaTraySchedule()
        schedule.isEnabled = false
        schedule.nextRun = now.addingTimeInterval(30)
        XCTAssertNil(NinjaScheduleDueRule.dueDate(schedule: schedule, now: now))

        schedule.isEnabled = true
        schedule.nextRun = now.addingTimeInterval(3600)
        XCTAssertNil(NinjaScheduleDueRule.dueDate(schedule: schedule, now: now))

        let dueSoon = now.addingTimeInterval(60)
        schedule.nextRun = dueSoon
        XCTAssertEqual(NinjaScheduleDueRule.dueDate(schedule: schedule, now: now), dueSoon)

        let overdue = now.addingTimeInterval(-300)
        schedule.nextRun = overdue
        XCTAssertEqual(NinjaScheduleDueRule.dueDate(schedule: schedule, now: now), overdue)

        schedule.nextRun = nil
        XCTAssertNil(NinjaScheduleDueRule.dueDate(schedule: schedule, now: now))
    }

    // MARK: New port detection

    private func binding(port: Int, transport: NinjaPortTransport = .tcp, pid: Int32 = 100, name: String = "node", address: String = "127.0.0.1", family: String = "IPv4") -> NinjaPortBinding {
        NinjaPortBinding(pid: pid, processName: name, transport: transport, address: address, family: family, port: port)
    }

    func testNewPortRuleUsesBaselineAndReportsNewlyOpenedOnce() {
        let first = [binding(port: 3000), binding(port: 5173)]
        XCTAssertTrue(NinjaPortNotificationRule.newlyOpened(previous: nil, bindings: first).isEmpty)

        let baseline = NinjaPortNotificationRule.presenceKeys(for: first)
        let same = [binding(port: 3000, pid: 999), binding(port: 5173)]
        XCTAssertTrue(NinjaPortNotificationRule.newlyOpened(previous: baseline, bindings: same).isEmpty)

        // IPv4 + IPv6 listeners for the same new port produce one notification.
        let added = same + [binding(port: 8080), binding(port: 8080, address: "*", family: "IPv6")]
        let opened = NinjaPortNotificationRule.newlyOpened(previous: baseline, bindings: added)
        XCTAssertEqual(opened.count, 1)
        XCTAssertEqual(opened.first?.port, 8080)

        // Closed then reopened counts as newly created again.
        let after = NinjaPortNotificationRule.presenceKeys(for: added)
        let reopened = [binding(port: 8080)]
        XCTAssertEqual(NinjaPortNotificationRule.newlyOpened(previous: after, bindings: reopened).count, 0)
        let closed = [binding(port: 5173)]
        let closedKeys = NinjaPortNotificationRule.presenceKeys(for: closed)
        XCTAssertEqual(NinjaPortNotificationRule.newlyOpened(previous: closedKeys, bindings: reopened).map(\.port), [8080])

        // TCP and UDP on the same number are distinct endpoints.
        let udpAdded = [binding(port: 5173), binding(port: 5173, transport: .udp)]
        XCTAssertEqual(NinjaPortNotificationRule.newlyOpened(previous: closedKeys, bindings: udpAdded).first?.transport, .udp)
    }

    // MARK: Browser URLs

    func testBrowserURLBuilderOnlyOpensConcreteIPAddresses() {
        XCTAssertEqual(NinjaPortURLBuilder.browserURL(address: "127.0.0.1", port: 4848)?.absoluteString, "http://127.0.0.1:4848")
        XCTAssertEqual(NinjaPortURLBuilder.browserURL(address: "192.168.0.12", port: 7000)?.absoluteString, "http://192.168.0.12:7000")
        XCTAssertEqual(NinjaPortURLBuilder.browserURL(address: "::1", port: 3000)?.absoluteString, "http://[::1]:3000")
        XCTAssertEqual(NinjaPortURLBuilder.browserURL(address: "0.0.0.0", port: 8080)?.absoluteString, "http://127.0.0.1:8080")
        XCTAssertEqual(NinjaPortURLBuilder.browserURL(address: "::", port: 8080)?.absoluteString, "http://[::1]:8080")

        XCTAssertNil(NinjaPortURLBuilder.browserURL(address: "*", port: 8080))
        XCTAssertNil(NinjaPortURLBuilder.browserURL(address: "localhost", port: 8080))
        XCTAssertNil(NinjaPortURLBuilder.browserURL(address: "not-an-ip", port: 8080))
        XCTAssertNil(NinjaPortURLBuilder.browserURL(address: "127.0.0.1", port: 0))
        XCTAssertNil(NinjaPortURLBuilder.browserURL(address: "127.0.0.1", port: 70000))
        XCTAssertNil(NinjaPortURLBuilder.browserURL(address: "fe80::1%lo0", port: 8080))

        let concrete = binding(port: 3000, address: "127.0.0.1")
        XCTAssertEqual(NinjaPortURLBuilder.browserURL(for: concrete)?.absoluteString, "http://127.0.0.1:3000")
        let wildcard = binding(port: 3000, address: "*", family: "IPv6")
        XCTAssertNil(NinjaPortURLBuilder.browserURL(for: wildcard))
    }

    // MARK: Security attention scanner

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("NinjaAttentionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func makeAppBundle(named name: String, in directory: URL, quarantined: Bool) throws -> URL {
        let app = directory.appendingPathComponent("\(name).app", isDirectory: true)
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        if quarantined {
            let stamp = "0081;6b29906f;Safari;"
            let result = stamp.withCString { value in
                setxattr(app.path, "com.apple.quarantine", value, strlen(value), 0, 0)
            }
            XCTAssertEqual(result, 0)
        }
        return app
    }

    func testSecurityScannerFindsOnlyQuarantinedAppBundles() throws {
        let root = try makeTemporaryDirectory()
        let blocked = try makeAppBundle(named: "BlockedTest", in: root, quarantined: true)
        _ = try makeAppBundle(named: "CleanTest", in: root, quarantined: false)
        try "not an app".write(to: root.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)

        let candidates = NinjaSecurityAttentionScanner.quarantinedApps(in: [root], maxNestedDepth: 0)
        XCTAssertEqual(candidates.map(\.name), ["BlockedTest"])
        XCTAssertEqual(candidates.first?.path, blocked.standardizedFileURL.path)
        XCTAssertFalse(candidates.first?.stamp.isEmpty ?? true)

        let scanned = NinjaSecurityAttentionScanner.scan(directories: [root], maxNestedDepth: 0) { _ in true }
        XCTAssertEqual(scanned.map(\.name), ["BlockedTest"])

        let none = NinjaSecurityAttentionScanner.scan(directories: [root], maxNestedDepth: 0) { _ in false }
        XCTAssertTrue(none.isEmpty)

        // Non-quarantined apps never trigger the slow Gatekeeper checks.
        XCTAssertFalse(NinjaSecurityAttentionScanner.requiresManualSecurityAcceptance(for: root.appendingPathComponent("CleanTest.app")))
    }

    func testSecurityScannerFindsNestedQuarantinedBundlesWithinDepth() throws {
        let root = try makeTemporaryDirectory()
        let nested = root.appendingPathComponent("Utilities", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        _ = try makeAppBundle(named: "NestedTest", in: nested, quarantined: true)

        XCTAssertTrue(NinjaSecurityAttentionScanner.quarantinedApps(in: [root], maxNestedDepth: 0).isEmpty)
        XCTAssertEqual(NinjaSecurityAttentionScanner.quarantinedApps(in: [root], maxNestedDepth: 1).map(\.name), ["NestedTest"])
    }

    func testSecuritySettingsDeepLinkTargetsSecurityPane() {
        XCTAssertEqual(
            NinjaSecurityAttention.settingsURLString,
            "x-apple.systempreferences:com.apple.preference.security?Security"
        )
        XCTAssertNotNil(NinjaSecurityAttention.securitySettingsURL)
    }

    // MARK: Port closer

    func testPortCloserRejectsSystemAndOwnProcess() {
        XCTAssertNotNil(NinjaPortCloser.validationError(pid: 0))
        XCTAssertNotNil(NinjaPortCloser.validationError(pid: 1))
        XCTAssertNotNil(NinjaPortCloser.validationError(pid: getpid()))
        XCTAssertNil(NinjaPortCloser.validationError(pid: 2))
        XCTAssertNotNil(NinjaPortCloser.terminate(pid: 0, gracePeriod: 0.05))
        XCTAssertNotNil(NinjaPortCloser.terminate(pid: getpid(), gracePeriod: 0.05))
    }

    func testPortCloserTerminatesChildProcess() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["30"]
        try process.run()
        let pid = process.processIdentifier
        XCTAssertTrue(process.isRunning)

        let error = NinjaPortCloser.terminate(pid: pid, gracePeriod: 0.8)
        XCTAssertNil(error)
        process.waitUntilExit()
        XCTAssertFalse(process.isRunning)
        XCTAssertNotEqual(process.terminationStatus, 0)
    }

    // MARK: Notification preferences

    private func makeNotificationDefaults() -> (UserDefaults, String) {
        let suite = "NinjaAttentionTests.notifications.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (defaults, suite)
    }

    func testNotificationPreferencesDefaultOnAndCanMuteIndividually() {
        let (defaults, suite) = makeNotificationDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(NinjaNotificationKind.enabledKinds(in: defaults), Set(NinjaNotificationKind.allCases))
        XCTAssertTrue(NinjaNotificationKind.isEnabled(.ports, defaults: defaults))

        // Muting ports must not affect any other alert.
        NinjaNotificationKind.setEnabled(.ports, false, defaults: defaults)
        XCTAssertFalse(NinjaNotificationKind.isEnabled(.ports, defaults: defaults))
        for kind in NinjaNotificationKind.allCases where kind != .ports {
            XCTAssertTrue(NinjaNotificationKind.isEnabled(kind, defaults: defaults), "\(kind) should stay enabled")
        }
        XCTAssertEqual(
            NinjaNotificationKind.enabledKinds(in: defaults),
            Set(NinjaNotificationKind.allCases).subtracting([.ports])
        )

        NinjaNotificationKind.setEnabled(.ports, true, defaults: defaults)
        XCTAssertTrue(NinjaNotificationKind.isEnabled(.ports, defaults: defaults))
        XCTAssertEqual(NinjaNotificationKind.enabledKinds(in: defaults), Set(NinjaNotificationKind.allCases))
    }

    @MainActor
    func testNotificationPreferencesObjectPersistsAndReloadsMute() {
        let (defaults, suite) = makeNotificationDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let preferences = NinjaNotificationPreferences(defaults: defaults)
        XCTAssertTrue(preferences.isEnabled(.ports))

        preferences.setEnabled(.ports, false)
        XCTAssertFalse(preferences.isEnabled(.ports))
        XCTAssertTrue(preferences.isEnabled(.security))
        XCTAssertFalse(NinjaNotificationKind.isEnabled(.ports, defaults: defaults))

        // Another object (or relaunch) reads the persisted mute state.
        let reloaded = NinjaNotificationPreferences(defaults: defaults)
        XCTAssertFalse(reloaded.isEnabled(.ports))
        XCTAssertTrue(reloaded.isEnabled(.schedule))

        preferences.setEnabled(.ports, true)
        XCTAssertTrue(preferences.isEnabled(.ports))
    }
}
