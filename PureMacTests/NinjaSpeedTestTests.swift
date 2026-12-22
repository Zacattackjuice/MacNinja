import XCTest
@testable import PureMac

@MainActor
final class NinjaSpeedTestTests: XCTestCase {
    // MARK: Conversions

    func testMbpsConversion() {
        // 12.5 MB in 1 second = 100 Mbps.
        XCTAssertEqual(NinjaSpeedTestFormat.mbps(bytes: 12_500_000, duration: 1), 100, accuracy: 0.0001)
        XCTAssertEqual(NinjaSpeedTestFormat.mbps(bytes: 1_000_000, duration: 2), 4, accuracy: 0.0001)
        XCTAssertEqual(NinjaSpeedTestFormat.mbps(bytes: 0, duration: 1), 0)
        XCTAssertEqual(NinjaSpeedTestFormat.mbps(bytes: 1000, duration: 0), 0)
        XCTAssertEqual(NinjaSpeedTestFormat.mbps(bytes: 1000, duration: -1), 0)
    }

    func testMbpsFormatting() {
        XCTAssertEqual(NinjaSpeedTestFormat.mbps(nil), "—")
        XCTAssertEqual(NinjaSpeedTestFormat.mbps(0), "—")
        XCTAssertEqual(NinjaSpeedTestFormat.mbps(0.42), "0.42")
        XCTAssertEqual(NinjaSpeedTestFormat.mbps(0.425), "0.42")
        XCTAssertEqual(NinjaSpeedTestFormat.mbps(9.876), "9.88")
        XCTAssertEqual(NinjaSpeedTestFormat.mbps(42.34), "42.3")
        XCTAssertEqual(NinjaSpeedTestFormat.mbps(315.6), "316")
        XCTAssertEqual(NinjaSpeedTestFormat.mbps(.nan), "—")
        XCTAssertEqual(NinjaSpeedTestFormat.mbps(.infinity), "—")
    }

    func testLatencyFormatting() {
        XCTAssertEqual(NinjaSpeedTestFormat.latency(nil), "—")
        XCTAssertEqual(NinjaSpeedTestFormat.latency(0), "0.0")
        XCTAssertEqual(NinjaSpeedTestFormat.latency(0.46), "0.5")
        XCTAssertEqual(NinjaSpeedTestFormat.latency(9.94), "9.9")
        XCTAssertEqual(NinjaSpeedTestFormat.latency(24.6), "25")
        XCTAssertEqual(NinjaSpeedTestFormat.latency(-1), "—")
        XCTAssertEqual(NinjaSpeedTestFormat.latency(.nan), "—")
    }

    func testGaugeFractionIsClampedAndMonotonic() {
        XCTAssertEqual(NinjaSpeedTestFormat.gaugeFraction(mbps: nil), 0)
        XCTAssertEqual(NinjaSpeedTestFormat.gaugeFraction(mbps: 0), 0)
        XCTAssertEqual(NinjaSpeedTestFormat.gaugeFraction(mbps: -5), 0)
        XCTAssertEqual(NinjaSpeedTestFormat.gaugeFraction(mbps: 1_000_000), 1)
        let low = NinjaSpeedTestFormat.gaugeFraction(mbps: 5)
        let mid = NinjaSpeedTestFormat.gaugeFraction(mbps: 100)
        let high = NinjaSpeedTestFormat.gaugeFraction(mbps: 800)
        XCTAssertGreaterThan(low, 0)
        XCTAssertGreaterThan(mid, low)
        XCTAssertGreaterThan(high, mid)
        XCTAssertLessThan(high, 1)
    }

    func testMedianHandlesOddEvenAndInvalidValues() {
        XCTAssertNil(NinjaSpeedTestFormat.median([]))
        XCTAssertNil(NinjaSpeedTestFormat.median([.nan, .infinity]))
        XCTAssertEqual(NinjaSpeedTestFormat.median([5]), 5)
        XCTAssertEqual(NinjaSpeedTestFormat.median([3, 1, 2]), 2)
        XCTAssertEqual(NinjaSpeedTestFormat.median([4, 1, 3, 2]), 2.5)
        XCTAssertEqual(NinjaSpeedTestFormat.median([.nan, 10, 2, 6]), 6)
    }

    // MARK: Service state

    func testServiceStartsIdleAndReportsNotRunning() {
        let service = NinjaSpeedTestService()
        XCTAssertEqual(service.phase, .idle)
        XCTAssertFalse(service.isRunning)
        XCTAssertNil(service.latencyMs)
        XCTAssertNil(service.downloadMbps)
        XCTAssertNil(service.uploadMbps)
        XCTAssertNil(service.errorMessage)
        // stop() while idle is a harmless no-op.
        service.stop()
        XCTAssertEqual(service.phase, .idle)
    }

    func testPhaseRunningSemantics() {
        XCTAssertFalse(NinjaSpeedTestPhase.idle.isRunning)
        XCTAssertFalse(NinjaSpeedTestPhase.finished.isRunning)
        XCTAssertFalse(NinjaSpeedTestPhase.failed.isRunning)
        XCTAssertTrue(NinjaSpeedTestPhase.latency.isRunning)
        XCTAssertTrue(NinjaSpeedTestPhase.download.isRunning)
        XCTAssertTrue(NinjaSpeedTestPhase.upload.isRunning)
    }

    func testErrorDescriptions() {
        XCTAssertNotNil(NinjaSpeedTestError.cancelled.errorDescription)
        XCTAssertEqual(NinjaSpeedTestError.http(503).errorDescription?.contains("503"), true)
        XCTAssertNotNil(NinjaSpeedTestError.unavailable.errorDescription)
    }

    // MARK: Live test (opt-in)

    /// Hits the real Cloudflare endpoint; disabled by default in CI via the
    /// absence of `RUN_LIVE_SPEEDTEST=1`.
    func testLiveSpeedTestCompletes() async throws {
        guard ProcessInfo.processInfo.environment["RUN_LIVE_SPEEDTEST"] == "1" else {
            throw XCTSkip("Set RUN_LIVE_SPEEDTEST=1 to run the live Cloudflare speed test.")
        }
        let service = NinjaSpeedTestService()
        service.start()
        XCTAssertTrue(service.isRunning)
        let deadline = Date().addingTimeInterval(60)
        while service.isRunning, Date() < deadline {
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        XCTAssertEqual(service.phase, .finished, service.errorMessage ?? "")
        XCTAssertNotNil(service.latencyMs)
        XCTAssertGreaterThan(service.downloadMbps ?? 0, 0)
        XCTAssertGreaterThan(service.uploadMbps ?? 0, 0)
    }
}
