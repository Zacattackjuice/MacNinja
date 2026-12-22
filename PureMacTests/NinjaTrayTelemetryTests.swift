import AppKit
import XCTest
@testable import PureMac

final class NinjaTrayTelemetryTests: XCTestCase {
    // MARK: Battery parsing

    func testBatteryParseReadsChargeTimingAndHealth() {
        let power: [String: Any] = [
            "Current Capacity": 76,
            "Max Capacity": 100,
            "Is Charging": true,
            "Is Charged": false,
            "Power Source State": "AC Power",
            "Type": "InternalBattery",
            "Time to Full Charge": 45
        ]
        let registry: [String: Any] = [
            "DesignCapacity": 5000,
            "AppleRawMaxCapacity": 4400,
            "CycleCount": 321,
            "PermanentFailureStatus": 0
        ]
        let info = NinjaBatteryReader.parse(powerSource: power, registry: registry)
        XCTAssertTrue(info.hasBattery)
        XCTAssertEqual(info.percent, 76)
        XCTAssertTrue(info.isCharging)
        XCTAssertFalse(info.isCharged)
        XCTAssertTrue(info.isPluggedIn)
        XCTAssertEqual(info.minutesRemaining, 45)
        XCTAssertEqual(info.healthPercent, 88)
        XCTAssertEqual(info.cycleCount, 321)
        XCTAssertEqual(info.conditionLabel, "Good")
        XCTAssertEqual(info.healthDetail, "88% capacity · 321 cycles")
    }

    func testBatteryWithoutRegistryFallsBackToConditionLabel() {
        let power: [String: Any] = [
            "Current Capacity": 92,
            "Max Capacity": 100,
            "Is Charging": false,
            "Is Charged": false,
            "Power Source State": "Battery Power",
            "Type": "InternalBattery",
            "Time to Empty": 110
        ]
        let info = NinjaBatteryReader.parse(powerSource: power, registry: nil)
        XCTAssertTrue(info.hasBattery)
        XCTAssertEqual(info.percent, 92)
        XCTAssertFalse(info.isPluggedIn)
        XCTAssertEqual(info.minutesRemaining, 110)
        XCTAssertNil(info.healthPercent)
        XCTAssertEqual(info.healthDetail, "Good")
    }

    func testBatteryBelowEightyPercentIsServiceRecommended() {
        let power: [String: Any] = ["Current Capacity": 50, "Max Capacity": 100, "Type": "InternalBattery"]
        let weak = NinjaBatteryReader.parse(powerSource: power, registry: ["DesignCapacity": 5000, "AppleRawMaxCapacity": 3500])
        XCTAssertEqual(weak.healthPercent, 70)
        XCTAssertEqual(weak.conditionLabel, "Service Recommended")

        let failing = NinjaBatteryReader.parse(
            powerSource: power,
            registry: ["DesignCapacity": 5000, "AppleRawMaxCapacity": 4900, "PermanentFailureStatus": 1]
        )
        XCTAssertEqual(failing.healthPercent, 98)
        XCTAssertEqual(failing.conditionLabel, "Service Recommended")
    }

    func testDesktopWithoutBatteryReportsNoBattery() {
        let info = NinjaBatteryReader.parse(powerSource: nil, registry: nil)
        XCTAssertFalse(info.hasBattery)
        XCTAssertEqual(info.conditionLabel, "No battery")
        XCTAssertEqual(info.healthDetail, "Runs on wall power")
    }

    func testBatteryPercentIsClamped() {
        let over: [String: Any] = ["Current Capacity": 105, "Max Capacity": 100, "Type": "InternalBattery"]
        XCTAssertEqual(NinjaBatteryReader.parse(powerSource: over, registry: nil).percent, 100)
        let odd: [String: Any] = ["Current Capacity": 63, "Max Capacity": 90, "Type": "InternalBattery"]
        XCTAssertEqual(NinjaBatteryReader.parse(powerSource: odd, registry: nil).percent, 70)
    }

    // MARK: Network sampling

    func testWrapDeltaHandlesCounterWrap() {
        XCTAssertEqual(NinjaNetworkSampler.wrapDelta(previous: 100, current: 250), 150)
        XCTAssertEqual(NinjaNetworkSampler.wrapDelta(previous: 100, current: 100), 0)
        XCTAssertEqual(NinjaNetworkSampler.wrapDelta(previous: UInt32.max, current: 0), 1)
        XCTAssertEqual(NinjaNetworkSampler.wrapDelta(previous: UInt32.max - 9, current: 5), 15)
    }

    func testRateUsesElapsedTimeAndResetsOnInterfaceChange() {
        let previous = NinjaNetworkCounters(interface: "en0", received: 1_000, sent: 2_000)
        let current = NinjaNetworkCounters(interface: "en0", received: 5_000, sent: 3_000)
        let rate = NinjaNetworkSampler.rate(previous: previous, current: current, elapsed: 2)
        XCTAssertTrue(rate.available)
        XCTAssertEqual(rate.downloadBytesPerSecond, 2_000, accuracy: 0.001)
        XCTAssertEqual(rate.uploadBytesPerSecond, 500, accuracy: 0.001)

        let firstSample = NinjaNetworkSampler.rate(previous: nil, current: current, elapsed: 1)
        XCTAssertEqual(firstSample.downloadBytesPerSecond, 0)
        XCTAssertTrue(firstSample.available)

        let switched = NinjaNetworkSampler.rate(
            previous: previous,
            current: NinjaNetworkCounters(interface: "en1", received: 9_000, sent: 9_000),
            elapsed: 1
        )
        XCTAssertEqual(switched.downloadBytesPerSecond, 0)
        XCTAssertEqual(switched.interface, "en1")

        let zeroElapsed = NinjaNetworkSampler.rate(previous: previous, current: current, elapsed: 0)
        XCTAssertEqual(zeroElapsed.downloadBytesPerSecond, 0)
    }

    func testLiveInterfaceLookupReturnsSomething() {
        let interface = NinjaNetworkSampler.primaryInterface()
        XCTAssertFalse(interface.isEmpty)
        // Counters may legitimately be missing on isolated CI runners; when
        // present they must report the requested interface name.
        if let counters = NinjaNetworkSampler.counters(interface: interface) {
            XCTAssertEqual(counters.interface, interface)
        }
    }

    // MARK: Health score

    func testHealthScoreForHealthyMacIsExcellent() {
        let health = NinjaTrayHealth.evaluate(
            diskFreeFraction: 0.5,
            memoryUsedFraction: 0.4,
            battery: NinjaBatteryInfo(hasBattery: true, percent: 90, healthPercent: 95),
            cpuUsage: 0.15
        )
        XCTAssertEqual(health.score, 100)
        XCTAssertEqual(health.level, .excellent)
        XCTAssertEqual(health.title, "Excellent")
    }

    func testHealthScoreDropsForLowDiskAndMemoryPressure() {
        let healthy = NinjaTrayHealth.evaluate(
            diskFreeFraction: 0.45, memoryUsedFraction: 0.5,
            battery: NinjaBatteryInfo(), cpuUsage: 0.2
        )
        let tight = NinjaTrayHealth.evaluate(
            diskFreeFraction: 0.05, memoryUsedFraction: 0.95,
            battery: NinjaBatteryInfo(), cpuUsage: 0.95
        )
        XCTAssertLessThan(tight.score, healthy.score)
        XCTAssertLessThanOrEqual(abs(tight.score - 47), 1)
        XCTAssertEqual(tight.level, .attention)
    }

    func testHealthScoreIgnoresMissingBatteryButPenalisesBatteryFailure() {
        let desktop = NinjaTrayHealth.evaluate(
            diskFreeFraction: 0.4, memoryUsedFraction: 0.4,
            battery: NinjaBatteryInfo(), cpuUsage: 0.1
        )
        let failed = NinjaTrayHealth.evaluate(
            diskFreeFraction: 0.4, memoryUsedFraction: 0.4,
            battery: NinjaBatteryInfo(hasBattery: true, percent: 80, healthPercent: 0), cpuUsage: 0.1
        )
        XCTAssertEqual(desktop.score, 100)
        XCTAssertLessThan(failed.score, desktop.score)
        XCTAssertEqual(failed.score, 78)
        XCTAssertEqual(failed.level, .good)
    }

    func testHealthScoreLevelThresholds() {
        XCTAssertEqual(NinjaTrayHealth(score: 85, level: .excellent).title, "Excellent")
        XCTAssertEqual(NinjaTrayHealth(score: 70, level: .good).title, "Good")
        XCTAssertEqual(NinjaTrayHealth(score: 50, level: .fair).title, "Fair")
        XCTAssertEqual(NinjaTrayHealth(score: 49, level: .attention).title, "Needs attention")
    }

    // MARK: Formatting

    func testRateAndDurationFormatting() {
        XCTAssertEqual(NinjaTrayFormat.rate(bytesPerSecond: 0), "0 KB/s")
        XCTAssertEqual(NinjaTrayFormat.rate(bytesPerSecond: -10), "0 KB/s")
        XCTAssertTrue(NinjaTrayFormat.rate(bytesPerSecond: 500_000).hasSuffix("/s"))
        XCTAssertTrue(NinjaTrayFormat.rate(bytesPerSecond: 5_000_000).hasSuffix("/s"))
        XCTAssertEqual(NinjaTrayFormat.duration(minutes: 0), "<1m")
        XCTAssertEqual(NinjaTrayFormat.duration(minutes: 12), "12m")
        XCTAssertEqual(NinjaTrayFormat.duration(minutes: 109), "1h 49m")
        XCTAssertEqual(NinjaTrayFormat.duration(minutes: 120), "2h")
    }

    // MARK: Schedule summary

    func testScheduleLoadRequiresConfigConsentAndEnabledFlag() throws {
        let suite = "NinjaTrayTelemetryTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(NinjaTraySchedule.load(defaults: defaults).isEnabled, false)
        XCTAssertNil(NinjaTraySchedule.load(defaults: defaults).nextRun)

        let next = Date().addingTimeInterval(3600)
        var config = ScheduleConfig()
        config.isEnabled = true
        config.interval = .daily
        config.nextRunDate = next
        defaults.set(try JSONEncoder().encode(config), forKey: NinjaTraySchedule.configKey)

        // Onboarding not complete and no explicit consent → not scheduled yet.
        XCTAssertFalse(NinjaTraySchedule.load(defaults: defaults).isEnabled)

        defaults.set(true, forKey: NinjaTraySchedule.consentKey)
        let loaded = NinjaTraySchedule.load(defaults: defaults)
        XCTAssertTrue(loaded.isEnabled)
        XCTAssertEqual(loaded.intervalTitle, ScheduleInterval.daily.rawValue)
        XCTAssertEqual(loaded.nextRun, next)

        // Explicit consent off wins even when onboarding is complete.
        defaults.set(false, forKey: NinjaTraySchedule.consentKey)
        defaults.set(true, forKey: NinjaTraySchedule.onboardingKey)
        XCTAssertFalse(NinjaTraySchedule.load(defaults: defaults).isEnabled)

        config.isEnabled = false
        defaults.set(try JSONEncoder().encode(config), forKey: NinjaTraySchedule.configKey)
        defaults.set(true, forKey: NinjaTraySchedule.consentKey)
        XCTAssertFalse(NinjaTraySchedule.load(defaults: defaults).isEnabled)
    }

    // MARK: Panel layout

    func testTrayLayoutSlidesFromRightEdgeBelowMenuBar() {
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let visible = NSRect(x: 0, y: 0, width: 1440, height: 875)
        let target = NinjaTrayLayout.targetFrame(screenFrame: screen, visibleFrame: visible)
        XCTAssertEqual(target.width, NinjaTrayLayout.width)
        XCTAssertEqual(target.maxX, screen.maxX - NinjaTrayLayout.edgeInset)
        XCTAssertEqual(target.maxY, visible.maxY - NinjaTrayLayout.topInset)
        XCTAssertEqual(target.height, NinjaTrayLayout.maxHeight)

        let hidden = NinjaTrayLayout.hiddenFrame(for: target, screenFrame: screen)
        XCTAssertGreaterThan(hidden.minX, screen.maxX)
        XCTAssertEqual(hidden.minY, target.minY)
        XCTAssertEqual(hidden.width, target.width)

        // Short screens clamp height to the visible frame with margins.
        let shortVisible = NSRect(x: 0, y: 0, width: 1440, height: 540)
        let shortTarget = NinjaTrayLayout.targetFrame(screenFrame: screen, visibleFrame: shortVisible)
        XCTAssertEqual(shortTarget.height, 540 - NinjaTrayLayout.topInset * 2)
        XCTAssertGreaterThanOrEqual(shortTarget.minY, shortVisible.minY)
    }

    func testTrayLayoutUsesScreenRightEdgeOnSecondaryDisplay() {
        let screen = NSRect(x: 1440, y: 0, width: 1728, height: 1117)
        let visible = NSRect(x: 1440, y: 0, width: 1728, height: 1092)
        let target = NinjaTrayLayout.targetFrame(screenFrame: screen, visibleFrame: visible)
        XCTAssertEqual(target.maxX, 1440 + 1728 - NinjaTrayLayout.edgeInset)
        XCTAssertEqual(target.maxY, visible.maxY - NinjaTrayLayout.topInset)
    }

    // MARK: Telemetry object

    @MainActor
    func testTelemetryDerivesFractionsAndPressureLabels() {
        let telemetry = NinjaTrayTelemetry()
        XCTAssertGreaterThan(telemetry.memoryTotal, 0)
        XCTAssertGreaterThanOrEqual(telemetry.memoryFraction, 0)
        XCTAssertLessThanOrEqual(telemetry.memoryFraction, 1)
        XCTAssertGreaterThanOrEqual(telemetry.diskFree, 0)
        XCTAssertFalse(telemetry.cpuName.isEmpty)
        XCTAssertGreaterThan(telemetry.coreCount, 0)
        XCTAssertEqual(telemetry.topAppsMemory, 0)
        XCTAssertTrue(["Comfortable", "Moderate", "High"].contains(telemetry.memoryPressureLabel))
        telemetry.shutdown()
    }
}
