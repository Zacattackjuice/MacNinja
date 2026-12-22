import XCTest
import PureFenceCore
@testable import PureMac

@MainActor
final class WebConnectionsStoreTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suite = "WebConnectionsStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func makeDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("WebConnectionsStoreTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: Rules

    func testAddRuleValidatesAndPersistsIntoActiveProfile() {
        let dir = makeDirectory()
        let store = WebConnectionsStore(supportDirectory: dir, defaults: makeDefaults())
        defer { try? FileManager.default.removeItem(at: dir) }

        XCTAssertNil(store.lastError)
        XCTAssertEqual(store.activeProfileName, "default")
        XCTAssertTrue(store.rules.isEmpty)

        XCTAssertNotNil(store.addRule(action: .deny, scope: .domain, target: "", port: "", direction: .outgoing, profile: "default", notes: ""))
        XCTAssertNotNil(store.addRule(action: .deny, scope: .ip, target: "999.1.1.1", port: "", direction: .outgoing, profile: "default", notes: ""))
        XCTAssertNotNil(store.addRule(action: .deny, scope: .domain, target: "example.com", port: "99999", direction: .outgoing, profile: "default", notes: ""))
        XCTAssertNotNil(store.addRule(action: .deny, scope: .port, target: "", port: "0", direction: .outgoing, profile: "default", notes: ""))
        XCTAssertTrue(store.rules.isEmpty)

        XCTAssertNil(store.addRule(action: .deny, scope: .domain, target: "Ads.Example.com", port: "", direction: .outgoing, profile: "default", notes: "  noisy  "))
        XCTAssertNil(store.addRule(action: .deny, scope: .ip, target: "203.0.113.10", port: "443", direction: .any, profile: "default", notes: ""))
        XCTAssertEqual(store.rules.count, 2)

        let domain = store.rules.first { $0.scope == .domain }
        XCTAssertEqual(domain?.remoteHost, "ads.example.com")
        XCTAssertEqual(domain?.notes, "noisy")
        XCTAssertEqual(domain?.action, .deny)
        XCTAssertEqual(domain?.enabled, true)
        XCTAssertEqual(domain?.profile, "default")

        let ip = store.rules.first { $0.scope == .ip }
        XCTAssertEqual(ip?.remoteIP, "203.0.113.10")
        XCTAssertEqual(ip?.remotePort, 443)
        XCTAssertEqual(ip?.direction, .any)

        // A second store on the same database sees the persisted rules.
        let reopened = WebConnectionsStore(supportDirectory: dir, defaults: makeDefaults())
        XCTAssertEqual(reopened.rules.count, 2)
    }

    func testSetRuleEnabledAndDeleteUpdateDerivedCounts() {
        let dir = makeDirectory()
        let store = WebConnectionsStore(supportDirectory: dir, defaults: makeDefaults())
        defer { try? FileManager.default.removeItem(at: dir) }

        XCTAssertNil(store.addRule(action: .deny, scope: .domain, target: "ads.example.com", port: "", direction: .outgoing, profile: "default", notes: ""))
        XCTAssertNil(store.addRule(action: .allow, scope: .domain, target: "safe.example.com", port: "", direction: .outgoing, profile: "default", notes: ""))
        XCTAssertEqual(store.totalRuleCount, 2)
        XCTAssertEqual(store.enabledRuleCount, 2)
        XCTAssertEqual(store.enforceableRuleCount, 1)
        XCTAssertEqual(store.monitoringOnlyRuleCount, 0)

        let denyRule = store.rules.first { $0.action == .deny }!
        store.setRuleEnabled(denyRule, enabled: false)
        XCTAssertEqual(store.enabledRuleCount, 1)
        XCTAssertEqual(store.enforceableRuleCount, 0)

        let disabled = store.rules.first { $0.id == denyRule.id }!
        XCTAssertFalse(disabled.enabled)
        store.deleteRule(disabled)
        XCTAssertEqual(store.totalRuleCount, 1)
    }

    func testAddConnectionRuleBuildsIPRuleForNumericEndpoint() {
        let dir = makeDirectory()
        let store = WebConnectionsStore(supportDirectory: dir, defaults: makeDefaults())
        defer { try? FileManager.default.removeItem(at: dir) }

        let connection = Connection(
            pid: 42,
            processName: "Safari",
            processPath: "/Applications/Safari.app/Contents/MacOS/Safari",
            localPort: 55000,
            remoteHost: "203.0.113.10",
            remoteIP: "203.0.113.10",
            remotePort: 443,
            direction: .outgoing,
            status: .established,
            protocolName: "tcp"
        )
        XCTAssertNil(store.addConnectionRule(for: connection, action: .deny))
        XCTAssertEqual(store.rules.count, 1)
        let rule = store.rules[0]
        XCTAssertEqual(rule.scope, .ip)
        XCTAssertEqual(rule.remoteIP, "203.0.113.10")
        XCTAssertEqual(rule.action, .deny)
        XCTAssertEqual(rule.direction, .outgoing)
        XCTAssertEqual(rule.profile, "default")
        XCTAssertEqual(rule.notes, "Safari")
    }

    func testSwitchingProfileScopesRulesAndRejectsNonDefaultEnforcement() {
        let dir = makeDirectory()
        let defaults = makeDefaults()
        let store = WebConnectionsStore(supportDirectory: dir, defaults: defaults)
        defer { try? FileManager.default.removeItem(at: dir) }

        XCTAssertNil(store.addRule(action: .deny, scope: .domain, target: "ads.example.com", port: "", direction: .outgoing, profile: "default", notes: ""))
        store.setActiveProfile("home")
        XCTAssertEqual(store.activeProfileName, "home")
        XCTAssertTrue(store.rules.isEmpty)
        XCTAssertNil(store.addRule(action: .deny, scope: .domain, target: "home.example.com", port: "", direction: .outgoing, profile: "home", notes: ""))
        XCTAssertEqual(store.rules.count, 1)
        // Default profile deny rule is still enforceable host-wide; home rules are not.
        XCTAssertEqual(store.enforceableRuleCount, 1)
        XCTAssertEqual(store.defaultProfileRules.count, 1)

        store.setActiveProfile("default")
        XCTAssertEqual(store.rules.count, 1)
    }

    // MARK: Enforcement state machine

    func testApplyProtectionPersistsStateAndFlagsLaterChanges() async {
        let dir = makeDirectory()
        let defaults = makeDefaults()
        let enforcer = WebConnectionsEnforcer(supportDirectory: dir, runner: { _, _ in
            "MACNINJA_HOSTS_OK\nMACNINJA_PF_OK\n"
        })
        let store = WebConnectionsStore(supportDirectory: dir, defaults: defaults, enforcer: enforcer)
        defer { try? FileManager.default.removeItem(at: dir) }

        // Seed a cached domain for an enabled blocklist so the opt-in toggle
        // actually changes the rendered hosts section.
        let list = try! XCTUnwrap(store.blocklists.first(where: \.enabled))
        let cacheDir = dir.appendingPathComponent("BlocklistCache", isDirectory: true)
        try! FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let cacheFile = cacheDir.appendingPathComponent(list.id.uuidString.lowercased()).appendingPathExtension("txt")
        try! "tracked.example\n".write(to: cacheFile, atomically: true, encoding: .utf8)
        store.setBlocklistEnabled(list, enabled: true)
        XCTAssertEqual(store.blocklistDomainCount, 1)

        XCTAssertFalse(store.enforced)
        XCTAssertFalse(store.needsApply)
        XCTAssertNil(store.addRule(action: .deny, scope: .domain, target: "ads.example.com", port: "", direction: .outgoing, profile: "default", notes: ""))
        XCTAssertNil(store.addRule(action: .deny, scope: .ip, target: "203.0.113.10", port: "", direction: .outgoing, profile: "default", notes: ""))
        XCTAssertFalse(store.needsApply, "Changes before enforcement is enabled should not flag needsApply")

        await store.applyProtection()
        XCTAssertTrue(store.enforced)
        XCTAssertTrue(store.pfActive)
        XCTAssertFalse(store.needsApply)
        XCTAssertNil(store.lastError)
        XCTAssertNotNil(store.lastAppliedAt)
        XCTAssertNotNil(store.statusMessage)
        XCTAssertTrue(defaults.bool(forKey: "ninja.webConnections.enforced"))
        XCTAssertTrue(defaults.bool(forKey: "ninja.webConnections.pfActive"))
        XCTAssertNotNil(defaults.string(forKey: "ninja.webConnections.appliedFingerprint"))

        // Adding a rule after enforcement requires an explicit re-apply.
        XCTAssertNil(store.addRule(action: .deny, scope: .domain, target: "new.example.com", port: "", direction: .outgoing, profile: "default", notes: ""))
        XCTAssertTrue(store.needsApply)

        await store.applyProtection()
        XCTAssertFalse(store.needsApply)

        // Toggling blocklist inclusion changes what would be applied.
        store.applyBlocklists = true
        XCTAssertTrue(store.needsApply)
        XCTAssertTrue(defaults.bool(forKey: "ninja.webConnections.applyBlocklists"))
        store.applyBlocklists = false
        XCTAssertFalse(store.needsApply)
    }

    func testPartialApplyReportsPFProblemWithoutDroppingHostsState() async {
        let dir = makeDirectory()
        let defaults = makeDefaults()
        let enforcer = WebConnectionsEnforcer(supportDirectory: dir, runner: { _, _ in
            "MACNINJA_HOSTS_OK\nMACNINJA_PF_FAILED pfctl -E failed: Operation not permitted\n"
        })
        let store = WebConnectionsStore(supportDirectory: dir, defaults: defaults, enforcer: enforcer)
        defer { try? FileManager.default.removeItem(at: dir) }

        await store.applyProtection()
        XCTAssertTrue(store.enforced)
        XCTAssertFalse(store.pfActive)
        XCTAssertFalse(store.needsApply)
        XCTAssertEqual(store.lastError, "pf: pfctl -E failed: Operation not permitted")
        XCTAssertNotNil(store.statusMessage)
    }

    func testHostsFailureLeavesStateUntouched() async {
        let dir = makeDirectory()
        let defaults = makeDefaults()
        let enforcer = WebConnectionsEnforcer(supportDirectory: dir, runner: { _, _ in
            "MACNINJA_HOSTS_FAILED Permission denied\n"
        })
        let store = WebConnectionsStore(supportDirectory: dir, defaults: defaults, enforcer: enforcer)
        defer { try? FileManager.default.removeItem(at: dir) }

        await store.applyProtection()
        XCTAssertFalse(store.enforced)
        XCTAssertFalse(store.pfActive)
        XCTAssertEqual(store.lastError, "Permission denied")
        XCTAssertFalse(defaults.bool(forKey: "ninja.webConnections.enforced"))
    }

    func testAdministratorCancellationIsReportedWithoutChangingState() async {
        let dir = makeDirectory()
        let defaults = makeDefaults()
        let enforcer = WebConnectionsEnforcer(supportDirectory: dir, runner: { _, _ in
            throw WebEnforcementError.scriptFailed("execution error: User canceled. (-128)")
        })
        let store = WebConnectionsStore(supportDirectory: dir, defaults: defaults, enforcer: enforcer)
        defer { try? FileManager.default.removeItem(at: dir) }

        await store.applyProtection()
        XCTAssertFalse(store.enforced)
        XCTAssertNil(store.lastError)
        XCTAssertNotNil(store.statusMessage)
        XCTAssertTrue(store.statusMessage?.contains("cancelled") == true)
    }

    func testDisableProtectionClearsStateAndReportsPFProblem() async {
        let dir = makeDirectory()
        let defaults = makeDefaults()
        final class Output { var value = "MACNINJA_HOSTS_OK\nMACNINJA_PF_OK\n" }
        let output = Output()
        let enforcer = WebConnectionsEnforcer(supportDirectory: dir, runner: { _, _ in output.value })
        let store = WebConnectionsStore(supportDirectory: dir, defaults: defaults, enforcer: enforcer)
        defer { try? FileManager.default.removeItem(at: dir) }

        await store.applyProtection()
        XCTAssertTrue(store.enforced)
        XCTAssertTrue(store.pfActive)

        // Complete disable clears everything.
        output.value = "MACNINJA_DISABLE_HOSTS_OK\nMACNINJA_DISABLE_PF_OK\n"
        await store.disableProtection()
        XCTAssertFalse(store.enforced)
        XCTAssertFalse(store.pfActive)
        XCTAssertFalse(store.needsApply)
        XCTAssertFalse(defaults.bool(forKey: "ninja.webConnections.enforced"))
        XCTAssertNil(store.lastError)
        XCTAssertNotNil(store.statusMessage)

        // Re-apply then simulate a pf token that could not be released.
        output.value = "MACNINJA_HOSTS_OK\nMACNINJA_PF_OK\n"
        await store.applyProtection()
        XCTAssertTrue(store.enforced)
        output.value = "MACNINJA_DISABLE_HOSTS_OK\nMACNINJA_DISABLE_PF_FAILED\n"
        await store.disableProtection()
        XCTAssertFalse(store.enforced)
        XCTAssertFalse(store.pfActive)
        XCTAssertFalse(store.needsApply)
        XCTAssertNotNil(store.lastError)
        XCTAssertNotNil(store.statusMessage)
    }

    func testDisableHostsFailureKeepsEnforcementFlags() async {
        let dir = makeDirectory()
        let defaults = makeDefaults()
        final class Output { var value = "MACNINJA_HOSTS_OK\nMACNINJA_PF_OK\n" }
        let output = Output()
        let enforcer = WebConnectionsEnforcer(supportDirectory: dir, runner: { _, _ in output.value })
        let store = WebConnectionsStore(supportDirectory: dir, defaults: defaults, enforcer: enforcer)
        defer { try? FileManager.default.removeItem(at: dir) }

        await store.applyProtection()
        XCTAssertTrue(store.enforced)
        output.value = "MACNINJA_DISABLE_HOSTS_FAILED copy\n"
        await store.disableProtection()
        XCTAssertTrue(store.enforced)
        XCTAssertNotNil(store.lastError)
    }

    // MARK: Blocklist cache

    func testCachedBlocklistDomainsLoadOnlyForEnabledLists() throws {
        let dir = makeDirectory()
        let defaults = makeDefaults()
        defer { try? FileManager.default.removeItem(at: dir) }

        let first = WebConnectionsStore(supportDirectory: dir, defaults: defaults)
        let lists = first.blocklists
        XCTAssertFalse(lists.isEmpty)
        let enabled = try XCTUnwrap(lists.first(where: \.enabled))
        // Keep only one list enabled so the expected cached-domain count is exact.
        for list in lists where list.id != enabled.id && list.enabled {
            first.setBlocklistEnabled(list, enabled: false)
        }
        let cacheDir = dir.appendingPathComponent("BlocklistCache", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let cacheFile = cacheDir.appendingPathComponent(enabled.id.uuidString.lowercased()).appendingPathExtension("txt")
        try "ads.example\ntracker.example\n".write(to: cacheFile, atomically: true, encoding: .utf8)

        let reloaded = WebConnectionsStore(supportDirectory: dir, defaults: defaults)
        XCTAssertTrue(reloaded.cacheReady)
        XCTAssertEqual(reloaded.enabledBlocklistCount, 1)
        XCTAssertEqual(reloaded.blocklistDomainCount, 2)

        // Disabling the list drops its cached domains from the merged set;
        // re-enabling restores them from the last-known-good cache.
        let currentList = try XCTUnwrap(reloaded.blocklists.first(where: { $0.id == enabled.id }))
        reloaded.setBlocklistEnabled(currentList, enabled: false)
        XCTAssertEqual(reloaded.enabledBlocklistCount, 0)
        XCTAssertEqual(reloaded.blocklistDomainCount, 0)
        reloaded.setBlocklistEnabled(try XCTUnwrap(reloaded.blocklists.first(where: { $0.id == enabled.id })), enabled: true)
        XCTAssertEqual(reloaded.blocklistDomainCount, 2)
    }

    /// Opt-in network test: downloads one real PureFence blocklist through the
    /// upstream `BlocklistManager` and verifies the store reloads its cache.
    func testLiveBlocklistRefreshCachesDomains() async throws {
        guard ProcessInfo.processInfo.environment["RUN_LIVE_BLOCKLIST_REFRESH"] == "1" else {
            throw XCTSkip("Set RUN_LIVE_BLOCKLIST_REFRESH=1 to run the live blocklist refresh.")
        }
        let dir = makeDirectory()
        let defaults = makeDefaults()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = WebConnectionsStore(supportDirectory: dir, defaults: defaults)

        // Keep only one small, fast list enabled so the live run is quick.
        let target = try XCTUnwrap(store.blocklists.first(where: { $0.name.contains("Peter Lowe") }))
        store.setBlocklistEnabled(target, enabled: true)
        for list in store.blocklists where list.id != target.id && list.enabled {
            store.setBlocklistEnabled(list, enabled: false)
        }
        XCTAssertEqual(store.enabledBlocklistCount, 1)
        XCTAssertEqual(store.blocklistDomainCount, 0)

        await store.refreshBlocklists()
        XCTAssertFalse(store.isRefreshingBlocklists)
        XCTAssertNil(store.lastError)
        XCTAssertGreaterThan(store.blocklistDomainCount, 100)
        XCTAssertTrue(store.blocklistMessage?.contains("refreshed") == true, store.blocklistMessage ?? "")
        let cacheDir = dir.appendingPathComponent("BlocklistCache", isDirectory: true)
        let cacheFile = cacheDir.appendingPathComponent(target.id.uuidString.lowercased()).appendingPathExtension("txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: cacheFile.path))

        // A fresh store picks up the cached domains without hitting the network.
        let reopened = WebConnectionsStore(supportDirectory: dir, defaults: defaults)
        XCTAssertEqual(reopened.blocklistDomainCount, store.blocklistDomainCount)
    }
}
