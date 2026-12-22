import Combine
import CryptoKit
import Foundation
import PureFenceCore

// MARK: - Web Connections store (MacNinja × PureFence)
//
// Owns the upstream PureFence data layer (RuleStore SQLite, RuleMatcher,
// NetMonitor) plus MacNinja's unsigned host-wide enforcement (see
// WebEnforcementRenderer / WebConnectionsEnforcer). PureFence's DNS proxy and
// XPC helper are not used: without a Developer ID they cannot be signed with
// the required restricted entitlements.

@MainActor
final class WebConnectionsStore: ObservableObject {
    struct TrafficPoint: Identifiable, Equatable {
        let id = UUID()
        let timestamp: Date
        let bytesIn: Int64
        let bytesOut: Int64
    }

    static let shared = WebConnectionsStore()

    let supportDirectory: URL
    let defaults: UserDefaults

    @Published private(set) var connections: [Connection] = []
    @Published private(set) var rules: [Rule] = []
    @Published private(set) var profiles: [Profile] = []
    @Published private(set) var blocklists: [BlocklistInfo] = []
    @Published private(set) var activeProfileName: String = "default"
    @Published private(set) var trafficHistory: [TrafficPoint] = []
    @Published private(set) var processTraffic: [PureFenceProcessTraffic] = []
    @Published private(set) var isMonitoring = false

    @Published private(set) var enforced = false
    @Published private(set) var pfActive = false
    @Published var applyBlocklists: Bool {
        didSet {
            guard applyBlocklists != oldValue else { return }
            defaults.set(applyBlocklists, forKey: Keys.applyBlocklists)
            recomputeNeedsApply()
        }
    }
    @Published private(set) var needsApply = false
    @Published private(set) var isApplying = false
    @Published private(set) var isRefreshingBlocklists = false
    @Published private(set) var lastError: String?
    @Published private(set) var statusMessage: String?
    @Published private(set) var blocklistMessage: String?
    @Published private(set) var lastAppliedAt: Date?
    @Published private(set) var blocklistDomainCount = 0
    @Published private(set) var cacheReady = false

    private enum Keys {
        static let enforced = "ninja.webConnections.enforced"
        static let pfActive = "ninja.webConnections.pfActive"
        static let applyBlocklists = "ninja.webConnections.applyBlocklists"
        static let fingerprint = "ninja.webConnections.appliedFingerprint"
        static let lastAppliedAt = "ninja.webConnections.lastAppliedAt"
    }

    private let ruleStore: RuleStore?
    private let monitorBridge: PureFenceNetMonitorBridge
    private let blocklistBridge: PureFenceBlocklistBridge?
    private let enforcer: WebConnectionsEnforcer
    private let matcher = RuleMatcher()
    private var blocklistDomains: Set<String> = []
    private var monitoringOwners = 0
    private var appliedFingerprint: String?
    private var recordedConnectionIDs: Set<UUID> = []
    private var initialized = false

    init(
        supportDirectory: URL? = nil,
        defaults: UserDefaults = .standard,
        enforcer: WebConnectionsEnforcer? = nil
    ) {
        let fileManager = FileManager.default
        let base = supportDirectory ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("MacNinja", isDirectory: true)
            .appendingPathComponent("WebConnections", isDirectory: true)
        self.supportDirectory = base
        self.defaults = defaults
        try? fileManager.createDirectory(at: base, withIntermediateDirectories: true)

        var store: RuleStore?
        do {
            store = try RuleStore(path: base.appendingPathComponent("rules.sqlite").path)
        } catch {
            store = nil
            lastError = "Could not open the Web Connections database: \(error.localizedDescription)"
        }
        self.ruleStore = store
        self.enforcer = enforcer ?? WebConnectionsEnforcer(supportDirectory: base)
        self.monitorBridge = PureFenceNetMonitorBridge()
        if let store {
            let cache = base.appendingPathComponent("BlocklistCache", isDirectory: true)
            self.blocklistBridge = PureFenceBlocklistBridge(store: store, cacheDirectory: cache)
        } else {
            self.blocklistBridge = nil
        }

        self.applyBlocklists = defaults.bool(forKey: Keys.applyBlocklists)
        self.appliedFingerprint = defaults.string(forKey: Keys.fingerprint)
        if let stamp = defaults.object(forKey: Keys.lastAppliedAt) as? TimeInterval {
            self.lastAppliedAt = Date(timeIntervalSince1970: stamp)
        }
        // Reconcile persisted state with reality: a macOS update or manual edit
        // may have removed our managed hosts section.
        let persistedEnforced = defaults.bool(forKey: Keys.enforced)
        let hostsText = (try? String(contentsOfFile: "/etc/hosts", encoding: .utf8)) ?? ""
        let managedPresent = hostsText.contains(WebEnforcementRenderer.hostsStartMarker)
        if persistedEnforced && managedPresent {
            self.enforced = true
            self.pfActive = defaults.bool(forKey: Keys.pfActive)
        } else if persistedEnforced {
            self.enforced = false
            self.pfActive = false
            self.appliedFingerprint = nil
            self.persistState()
        } else {
            self.pfActive = false
        }

        loadCachedBlocklistDomains()
        reloadFromStore()
        initialized = true
        recomputeNeedsApply()

        monitorBridge.onConnections = { [weak self] connections in
            Task { @MainActor [weak self] in self?.receiveConnections(connections) }
        }
        monitorBridge.onTrafficSample = { [weak self] sample in
            Task { @MainActor [weak self] in self?.receiveTrafficSample(sample) }
        }
        monitorBridge.onProcessTraffic = { [weak self] traffic in
            Task { @MainActor [weak self] in self?.processTraffic = traffic }
        }
    }

    // MARK: Monitoring lifecycle

    func startMonitoring() {
        monitoringOwners += 1
        guard monitoringOwners == 1 else { return }
        reloadFromStore()
        monitorBridge.start()
        isMonitoring = true
    }

    func stopMonitoring() {
        guard monitoringOwners > 0 else { return }
        monitoringOwners -= 1
        guard monitoringOwners == 0 else { return }
        monitorBridge.stop()
        isMonitoring = false
        processTraffic = []
    }

    private func receiveConnections(_ incoming: [Connection]) {
        connections = incoming
        let fresh = incoming.filter { recordedConnectionIDs.insert($0.id).inserted }
        if !fresh.isEmpty, let ruleStore {
            try? ruleStore.recordConnections(fresh)
        }
        if recordedConnectionIDs.count > 4096 {
            recordedConnectionIDs = Set(incoming.map(\.id))
        }
    }

    private func receiveTrafficSample(_ sample: TrafficSample) {
        trafficHistory.append(TrafficPoint(timestamp: sample.timestamp,
                                           bytesIn: sample.bytesIn,
                                           bytesOut: sample.bytesOut))
        if trafficHistory.count > 90 {
            trafficHistory.removeFirst(trafficHistory.count - 90)
        }
    }

    // MARK: Derived data

    var activeProfile: Profile? {
        profiles.first(where: { $0.name == activeProfileName })
    }

    var totalRuleCount: Int { rules.count }

    var enabledRuleCount: Int { rules.filter(\.enabled).count }

    var downloadBytesPerSecond: Int64 {
        trafficHistory.last?.bytesIn ?? 0
    }

    var uploadBytesPerSecond: Int64 {
        trafficHistory.last?.bytesOut ?? 0
    }

    func decision(for connection: Connection) -> RuleAction {
        let mode = activeProfile?.mode ?? .alert
        return matcher.decision(for: connection, rules: rules, defaultMode: mode)
    }

    /// Default-profile rules are the only host-wide enforceable set.
    var defaultProfileRules: [Rule] {
        ruleStore?.allRules(profile: "default") ?? []
    }

    var enforceableRuleCount: Int {
        WebEnforcementRenderer.enforceableRuleCount(defaultProfileRules)
    }

    var monitoringOnlyRuleCount: Int {
        defaultProfileRules.filter { WebEnforcementRenderer.monitoringOnlyReason(for: $0) != nil }.count
    }

    var enabledBlocklistCount: Int { blocklists.filter(\.enabled).count }

    // MARK: Reload

    private func reloadFromStore() {
        guard let ruleStore else { return }
        if let active = ruleStore.allProfiles().first(where: \.isActive) {
            activeProfileName = active.name
        } else {
            activeProfileName = "default"
        }
        profiles = ruleStore.allProfiles()
        rules = ruleStore.allRules(profile: activeProfileName)
        blocklists = ruleStore.allBlocklists()
    }

    func refresh() {
        reloadFromStore()
        recomputeNeedsApply()
    }

    func setActiveProfile(_ name: String) {
        guard let ruleStore else { return }
        do {
            try ruleStore.setActiveProfile(name: name)
            activeProfileName = name
            reloadFromStore()
            statusMessage = nil
        } catch {
            lastError = "Could not switch profile: \(error.localizedDescription)"
        }
    }

    // MARK: Rules

    /// Adds a rule from the form. Returns an error message, or nil on success.
    @discardableResult
    func addRule(
        action: RuleAction,
        scope: RuleScope,
        target: String,
        port: String,
        direction: RuleDirection,
        profile: String,
        notes: String
    ) -> String? {
        guard let ruleStore else { return "The rules database is unavailable." }
        let trimmedTarget = target.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let trimmedPort = port.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)

        var rule = Rule(
            direction: direction,
            action: action,
            scope: scope,
            priority: 100,
            profile: profile.isEmpty ? activeProfileName : profile,
            notes: trimmedNotes.isEmpty ? nil : trimmedNotes,
            enabled: true
        )
        switch scope {
        case .domain:
            guard !trimmedTarget.isEmpty else { return "Enter a domain such as example.com." }
            rule.remoteHost = trimmedTarget
            if !trimmedPort.isEmpty {
                guard let value = Int(trimmedPort) else { return "The port must be a number between 1 and 65535." }
                rule.remotePort = value
            }
        case .ip:
            guard !trimmedTarget.isEmpty else { return "Enter an IPv4 address or CIDR such as 203.0.113.10 or 203.0.113.0/24." }
            rule.remoteIP = trimmedTarget
            if !trimmedPort.isEmpty {
                guard let value = Int(trimmedPort) else { return "The port must be a number between 1 and 65535." }
                rule.remotePort = value
            }
        case .port:
            guard let value = Int(trimmedPort), (1...65_535).contains(value) else {
                return "Enter a port number between 1 and 65535."
            }
            rule.remotePort = value
        case .process, .any:
            if !trimmedTarget.isEmpty {
                // "Any" accepts either a host or an IP token as a convenience.
                if Rule.isValidRemoteIP(trimmedTarget) { rule.remoteIP = trimmedTarget }
                else if Rule.isValidRemoteHost(trimmedTarget) { rule.remoteHost = trimmedTarget }
                else { return "Enter a valid domain or IPv4 address, or leave the target empty." }
            }
            if !trimmedPort.isEmpty {
                guard let value = Int(trimmedPort) else { return "The port must be a number between 1 and 65535." }
                rule.remotePort = value
            }
        }
        do {
            try rule.validateForPersistence()
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        do {
            try ruleStore.upsertRule(rule)
        } catch {
            return "Could not save the rule: \(error.localizedDescription)"
        }
        statusMessage = nil
        reloadFromStore()
        recomputeNeedsApply()
        return nil
    }

    func setRuleEnabled(_ rule: Rule, enabled: Bool) {
        guard let ruleStore else { return }
        var updated = rules.first(where: { $0.id == rule.id }) ?? rule
        updated.enabled = enabled
        do {
            try ruleStore.upsertRule(updated)
            reloadFromStore()
            recomputeNeedsApply()
        } catch {
            lastError = "Could not update the rule: \(error.localizedDescription)"
        }
    }

    func deleteRule(_ rule: Rule) {
        guard let ruleStore else { return }
        do {
            try ruleStore.deleteRule(id: rule.id)
            reloadFromStore()
            recomputeNeedsApply()
        } catch {
            lastError = "Could not delete the rule: \(error.localizedDescription)"
        }
    }

    /// One-click rule from a live connection (numeric IP → pf-enforceable).
    @discardableResult
    func addConnectionRule(for connection: Connection, action: RuleAction) -> String? {
        let target = connection.remoteIP.isEmpty ? connection.remoteHost : connection.remoteIP
        guard !target.isEmpty else { return "This socket has no remote endpoint." }
        let ip = connection.remoteIP.isEmpty ? connection.remoteHost : connection.remoteIP
        let scope: RuleScope = Rule.isValidRemoteIP(ip) ? .ip : .domain
        let direction: RuleDirection = connection.direction
        return addRule(
            action: action,
            scope: scope,
            target: ip,
            port: "",
            direction: direction,
            profile: activeProfileName,
            notes: connection.processName
        )
    }

    // MARK: Blocklists

    private func cacheDirectory() -> URL {
        supportDirectory.appendingPathComponent("BlocklistCache", isDirectory: true)
    }

    private func cacheFile(for list: BlocklistInfo) -> URL {
        cacheDirectory().appendingPathComponent(list.id.uuidString.lowercased()).appendingPathExtension("txt")
    }

    private func loadCachedBlocklistDomains() {
        guard let ruleStore else {
            blocklistDomains = []
            blocklistDomainCount = 0
            cacheReady = true
            return
        }
        var merged = Set<String>()
        for list in ruleStore.allBlocklists() where list.enabled {
            guard let text = try? String(contentsOf: cacheFile(for: list), encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") where !line.isEmpty {
                merged.insert(String(line))
            }
        }
        blocklistDomains = merged
        blocklistDomainCount = merged.count
        cacheReady = true
    }

    func refreshBlocklists() async {
        guard let blocklistBridge, !isRefreshingBlocklists else { return }
        isRefreshingBlocklists = true
        defer { isRefreshingBlocklists = false }
        let outcome = await blocklistBridge.refresh()
        reloadFromStore()
        loadCachedBlocklistDomains()
        recomputeNeedsApply()
        let refreshedPart = "\(outcome.refreshed) list\(outcome.refreshed == 1 ? "" : "s") refreshed"
        let domainsPart = "\(blocklistDomainCount.formatted()) domains available"
        if outcome.failures.isEmpty {
            blocklistMessage = "\(refreshedPart) · \(domainsPart)"
        } else {
            blocklistMessage = "\(refreshedPart) · \(domainsPart) · \(outcome.failures.count) failed: \(outcome.failures.prefix(2).joined(separator: "; "))"
        }
        lastError = nil
    }

    func setBlocklistEnabled(_ list: BlocklistInfo, enabled: Bool) {
        guard let ruleStore else { return }
        var updated = list
        updated.enabled = enabled
        do {
            try ruleStore.updateBlocklist(updated)
            reloadFromStore()
            loadCachedBlocklistDomains()
            recomputeNeedsApply()
        } catch {
            lastError = "Could not update the blocklist: \(error.localizedDescription)"
        }
    }

    // MARK: Enforcement

    private static func fingerprint(section: String, anchor: String) -> String {
        var hasher = SHA256()
        hasher.update(data: Data(section.utf8))
        hasher.update(data: Data("\u{1F}---\n".utf8))
        hasher.update(data: Data(anchor.utf8))
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func currentFingerprint() -> String {
        let defaultRules = defaultProfileRules
        let section = WebEnforcementRenderer.renderedHostsSection(
            rules: defaultRules,
            blocklistDomains: applyBlocklists ? blocklistDomains : Set<String>(),
            applyBlocklists: applyBlocklists
        ) ?? ""
        let anchor = WebEnforcementRenderer.renderedPFAnchor(rules: defaultRules)
        return Self.fingerprint(section: section, anchor: anchor)
    }

    private func recomputeNeedsApply() {
        guard initialized else { return }
        needsApply = enforced && currentFingerprint() != appliedFingerprint
    }

    private func persistState() {
        defaults.set(enforced, forKey: Keys.enforced)
        defaults.set(pfActive, forKey: Keys.pfActive)
        defaults.set(applyBlocklists, forKey: Keys.applyBlocklists)
        if let appliedFingerprint {
            defaults.set(appliedFingerprint, forKey: Keys.fingerprint)
        } else {
            defaults.removeObject(forKey: Keys.fingerprint)
        }
        if let lastAppliedAt {
            defaults.set(lastAppliedAt.timeIntervalSince1970, forKey: Keys.lastAppliedAt)
        } else {
            defaults.removeObject(forKey: Keys.lastAppliedAt)
        }
    }

    func applyProtection() async {
        guard !isApplying else { return }
        guard let ruleStore else {
            lastError = "The rules database is unavailable."
            return
        }
        isApplying = true
        lastError = nil
        statusMessage = nil
        defer {
            isApplying = false
            recomputeNeedsApply()
        }

        let defaultRules = ruleStore.allRules(profile: "default")
        let existingHosts = (try? String(contentsOfFile: "/etc/hosts", encoding: .utf8))
            ?? "##\n# Macintosh etc/hosts\n##\n127.0.0.1 localhost\n255.255.255.255 broadcasthost\n::1 localhost\n"
        let section = WebEnforcementRenderer.renderedHostsSection(
            rules: defaultRules,
            blocklistDomains: blocklistDomains,
            applyBlocklists: applyBlocklists
        )
        let hostsContent = WebEnforcementRenderer.mergingHosts(existing: existingHosts, section: section)
        let anchor = WebEnforcementRenderer.renderedPFAnchor(rules: defaultRules)
        let fingerprint = Self.fingerprint(section: section ?? "", anchor: anchor)
        do {
            let outcome = try await enforcer.apply(hostsContent: hostsContent, pfAnchor: anchor)
            guard outcome.hostsApplied else {
                lastError = outcome.pfDetail ?? "macOS rejected the /etc/hosts update."
                return
            }
            enforced = true
            pfActive = outcome.pfApplied
            appliedFingerprint = fingerprint
            lastAppliedAt = Date()
            persistState()
            if outcome.pfApplied {
                statusMessage = "Protection is active. Domain and IP rules are enforced host-wide."
                lastError = nil
            } else {
                statusMessage = "Domain blocking is active. Packet filter rules were not applied."
                lastError = outcome.pfDetail.map { "pf: \($0)" } ?? "pf could not be enabled."
            }
        } catch WebEnforcementError.administratorCancelled {
            statusMessage = "Authorisation was cancelled. Protection was not changed."
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func disableProtection() async {
        guard !isApplying else { return }
        isApplying = true
        lastError = nil
        statusMessage = nil
        defer { isApplying = false }
        do {
            let outcome = try await enforcer.disable()
            enforced = false
            pfActive = false
            appliedFingerprint = nil
            persistState()
            needsApply = false
            if outcome.pfCleared {
                statusMessage = "Protection is off. Managed rules were removed from /etc/hosts and pf."
                lastError = nil
            } else {
                statusMessage = "Protection is off. Managed rules were removed from /etc/hosts."
                lastError = "The pf enable reference could not be released."
            }
        } catch WebEnforcementError.administratorCancelled {
            statusMessage = "Authorisation was cancelled. Protection is unchanged."
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func clearMessages() {
        lastError = nil
        statusMessage = nil
    }
}
