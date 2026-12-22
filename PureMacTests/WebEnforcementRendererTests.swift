import XCTest
import PureFenceCore
@testable import PureMac

final class WebEnforcementRendererTests: XCTestCase {
    private func rule(
        host: String? = nil,
        ip: String? = nil,
        port: Int? = nil,
        action: RuleAction = .deny,
        direction: RuleDirection = .outgoing,
        scope: RuleScope = .domain,
        profile: String = "default",
        enabled: Bool = true,
        expiresAt: Date? = nil,
        processName: String? = nil
    ) -> Rule {
        Rule(
            processName: processName,
            remoteHost: host,
            remoteIP: ip,
            remotePort: port,
            direction: direction,
            action: action,
            scope: scope,
            priority: 100,
            profile: profile,
            enabled: enabled,
            expiresAt: expiresAt
        )
    }

    // MARK: Eligibility

    func testHostsDomainNormalisesWildcardsAndRejectsInvalid() {
        XCTAssertEqual(WebEnforcementRenderer.hostsDomain(forHostPattern: "Ads.Example.com"), "ads.example.com")
        XCTAssertEqual(WebEnforcementRenderer.hostsDomain(forHostPattern: "*.tracker.example"), "tracker.example")
        XCTAssertEqual(WebEnforcementRenderer.hostsDomain(forHostPattern: ".cookie.example"), "cookie.example")
        XCTAssertNil(WebEnforcementRenderer.hostsDomain(forHostPattern: "203.0.113.10"))
        XCTAssertNil(WebEnforcementRenderer.hostsDomain(forHostPattern: "203.0.113.0/24"))
        XCTAssertNil(WebEnforcementRenderer.hostsDomain(forHostPattern: "-bad.example"))
        XCTAssertNil(WebEnforcementRenderer.hostsDomain(forHostPattern: "bad..example"))
        XCTAssertNil(WebEnforcementRenderer.hostsDomain(forHostPattern: "http://example.com"))
        XCTAssertNil(WebEnforcementRenderer.hostsDomain(forHostPattern: ""))
        XCTAssertNil(WebEnforcementRenderer.hostsDomain(forHostPattern: String(repeating: "a", count: 64) + ".com"))
    }

    func testHostsDomainsOnlyIncludesEnabledDefaultDenyDomainRules() {
        let now = Date()
        let rules = [
            rule(host: "ads.example.com"),                                  // enforced
            rule(host: "*.tracker.example"),                                // wildcard collapses
            rule(host: "ADs.example.com"),                                  // duplicate after lowercase
            rule(host: "disabled.example.com", enabled: false),             // disabled
            rule(host: "allowed.example.com", action: .allow),              // allow
            rule(host: "ask.example.com", action: .ask),                    // ask
            rule(host: "work.example.com", profile: "home"),                // non-default profile
            rule(host: "expired.example.com", expiresAt: now.addingTimeInterval(-60)),
            rule(host: "app.example.com", processName: "Safari"),           // process scoped
            rule(host: "port.example.com", port: 443),                      // port-qualified domain
            rule(host: "ip.example.com", ip: "203.0.113.10"),               // also has IP → pf handles IP
            rule(ip: "198.51.100.0/24", scope: .ip),                        // pf only
            rule(port: 8080, scope: .port),                                 // pf only
            rule(host: "future.example.com", expiresAt: now.addingTimeInterval(3600)) // enforced
        ]
        // scope .domain: the host pattern is host-blocked; the IP field is not
        // pf-eligible because upstream PFManager only accepts ip/port/any scopes.
        let domains = WebEnforcementRenderer.hostsDomains(rules: rules, now: now)
        XCTAssertEqual(domains, ["ads.example.com", "future.example.com", "ip.example.com", "tracker.example"])
    }

    func testEnforceableAndMonitoringOnlyCounts() {
        let rules = [
            rule(host: "ads.example.com"),                       // enforceable (hosts)
            rule(ip: "198.51.100.10", scope: .ip),               // enforceable (pf)
            rule(host: "scoped.example.com", processName: "Mail"), // monitoring only
            rule(host: "ported.example.com", port: 443),         // monitoring only
            rule(host: "home.example.com", profile: "home"),     // monitoring only
            rule(host: "allowed.example.com", action: .allow),   // monitoring/allow, no reason
            rule(host: "off.example.com", enabled: false)        // disabled
        ]
        // hosts domains: ads.example.com, ported? no (port), home? non-default,
        // allowed? not deny. pf: 198.51.100.10.
        XCTAssertEqual(WebEnforcementRenderer.enforceableRuleCount(rules), 2)
        XCTAssertNotNil(WebEnforcementRenderer.monitoringOnlyReason(for: rules[2]))
        XCTAssertNotNil(WebEnforcementRenderer.monitoringOnlyReason(for: rules[3]))
        XCTAssertNotNil(WebEnforcementRenderer.monitoringOnlyReason(for: rules[4]))
        XCTAssertNil(WebEnforcementRenderer.monitoringOnlyReason(for: rules[0]))
        XCTAssertNil(WebEnforcementRenderer.monitoringOnlyReason(for: rules[1]))
        XCTAssertNil(WebEnforcementRenderer.monitoringOnlyReason(for: rules[5]))
        XCTAssertNil(WebEnforcementRenderer.monitoringOnlyReason(for: rules[6]))
    }

    func testMonitoringOnlyReasonForUntargetedAndUnsupportedRules() {
        XCTAssertNotNil(WebEnforcementRenderer.monitoringOnlyReason(for: rule()))
        XCTAssertNotNil(WebEnforcementRenderer.monitoringOnlyReason(for: rule(ip: "2001:db8::1", scope: .ip)))
        // Disabled and expired rules are inactive rather than "monitoring only".
        XCTAssertNil(WebEnforcementRenderer.monitoringOnlyReason(
            for: rule(host: "expired.example.com", expiresAt: Date().addingTimeInterval(-5))
        ))
        XCTAssertNil(WebEnforcementRenderer.monitoringOnlyReason(for: rule(host: "off.example.com", enabled: false)))
    }

    // MARK: Hosts rendering

    func testRenderedHostsSectionNilWhenNothingBlocked() {
        XCTAssertNil(WebEnforcementRenderer.renderedHostsSection(rules: []))
        XCTAssertNil(WebEnforcementRenderer.renderedHostsSection(rules: [rule(host: "x.example", action: .allow)]))
        XCTAssertNil(WebEnforcementRenderer.renderedHostsSection(
            rules: [], blocklistDomains: ["blocked.example"], applyBlocklists: false
        ))
    }

    func testRenderedHostsSectionListsExplicitRulesBeforeBlocklistDomains() {
        let rules = [rule(host: "ads.example.com"), rule(host: "*.tracker.example")]
        let section = WebEnforcementRenderer.renderedHostsSection(
            rules: rules,
            blocklistDomains: ["ads.example.com", "BAD DOMAIN", "evil.example", "UPPER.example"],
            applyBlocklists: true
        )
        let text = try! XCTUnwrap(section)
        XCTAssertTrue(text.hasPrefix(WebEnforcementRenderer.hostsStartMarker + "\n"))
        XCTAssertTrue(text.hasSuffix(WebEnforcementRenderer.hostsEndMarker + "\n"))
        let lines = text.components(separatedBy: "\n")
        XCTAssertEqual(lines[0], WebEnforcementRenderer.hostsStartMarker)
        XCTAssertEqual(lines[1], WebEnforcementRenderer.hostsHeader)
        let entries = lines.filter { $0.hasPrefix("0.0.0.0 ") }
        XCTAssertEqual(entries, [
            "0.0.0.0 ads.example.com",
            "0.0.0.0 tracker.example",
            "0.0.0.0 evil.example",
            "0.0.0.0 upper.example"
        ])
        XCTAssertFalse(text.contains("BAD DOMAIN"))
    }

    func testRenderedHostsSectionIgnoresBlocklistWhenOptOut() {
        let section = WebEnforcementRenderer.renderedHostsSection(
            rules: [rule(host: "ads.example.com")],
            blocklistDomains: ["blocked.example"],
            applyBlocklists: false
        )
        let text = try! XCTUnwrap(section)
        XCTAssertTrue(text.contains("0.0.0.0 ads.example.com"))
        XCTAssertFalse(text.contains("blocked.example"))
    }

    func testStripManagedSectionPreservesOtherLines() {
        let original = """
        ##
        # Macintosh etc/hosts
        ##
        127.0.0.1\tlocalhost
        255.255.255.255\tbroadcasthost
        ::1             localhost
        10.0.0.5 nas.local

        """
        let section = WebEnforcementRenderer.renderedHostsSection(rules: [rule(host: "ads.example.com")])!
        let merged = WebEnforcementRenderer.mergingHosts(existing: original, section: section)
        XCTAssertTrue(merged.hasPrefix(original.trimmingCharacters(in: .newlines)))
        XCTAssertTrue(merged.contains(WebEnforcementRenderer.hostsStartMarker))
        XCTAssertTrue(merged.contains("0.0.0.0 ads.example.com"))

        let stripped = WebEnforcementRenderer.stripManagedSection(from: merged)
        XCTAssertFalse(stripped.contains(WebEnforcementRenderer.hostsStartMarker))
        XCTAssertFalse(stripped.contains("ads.example.com"))
        XCTAssertTrue(stripped.contains("127.0.0.1\tlocalhost"))
        XCTAssertTrue(stripped.contains("10.0.0.5 nas.local"))
        XCTAssertEqual(stripped, original.trimmingCharacters(in: .newlines) + "\n")
    }

    func testMergingTwiceReplacesRatherThanDuplicates() {
        let first = WebEnforcementRenderer.mergingHosts(
            existing: "127.0.0.1 localhost\n",
            section: WebEnforcementRenderer.renderedHostsSection(rules: [rule(host: "a.example")])
        )
        let second = WebEnforcementRenderer.mergingHosts(
            existing: first,
            section: WebEnforcementRenderer.renderedHostsSection(rules: [rule(host: "b.example")])
        )
        XCTAssertEqual(second.components(separatedBy: WebEnforcementRenderer.hostsStartMarker).count - 1, 1)
        XCTAssertFalse(second.contains("a.example"))
        XCTAssertTrue(second.contains("b.example"))
        XCTAssertTrue(second.hasPrefix("127.0.0.1 localhost"))

        let cleared = WebEnforcementRenderer.mergingHosts(existing: second, section: nil)
        XCTAssertEqual(cleared, "127.0.0.1 localhost\n")
    }

    func testStripRemovesUnterminatedManagedSection() {
        let corrupted = "127.0.0.1 localhost\n" + WebEnforcementRenderer.hostsStartMarker + "\n0.0.0.0 ads.example\n"
        let stripped = WebEnforcementRenderer.stripManagedSection(from: corrupted)
        XCTAssertEqual(stripped, "127.0.0.1 localhost\n")
    }

    // MARK: pf anchor

    func testPFAnchorUsesUpstreamSemantics() {
        let rules = [
            rule(ip: "203.0.113.10", scope: .ip),
            rule(ip: "203.0.113.0/24", port: 443, direction: .any, scope: .ip),
            rule(port: 8080, direction: .incoming, scope: .port),
            rule(ip: "198.51.100.7", action: .allow, scope: .ip),
            rule(ip: "198.51.100.8", scope: .ip, processName: "Safari"),
            rule(ip: "198.51.100.9", scope: .ip, profile: "home"),
            rule(host: "domain.example.com"),
            rule()
        ]
        let anchor = WebEnforcementRenderer.renderedPFAnchor(rules: rules)
        let lines = anchor.components(separatedBy: "\n").filter { !$0.isEmpty }
        XCTAssertEqual(lines.first, WebEnforcementRenderer.pfHeader)
        XCTAssertEqual(lines.dropFirst().sorted(), [
            "block in quick proto { tcp udp } from any port 8080",
            "block out quick proto { tcp udp } to 203.0.113.0/24 port 443",
            "block in quick proto { tcp udp } from 203.0.113.0/24 port 443",
            "block out quick proto { tcp udp } to 203.0.113.10"
        ].sorted())
        XCTAssertFalse(anchor.contains("domain.example.com"))
    }

    func testPFAnchorDeduplicatesAndOmitsExpiredRules() {
        let now = Date()
        let rules = [
            rule(ip: "203.0.113.10", scope: .ip),
            rule(ip: "203.0.113.10", direction: .outgoing, scope: .ip),
            rule(ip: "203.0.113.11", scope: .ip, expiresAt: now.addingTimeInterval(-10))
        ]
        let anchor = WebEnforcementRenderer.renderedPFAnchor(rules: rules, now: now)
        let ruleLines = anchor.components(separatedBy: "\n").filter { $0.hasPrefix("block ") }
        XCTAssertEqual(ruleLines, ["block out quick proto { tcp udp } to 203.0.113.10"])
    }

    func testPFAnchorWithNoEligibleRulesIsHeaderOnly() {
        let anchor = WebEnforcementRenderer.renderedPFAnchor(rules: [rule(host: "ads.example.com")])
        XCTAssertEqual(anchor, WebEnforcementRenderer.pfHeader + "\n")
    }

    // MARK: Apply output parsing

    func testParseApplyOutputReportsFullPartialAndHostsFailure() {
        let full = WebEnforcementRendererTests.applyOutcome("MACNINJA_HOSTS_OK\nMACNINJA_PF_OK\n")
        XCTAssertTrue(full.hostsApplied)
        XCTAssertTrue(full.pfApplied)
        XCTAssertNil(full.pfDetail)

        let partial = WebEnforcementRendererTests.applyOutcome(
            "MACNINJA_HOSTS_OK\nMACNINJA_PF_FAILED the active pf ruleset does not expose the com.apple/* parent anchor\n"
        )
        XCTAssertTrue(partial.hostsApplied)
        XCTAssertFalse(partial.pfApplied)
        XCTAssertEqual(partial.pfDetail, "the active pf ruleset does not expose the com.apple/* parent anchor")

        let failed = WebEnforcementRendererTests.applyOutcome(
            "MACNINJA_HOSTS_FAILED Read-only file system\n"
        )
        XCTAssertFalse(failed.hostsApplied)
        XCTAssertFalse(failed.pfApplied)
        XCTAssertEqual(failed.pfDetail, "Read-only file system")
    }

    private static func applyOutcome(_ output: String) -> WebApplyOutcome {
        WebConnectionsEnforcer.parseApplyOutput(output)
    }

    // MARK: Scripts

    func testGeneratedScriptsPassShellSyntaxCheck() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WebConnectionsScriptTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let scripts: [(String, String)] = [
            ("apply.sh", WebConnectionsEnforcer.applyScript(hostsPath: "/tmp/hosts.pending", pfPath: "/tmp/pf.pending")),
            ("disable.sh", WebConnectionsEnforcer.disableScript)
        ]
        for (name, content) in scripts {
            let url = dir.appendingPathComponent(name)
            try content.write(to: url, atomically: true, encoding: .utf8)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-n", url.path]
            let pipe = Pipe()
            process.standardError = pipe
            process.standardOutput = pipe
            try process.run()
            process.waitUntilExit()
            let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            XCTAssertEqual(process.terminationStatus, 0, "\(name) has a shell syntax error: \(output)")
        }
    }

    func testShellSingleQuotingEscapesEmbeddedQuotes() {
        XCTAssertEqual(WebConnectionsEnforcer.shellSingleQuoted("/tmp/a b/c'd"), "'/tmp/a b/c'\\''d'")
    }

    func testGeneratedScriptsReferenceManagedAnchorAndMarkers() {
        let apply = WebConnectionsEnforcer.applyScript(hostsPath: "/tmp/h", pfPath: "/tmp/p")
        XCTAssertTrue(apply.contains("ANCHOR='com.apple/macninja'"))
        XCTAssertTrue(apply.contains("/bin/cp '/tmp/h' /etc/hosts"))
        XCTAssertTrue(apply.contains("pfctl"))
        XCTAssertTrue(apply.contains("MACNINJA_HOSTS_OK"))
        XCTAssertTrue(apply.contains("MACNINJA_PF_OK"))
        XCTAssertTrue(apply.contains("MACNINJA_PF_FAILED"))
        XCTAssertTrue(apply.contains("/var/run/macninja-webconnections.pf-token"))

        let disable = WebConnectionsEnforcer.disableScript
        XCTAssertTrue(disable.contains(WebEnforcementRenderer.hostsStartMarker))
        XCTAssertTrue(disable.contains(WebEnforcementRenderer.hostsEndMarker))
        XCTAssertTrue(disable.contains("MACNINJA_DISABLE_HOSTS_OK"))
        XCTAssertTrue(disable.contains("MACNINJA_DISABLE_PF_OK"))
        XCTAssertFalse(apply.contains("rm -rf /"))
    }
}
