import XCTest
@testable import PureMac

final class NinjaPortsTests: XCTestCase {
    // MARK: Parsing

    private let fixture = """
    p542
    crapportd
    f8
    tIPv4
    PTCP
    n*:53016
    TST=LISTEN
    TQR=0
    f9
    tIPv6
    PTCP
    n*:53016
    TST=LISTEN
    f13
    tIPv4
    PUDP
    n*:*
    p606
    cControl Center
    f5
    tIPv4
    PTCP
    n127.0.0.1:7000
    TST=LISTEN
    f6
    tIPv4
    PTCP
    n127.0.0.1:7000
    TST=LISTEN
    f7
    tIPv6
    PUDP
    n[::1]:5353
    f8
    tIPv4
    PTCP
    n127.0.0.1:9000
    TST=ESTABLISHED
    p700
    cnode
    f10
    tIPv6
    PTCP
    n*:5175
    TST=LISTEN
    p800
    cChrome Helper
    f11
    tIPv4
    PUDP
    n192.168.0.2:62188->172.66.0.243:443
    f12
    tIPv4
    PUDP
    n192.168.0.2:5354
    """

    func testParserExtractsListeningTCPAndBoundUDPEndpoints() {
        let bindings = NinjaPortsParser.parse(fixture)
        XCTAssertEqual(bindings.map(\.port), [5175, 5353, 5354, 7000, 53016, 53016])

        let node = bindings[0]
        XCTAssertEqual(node.processName, "node")
        XCTAssertEqual(node.transport, .tcp)
        XCTAssertEqual(node.address, "*")
        XCTAssertEqual(node.family, "IPv6")
        XCTAssertEqual(node.pid, 700)

        // IPv6 bracket notation is stripped to the plain address.
        XCTAssertEqual(bindings[1].address, "::1")
        XCTAssertEqual(bindings[1].family, "IPv6")
        XCTAssertEqual(bindings[1].transport, .udp)
        XCTAssertEqual(bindings[1].processName, "Control Center")

        // Connected UDP sockets are outbound clients, not open ports.
        XCTAssertFalse(bindings.contains { $0.address == "192.168.0.2" && $0.port == 62188 })
        XCTAssertTrue(bindings.contains { $0.port == 5354 && $0.processName == "Chrome Helper" && $0.transport == .udp })

        // Duplicate descriptors of the same bound endpoint collapse to one row.
        let port7000 = bindings.filter { $0.port == 7000 }
        XCTAssertEqual(port7000.count, 1)
        XCTAssertEqual(port7000[0].address, "127.0.0.1")

        // Non-listening TCP sockets are ignored, as are unbound UDP sockets.
        XCTAssertFalse(bindings.contains { $0.port == 9000 })
        XCTAssertFalse(bindings.contains { $0.port == 0 })
    }

    func testParseEndpointHandlesWildcardsAndRejectsInvalid() {
        let tcp = NinjaPortsParser.parseEndpoint("*:8080")
        XCTAssertEqual(tcp?.address, "*")
        XCTAssertEqual(tcp?.port, 8080)

        let loopback6 = NinjaPortsParser.parseEndpoint("[::1]:3000")
        XCTAssertEqual(loopback6?.address, "::1")
        XCTAssertEqual(loopback6?.port, 3000)

        XCTAssertNil(NinjaPortsParser.parseEndpoint("*:*"))
        XCTAssertNil(NinjaPortsParser.parseEndpoint("127.0.0.1:80->1.1.1.1:443"))
        XCTAssertNil(NinjaPortsParser.parseEndpoint(""))
        XCTAssertNil(NinjaPortsParser.parseEndpoint("nocolon"))
        XCTAssertNil(NinjaPortsParser.parseEndpoint("*:70000"))
    }

    func testParserHandlesEmptyAndMalformedOutput() {
        XCTAssertTrue(NinjaPortsParser.parse("").isEmpty)
        XCTAssertTrue(NinjaPortsParser.parse("garbage\nf1\nn*:80\n").isEmpty)
    }

    func testParserFallsBackToPIDWhenCommandIsMissing() {
        let output = """
        p4242
        f3
        tIPv4
        PTCP
        n127.0.0.1:1234
        TST=LISTEN
        """
        let bindings = NinjaPortsParser.parse(output)
        XCTAssertEqual(bindings.count, 1)
        XCTAssertEqual(bindings[0].processName, "PID 4242")
    }

    func testLiveScanReturnsValidPortRange() {
        let bindings = NinjaPortsScanner.scan()
        for binding in bindings {
            XCTAssertGreaterThan(binding.port, 0)
            XCTAssertLessThanOrEqual(binding.port, 65535)
            XCTAssertFalse(binding.processName.isEmpty)
            XCTAssertFalse(binding.address.isEmpty)
        }
    }

    // MARK: Preferences

    @MainActor
    func testTrayCardsDefaultToVisibleAndPersistToggles() {
        let suite = "NinjaPortsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let preferences = NinjaTrayCardPreferences(defaults: defaults)
        XCTAssertEqual(preferences.visible, Set(NinjaTrayCard.allCases))
        XCTAssertTrue(preferences.isVisible(.ports))
        XCTAssertTrue(preferences.isVisible(.storage))

        preferences.setVisible(.ports, false)
        preferences.setVisible(.battery, false)
        XCTAssertFalse(preferences.isVisible(.ports))
        XCTAssertFalse(preferences.isVisible(.battery))
        XCTAssertTrue(preferences.isVisible(.memory))
        XCTAssertTrue(NinjaTrayCard.isVisible(.memory, defaults: defaults))
        XCTAssertFalse(NinjaTrayCard.isVisible(.ports, defaults: defaults))

        // A fresh instance (e.g. the tray panel opening later) reads the same choice.
        let reloaded = NinjaTrayCardPreferences(defaults: defaults)
        XCTAssertFalse(reloaded.isVisible(.ports))
        XCTAssertFalse(reloaded.isVisible(.battery))
        XCTAssertEqual(reloaded.visible.count, NinjaTrayCard.allCases.count - 2)

        preferences.resetAll()
        XCTAssertEqual(preferences.visible, Set(NinjaTrayCard.allCases))
        XCTAssertNil(defaults.object(forKey: NinjaTrayCard.ports.defaultsKey))
    }

    @MainActor
    func testAllTrayCardsCanBeHiddenAndReloaded() {
        let suite = "NinjaPortsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let preferences = NinjaTrayCardPreferences(defaults: defaults)
        for card in NinjaTrayCard.allCases {
            preferences.setVisible(card, false)
        }
        XCTAssertTrue(preferences.visible.isEmpty)

        // Simulate an external UserDefaults change (Settings → Show All Cards).
        defaults.removeObject(forKey: NinjaTrayCard.storage.defaultsKey)
        preferences.reload()
        XCTAssertEqual(preferences.visible, [.storage])
    }
}
