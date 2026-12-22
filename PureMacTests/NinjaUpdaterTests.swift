import XCTest
@testable import PureMac

@MainActor
final class NinjaUpdaterTests: XCTestCase {
    private func makeDefaults() -> (UserDefaults, String) {
        let suite = "NinjaUpdaterTests-\(UUID().uuidString)"
        return (UserDefaults(suiteName: suite)!, suite)
    }

    private nonisolated static func response(_ url: URL?, status: Int = 200) -> HTTPURLResponse {
        HTTPURLResponse(url: url ?? URL(string: "https://example.com")!,
                        statusCode: status, httpVersion: nil, headerFields: nil)!
    }

    private func feed(version: String, notes: String = "Test notes") -> Data {
        Data("""
        {
          "version": "\(version)",
          "build": 999,
          "minimumSystemVersion": "13.0",
          "publishedAt": "2026-12-15T21:00:00Z",
          "downloadURL": "https://example.com/MacNinja.zip",
          "sha256": "\(String(repeating: "a", count: 64))",
          "notes": "\(notes)"
        }
        """.utf8)
    }

    func testNewerFeedOffersUpdateAndSkipSuppressesThatVersion() async {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let data = feed(version: "99.0.0")
        let updater = NinjaUpdater(defaults: defaults) { request in
            (data, Self.response(request.url))
        } downloadData: { url in
            (Data(), Self.response(url))
        }

        await updater.check()
        guard case .available(let release) = updater.state else {
            return XCTFail("Expected an available update, got \(updater.state)")
        }
        XCTAssertEqual(release.displayVersion, "99.0.0")
        XCTAssertEqual(release.notes, "Test notes")
        XCTAssertNotNil(updater.lastChecked)

        updater.skipAvailableVersion()
        guard case .upToDate = updater.state else {
            return XCTFail("Expected skipped version to be treated as current")
        }
    }

    func testOlderOrEqualFeedReportsUpToDate() async {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let data = feed(version: "0.0.1")
        let updater = NinjaUpdater(defaults: defaults) { request in
            (data, Self.response(request.url))
        } downloadData: { url in
            (Data(), Self.response(url))
        }

        await updater.check()
        guard case .upToDate = updater.state else {
            return XCTFail("Expected up to date, got \(updater.state)")
        }
    }

    func testServerErrorIsReported() async {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let updater = NinjaUpdater(defaults: defaults) { request in
            (Data(), Self.response(request.url, status: 503))
        } downloadData: { url in
            (Data(), Self.response(url))
        }

        await updater.check()
        guard case .failed = updater.state else {
            return XCTFail("Expected a failure, got \(updater.state)")
        }
    }

    func testSilentCheckFailureDoesNotReplaceState() async {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let updater = NinjaUpdater(defaults: defaults) { _ in
            throw URLError(.notConnectedToInternet)
        } downloadData: { url in
            (Data(), Self.response(url))
        }

        await updater.check(silent: true)
        guard case .idle = updater.state else {
            return XCTFail("A silent failure should leave the state idle, got \(updater.state)")
        }
    }

    func testInstallerScriptRefreshesDockIconBeforeReopeningApp() throws {
        let script = NinjaUpdater.installerScript
        XCTAssertTrue(script.contains("/usr/bin/xattr -dr com.apple.quarantine"))
        XCTAssertTrue(script.contains("/usr/bin/touch \"$TARGET\""))
        XCTAssertTrue(script.contains("lsregister"))
        let dock = try XCTUnwrap(script.range(of: "/usr/bin/killall Dock"))
        let open = try XCTUnwrap(script.range(of: "/usr/bin/open \"$TARGET\""))
        XCTAssertLessThan(dock.lowerBound, open.lowerBound)
    }

    func testAppcastDecodesISO8601DateAndDisplayVersion() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let release = try decoder.decode(NinjaAppcast.self, from: feed(version: "v3.5.0"))
        XCTAssertEqual(release.displayVersion, "3.5.0")
        XCTAssertEqual(release.build, 999)
        XCTAssertNotNil(release.publishedAt)
    }
}
