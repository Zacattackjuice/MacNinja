import AppKit
import PureFenceCore
import SwiftUI

// MARK: - Web Connections (MacNinja reskin of PureFence)
//
// One Care page with four frosted tabs: live Connections, Rules, Blocklists
// and Profiles. All data comes from `WebConnectionsStore`, which wraps the
// upstream PureFence core (see Vendor/PureFence + PureFenceBridge).

private enum WebConnectionsTab: Hashable {
    case connections, rules, blocklists, profiles
}

private enum WebConnectionFilter: String, CaseIterable, Identifiable {
    case all, blocked, allowed, ask
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .all: return "All"
        case .blocked: return "Blocked"
        case .allowed: return "Allowed"
        case .ask: return "Ask"
        }
    }
}

struct NinjaWebConnectionsView: View {
    @ObservedObject var store: WebConnectionsStore
    @Environment(\.ninjaBackAction) private var backAction
    @Environment(\.interfaceMotionEnabled) private var motionEnabled

    @State private var tab: WebConnectionsTab = .connections
    @State private var search = ""
    @State private var filter: WebConnectionFilter = .all
    @State private var showRuleEditor = false
    @State private var lastBlockedToast: String?

    private var tint: Color { Color(ninjaHex: NinjaPalette.network.iconHex) }
    private let columns = [
        GridItem(.flexible(), spacing: 14, alignment: .top),
        GridItem(.flexible(), spacing: 14, alignment: .top),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                protectionCard
                if let error = store.lastError {
                    messageBanner(error, systemImage: "exclamationmark.triangle.fill", tone: Color(ninjaHex: 0xFF6B6B))
                }
                if let message = store.statusMessage {
                    messageBanner(message, systemImage: "info.circle.fill", tone: Color.white.opacity(0.78))
                }
                tabsBar
                switch tab {
                case .connections: connectionsTab
                case .rules: rulesTab
                case .blocklists: blocklistsTab
                case .profiles: profilesTab
                }
            }
            .frame(maxWidth: 1040, alignment: .leading)
            .padding(.horizontal, 30)
            .padding(.top, 16)
            .padding(.bottom, 34)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .tint(tint)
        .accessibilityIdentifier("webConnections")
        .onAppear { store.startMonitoring() }
        .onDisappear { store.stopMonitoring() }
        .sheet(isPresented: $showRuleEditor) {
            WebRuleEditorSheet(store: store, profile: store.activeProfileName)
        }
        .overlay(alignment: .bottom) {
            if let toast = lastBlockedToast {
                Text(verbatim: toast)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .ninjaGlass(in: Capsule(), tier: .pill, tint: tint)
                    .padding(.bottom, 22)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            if let backAction {
                NinjaBackButton(action: backAction)
            }
            VStack(alignment: .leading, spacing: 5) {
                NinjaPageTitle("Web Connections")
                Text("See what is connecting, block domains and IPs, and keep blocklists fresh.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            protectionBadge
        }
    }

    private var protectionBadge: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(store.enforced ? Color(ninjaHex: 0x34D399) : Color.white.opacity(0.42))
                .frame(width: 7, height: 7)
                .shadow(color: store.enforced ? Color(ninjaHex: 0x34D399).opacity(0.7) : .clear, radius: 3)
                .accessibilityHidden(true)
            Text(store.enforced ? "Protected" : "Monitoring only")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(store.enforced ? 0.95 : 0.72))
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .ninjaGlass(in: Capsule(), tier: .pill, tint: store.enforced ? Color(ninjaHex: 0x10B981) : nil)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("webConnections.badge")
    }

    // MARK: Protection card

    private var protectionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [tint, tint.opacity(0.52)],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: store.enforced ? "lock.shield.fill" : "shield.slash.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Host-wide protection")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(store.enforced
                         ? "Blocks default-profile deny rules in /etc/hosts and the macOS packet filter."
                         : "Turn on to enforce deny rules host-wide. macOS asks for an administrator once.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 10)

                if store.isApplying {
                    ProgressView()
                        .controlSize(.small)
                        .padding(.trailing, 4)
                }
                Toggle("", isOn: Binding(
                    get: { store.enforced },
                    set: { on in
                        store.clearMessages()
                        Task { if on { await store.applyProtection() } else { await store.disableProtection() } }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(store.isApplying)
                .tint(tint)
                .accessibilityLabel(Text("Host-wide protection"))
                .accessibilityIdentifier("webConnections.protectionToggle")
            }

            if store.enforced || store.needsApply {
                Rectangle().fill(NinjaTheme.hairline).frame(height: 1)
                enforcementDetails
            }

            Text("This free build has no privileged helper, so host-wide blocking uses /etc/hosts and pf anchors. Process-scoped rules, non-default profiles and allow/ask rules stay monitoring-only in the live list.")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.52))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("webConnections.enforcementNote")
        }
        .padding(18)
        .ninjaGlass(cornerRadius: 18, tier: .card, tint: tint)
    }

    private var enforcementDetails: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                enforcementChip("Domain rules", on: store.enforced, identifier: "webConnections.hostsActive")
                enforcementChip("Packet filter (pf)", on: store.enforced && store.pfActive, identifier: "webConnections.pfActive")
                Spacer(minLength: 8)
                if let applied = store.lastAppliedAt, store.enforced {
                    Text("Applied \(applied.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Blocklist domains in /etc/hosts")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                    Text("\(store.blocklistDomainCount.formatted()) cached domains from \(store.enabledBlocklistCount) enabled list\(store.enabledBlocklistCount == 1 ? "" : "s"). Large lists add tens of thousands of hosts entries.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Toggle("", isOn: Binding(
                    get: { store.applyBlocklists },
                    set: { store.applyBlocklists = $0 }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(tint)
                .accessibilityLabel(Text("Blocklist domains in /etc/hosts"))
                .accessibilityIdentifier("webConnections.applyBlocklists")
            }

            HStack(spacing: 10) {
                if store.enforced {
                    Button {
                        store.clearMessages()
                        Task { await store.applyProtection() }
                    } label: {
                        Label(store.needsApply ? "Apply Changes" : "Re-apply", systemImage: store.needsApply ? "arrow.triangle.2.circlepath" : "checkmark.shield")
                    }
                    .buttonStyle(.ninjaPrimary)
                    .disabled(store.isApplying)
                    .accessibilityIdentifier("webConnections.applyChanges")
                }
                if store.needsApply {
                    Label("Rule or blocklist changes are not enforced yet", systemImage: "exclamationmark.circle.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(ninjaHex: 0xFBBF24))
                }
                Spacer(minLength: 8)
                Text("\(store.enforceableRuleCount) enforceable · \(store.monitoringOnlyRuleCount) monitoring-only")
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("webConnections.ruleCounts")
            }
        }
    }

    private func enforcementChip(_ title: LocalizedStringKey, on: Bool, identifier: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: on ? "checkmark.circle.fill" : "minus.circle")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(on ? Color(ninjaHex: 0x34D399) : Color.white.opacity(0.45))
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(on ? 0.92 : 0.55))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.07), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    private func messageBanner(_ text: String, systemImage: String, tone: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tone)
                .padding(.top, 1)
            Text(verbatim: text)
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(tone.opacity(0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(tone.opacity(0.28), lineWidth: 1)
        )
        .accessibilityIdentifier("webConnections.banner")
    }

    // MARK: Tabs

    private var tabsBar: some View {
        NinjaTabBar(tabs: [
            NinjaTab(value: WebConnectionsTab.connections, title: "Connections", systemImage: "dot.radiowaves.left.and.right"),
            NinjaTab(value: WebConnectionsTab.rules, title: "Rules", systemImage: "list.bullet.rectangle"),
            NinjaTab(value: WebConnectionsTab.blocklists, title: "Blocklists", systemImage: "text.badge.xmark"),
            NinjaTab(value: WebConnectionsTab.profiles, title: "Profiles", systemImage: "person.2"),
        ], selection: $tab)
        .accessibilityIdentifier("webConnections.tabs")
    }

    // MARK: Connections tab

    private var filteredConnections: [Connection] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.connections.filter { connection in
            let decision = store.decision(for: connection)
            switch filter {
            case .all: break
            case .blocked: if decision != .deny { return false }
            case .allowed: if decision != .allow { return false }
            case .ask: if decision != .ask { return false }
            }
            guard !term.isEmpty else { return true }
            return connection.processName.localizedStandardContains(term)
                || connection.remoteHost.localizedStandardContains(term)
                || connection.remoteIP.localizedStandardContains(term)
                || connection.processPath.localizedStandardContains(term)
        }
        .sorted { lhs, rhs in
            if lhs.processName != rhs.processName {
                return lhs.processName.localizedStandardCompare(rhs.processName) == .orderedAscending
            }
            if lhs.remoteIP != rhs.remoteIP { return lhs.remoteIP < rhs.remoteIP }
            return lhs.remotePort < rhs.remotePort
        }
    }

    private var connectionsTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            trafficCard
            connectionsCard
        }
    }

    private var trafficCard: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Live traffic")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                HStack(spacing: 14) {
                    rateLabel(arrow: "arrow.down", value: store.downloadBytesPerSecond, tint: Color(ninjaHex: 0x34D399), id: "webConnections.rateIn")
                    rateLabel(arrow: "arrow.up", value: store.uploadBytesPerSecond, tint: Color(ninjaHex: 0xA78BFA), id: "webConnections.rateOut")
                }
            }
            Spacer(minLength: 10)
            WebTrafficSparkline(points: store.trafficHistory)
                .frame(width: 190, height: 46)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .ninjaGlass(cornerRadius: 16, tier: .card, tint: tint)
    }

    private func rateLabel(arrow: String, value: Int64, tint: Color, id: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: arrow)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(tint)
            Text(verbatim: WebConnectionsFormat.rate(bytesPerSecond: value))
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.9))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }

    private var connectionsCard: some View {
        let matching = filteredConnections
        let total = store.connections.count
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Live connections")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(store.isMonitoring
                         ? "\(total) active socket\(total == 1 ? "" : "s") · refreshed every couple of seconds"
                         : "Live monitoring is paused")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 10)
                if store.isMonitoring {
                    Circle()
                        .fill(Color(ninjaHex: 0x34D399))
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                }
                NinjaExpandableSearch(
                    text: $search,
                    placeholder: "Search connections",
                    fieldIdentifier: "webConnections.search",
                    buttonIdentifier: "webConnections.searchButton",
                    width: 230,
                    height: 32
                )
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)

            Rectangle().fill(NinjaTheme.hairline).frame(height: 1)

            HStack(spacing: 6) {
                ForEach(WebConnectionFilter.allCases) { option in
                    Button {
                        filter = option
                    } label: {
                        Text(option.title)
                            .font(.system(size: 11, weight: filter == option ? .semibold : .medium))
                            .foregroundStyle(.white.opacity(filter == option ? 0.95 : 0.58))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(
                                Color.white.opacity(filter == option ? 0.16 : 0.05),
                                in: Capsule()
                            )
                            .overlay(Capsule().strokeBorder(Color.white.opacity(filter == option ? 0.34 : 0.08), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("webConnections.filter.\(option.rawValue)")
                }
                Spacer(minLength: 8)
                if let last = store.processTraffic.first {
                    Text(verbatim: WebConnectionsFormat.processTraffic(last))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            if matching.isEmpty {
                emptyConnectionsView(total: total)
            } else {
                Rectangle().fill(NinjaTheme.hairline).frame(height: 1)
                LazyVStack(spacing: 0) {
                    ForEach(Array(matching.prefix(80).enumerated()), id: \.element.id) { index, connection in
                        connectionRow(connection)
                        if index < min(matching.count, 80) - 1 {
                            Rectangle().fill(NinjaTheme.hairline).frame(height: 1).padding(.leading, 16)
                        }
                    }
                }
                if matching.count > 80 {
                    Text("Showing the first 80 of \(matching.count) matching connections. Use search or a filter to narrow the list.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
            }
        }
        .ninjaGlass(cornerRadius: 18, tier: .card)
    }

    private func emptyConnectionsView(total: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if total == 0 {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Listening for connections…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("No connections match this view")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                Text("Try another filter or search term.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 20)
    }

    private func connectionRow(_ connection: Connection) -> some View {
        let decision = store.decision(for: connection)
        let endpoint = connection.remoteHost.isEmpty ? connection.remoteIP : connection.remoteHost
        return HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                Image(systemName: connection.direction == .incoming ? "arrow.down.left" : "arrow.up.right")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(decision == .deny ? Color(ninjaHex: 0xFF6B6B) : Color.white.opacity(0.72))
            }
            .frame(width: 28, height: 28)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: connection.processName.isEmpty ? "PID \(connection.pid)" : connection.processName)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.94))
                    .lineLimit(1)
                Text(verbatim: "\(connection.protocolName.uppercased()) · \(endpoint):\(connection.remotePort)")
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            decisionPill(decision)

            if decision != .deny {
                Button {
                    addConnectionRule(connection, action: .deny)
                } label: {
                    Text("Block")
                }
                .buttonStyle(.ninjaGhost)
                .controlSize(.mini)
                .accessibilityIdentifier("webConnections.block.\(connection.processName)")
                .help(Text("Block this endpoint"))
            }
            if decision != .allow {
                Button {
                    addConnectionRule(connection, action: .allow)
                } label: {
                    Text("Allow")
                }
                .buttonStyle(.ninjaGhost)
                .controlSize(.mini)
                .help(Text("Allow this endpoint"))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("webConnections.connection.\(connection.processName).\(connection.remotePort)")
    }

    private func decisionPill(_ decision: RuleAction) -> some View {
        let (title, tint): (LocalizedStringKey, Color) = {
            switch decision {
            case .allow: return ("Allowed", Color(ninjaHex: 0x34D399))
            case .deny: return ("Blocked", Color(ninjaHex: 0xFF6B6B))
            case .ask: return ("Ask", Color(ninjaHex: 0xFBBF24))
            }
        }()
        return Text(title)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
            .overlay(Capsule().strokeBorder(tint.opacity(0.32), lineWidth: 1))
            .frame(minWidth: 58)
    }

    private func addConnectionRule(_ connection: Connection, action: RuleAction) {
        if let error = store.addConnectionRule(for: connection, action: action) {
            store.clearMessages()
            lastBlockedToast = error
        } else {
            let endpoint = connection.remoteIP.isEmpty ? connection.remoteHost : connection.remoteIP
            let verb = action == .deny ? "Blocked" : "Allowed"
            withAnimation(motionEnabled ? MotionTokens.snappy : nil) {
                lastBlockedToast = "\(verb) \(endpoint)"
            }
            let toast = lastBlockedToast
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                if lastBlockedToast == toast {
                    withAnimation(motionEnabled ? MotionTokens.snappy : nil) { lastBlockedToast = nil }
                }
            }
        }
    }

    // MARK: Rules tab

    private var rulesTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Rules in \(store.activeProfileName.capitalized)")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("\(store.enabledRuleCount) enabled of \(store.totalRuleCount) · highest priority wins, matching upstream PureFence")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 10)
                Button {
                    showRuleEditor = true
                } label: {
                    Label("Add Rule", systemImage: "plus")
                }
                .buttonStyle(.ninjaPrimary)
                .accessibilityIdentifier("webConnections.addRule")
            }

            if store.rules.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "list.bullet.rectangle")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(tint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("No rules in this profile yet")
                                .font(.system(size: 13, weight: .semibold))
                            Text("Create a deny rule for a domain or IPv4 address, or press Block on any live connection.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Button("Add Rule") { showRuleEditor = true }
                        .buttonStyle(.ninjaSecondary)
                        .accessibilityIdentifier("webConnections.addRule.empty")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .ninjaGlass(cornerRadius: 18, tier: .card)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(store.rules.enumerated()), id: \.element.id) { index, rule in
                        ruleRow(rule)
                        if index < store.rules.count - 1 {
                            Rectangle().fill(NinjaTheme.hairline).frame(height: 1).padding(.leading, 16)
                        }
                    }
                }
                .ninjaGlass(cornerRadius: 18, tier: .card)
            }
        }
    }

    private func ruleRow(_ rule: Rule) -> some View {
        let reason = WebEnforcementRenderer.monitoringOnlyReason(for: rule)
        return HStack(alignment: .top, spacing: 11) {
            actionPill(rule.action)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: WebConnectionsFormat.ruleTarget(rule))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(rule.enabled ? 0.94 : 0.5))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: WebConnectionsFormat.ruleDetail(rule))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if let reason, rule.enabled {
                    Label(reason, systemImage: "eye")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color(ninjaHex: 0xFBBF24).opacity(0.92))
                } else if let notes = rule.notes, !notes.isEmpty, reason == nil || !rule.enabled {
                    Text(verbatim: notes)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Toggle("", isOn: Binding(
                get: { rule.enabled },
                set: { store.setRuleEnabled(rule, enabled: $0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            .tint(tint)
            .accessibilityLabel(Text("Enable rule"))
            .accessibilityIdentifier("webConnections.rule.toggle.\(rule.id.uuidString)")

            Button {
                store.deleteRule(rule)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.62))
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(Text("Delete rule"))
            .accessibilityLabel(Text("Delete rule"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .accessibilityElement(children: .contain)
    }

    private func actionPill(_ action: RuleAction) -> some View {
        let (title, tint): (LocalizedStringKey, Color) = {
            switch action {
            case .allow: return ("Allow", Color(ninjaHex: 0x34D399))
            case .deny: return ("Deny", Color(ninjaHex: 0xFF6B6B))
            case .ask: return ("Ask", Color(ninjaHex: 0xFBBF24))
            }
        }()
        return Text(title)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .frame(width: 48, height: 22)
            .background(tint.opacity(0.14), in: Capsule())
            .overlay(Capsule().strokeBorder(tint.opacity(0.32), lineWidth: 1))
    }

    // MARK: Blocklists tab

    private var blocklistsTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Blocklists")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("\(store.enabledBlocklistCount) enabled · \(store.blocklistDomainCount.formatted()) domains cached locally")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 10)
                if store.isRefreshingBlocklists {
                    ProgressView().controlSize(.small)
                }
                Button {
                    Task { await store.refreshBlocklists() }
                } label: {
                    Label(store.isRefreshingBlocklists ? "Refreshing…" : "Refresh Lists", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.ninjaSecondary)
                .disabled(store.isRefreshingBlocklists)
                .accessibilityIdentifier("webConnections.refreshBlocklists")
            }

            if let message = store.blocklistMessage {
                Text(verbatim: message)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
                    .accessibilityIdentifier("webConnections.blocklistMessage")
            }

            VStack(spacing: 0) {
                ForEach(Array(store.blocklists.enumerated()), id: \.element.id) { index, list in
                    blocklistRow(list)
                    if index < store.blocklists.count - 1 {
                        Rectangle().fill(NinjaTheme.hairline).frame(height: 1).padding(.leading, 16)
                    }
                }
            }
            .ninjaGlass(cornerRadius: 18, tier: .card)

            Text("Lists come from the PureFence defaults. Refreshing downloads enabled lists and stores a local last-known-good cache. Adding blocklist domains to /etc/hosts is opt-in in the protection card above because some lists contain over a hundred thousand entries.")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.52))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 2)
        }
    }

    private func blocklistRow(_ list: BlocklistInfo) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: list.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(list.enabled ? 0.94 : 0.6))
                Text(verbatim: URL(string: list.url)?.host ?? list.url)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: "\(list.entryCount.formatted()) domains")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.78))
                Text(verbatim: list.lastUpdated.map { "Updated \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Never refreshed")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Toggle("", isOn: Binding(
                get: { list.enabled },
                set: { store.setBlocklistEnabled(list, enabled: $0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            .tint(tint)
            .accessibilityLabel(Text(verbatim: list.name))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: Profiles tab

    private var profilesTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(store.profiles) { profile in
                    profileRow(profile)
                }
            }
            .ninjaGlass(cornerRadius: 18, tier: .card)

            Text("A profile groups rules and sets the default decision for unmatched connections in the live list. Host-wide enforcement always applies deny rules from the default profile, because /etc/hosts and the pf anchor are system-wide.")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.52))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 2)
        }
    }

    private func profileRow(_ profile: Profile) -> some View {
        let isActive = profile.name == store.activeProfileName
        let modeText: LocalizedStringKey = {
            switch profile.mode {
            case .alert: return "Ask for unmatched connections"
            case .silentAllow: return "Silently allow unmatched connections"
            case .silentDeny: return "Silently deny unmatched connections"
            }
        }()
        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(isActive ? 0.16 : 0.07))
                Image(systemName: isActive ? "checkmark.shield.fill" : "shield")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isActive ? tint : Color.white.opacity(0.62))
            }
            .frame(width: 34, height: 34)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(verbatim: profile.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                    if profile.name == "default" {
                        Text("Host-wide")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(tint)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(tint.opacity(0.14), in: Capsule())
                    }
                    if isActive {
                        Text("Active")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.14), in: Capsule())
                    }
                }
                Text(modeText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 10)
            if isActive {
                Label("In use", systemImage: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
            } else {
                Button("Use Profile") {
                    store.setActiveProfile(profile.name)
                }
                .buttonStyle(.ninjaSecondary)
                .controlSize(.small)
                .accessibilityIdentifier("webConnections.useProfile.\(profile.name)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }
}

// MARK: - Traffic sparkline

private struct WebTrafficSparkline: View {
    let points: [WebConnectionsStore.TrafficPoint]

    var body: some View {
        Canvas { context, size in
            guard points.count > 1 else {
                var placeholder = Path()
                placeholder.move(to: CGPoint(x: 0, y: size.height * 0.6))
                placeholder.addLine(to: CGPoint(x: size.width, y: size.height * 0.6))
                context.stroke(placeholder, with: .color(.white.opacity(0.16)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                return
            }
            let maxValue = max(points.map { max($0.bytesIn, $0.bytesOut) }.max() ?? 1, 1)
            func path(_ value: (WebConnectionsStore.TrafficPoint) -> Int64) -> Path {
                var path = Path()
                let step = size.width / CGFloat(max(points.count - 1, 1))
                for (index, point) in points.enumerated() {
                    let x = CGFloat(index) * step
                    let fraction = CGFloat(min(1, max(0, Double(value(point)) / Double(maxValue))))
                    let y = size.height - 2 - fraction * (size.height - 4)
                    if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
                return path
            }
            let incoming = path(\.bytesIn)
            context.stroke(incoming, with: .color(Color(ninjaHex: 0x34D399)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            let outgoing = path(\.bytesOut)
            context.stroke(outgoing, with: .color(Color(ninjaHex: 0xA78BFA)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Formatting helpers (pure)

enum WebConnectionsFormat {
    static func rate(bytesPerSecond: Int64) -> String {
        let value = max(0, bytesPerSecond)
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = value < 1_000_000 ? [.useKB] : [.useMB, .useGB]
        formatter.includesUnit = true
        formatter.isAdaptive = true
        formatter.zeroPadsFractionDigits = false
        let text = formatter.string(fromByteCount: value)
        return "\(text)/s"
    }

    static func processTraffic(_ traffic: PureFenceProcessTraffic) -> String {
        let name = traffic.name.isEmpty ? "PID \(traffic.pid)" : traffic.name
        return "Top: \(name) ↓ \(rate(bytesPerSecond: traffic.bytesInPerSecond)) ↑ \(rate(bytesPerSecond: traffic.bytesOutPerSecond))"
    }

    static func ruleTarget(_ rule: Rule) -> String {
        var parts: [String] = []
        if let host = rule.remoteHost, !host.isEmpty { parts.append(host) }
        if let ip = rule.remoteIP, !ip.isEmpty, ip != rule.remoteHost { parts.append(ip) }
        if let port = rule.remotePort, port > 0 { parts.append("port \(port)") }
        if parts.isEmpty { parts.append("Any endpoint") }
        return parts.joined(separator: " · ")
    }

    static func ruleDetail(_ rule: Rule) -> String {
        var parts: [String] = []
        switch rule.direction {
        case .outgoing: parts.append("Outgoing")
        case .incoming: parts.append("Incoming")
        case .any: parts.append("Both directions")
        }
        if let bundle = rule.processBundleId, !bundle.isEmpty {
            parts.append("Process \(bundle)")
        } else if let process = rule.processName, !process.isEmpty {
            parts.append("Process \(process)")
        }
        parts.append("Priority \(rule.priority)")
        if let expires = rule.expiresAt, expires > Date() {
            parts.append("Expires \(expires.formatted(date: .abbreviated, time: .shortened))")
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Add Rule sheet

struct WebRuleEditorSheet: View {
    @ObservedObject var store: WebConnectionsStore
    let profile: String
    @Environment(\.dismiss) private var dismiss

    @State private var action: RuleAction = .deny
    @State private var scope: RuleScope = .domain
    @State private var direction: RuleDirection = .outgoing
    @State private var target = ""
    @State private var port = ""
    @State private var notes = ""
    @State private var errorText: String?
    @FocusState private var targetFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(ninjaHex: NinjaPalette.network.iconHex), Color(ninjaHex: 0x059669)],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: "plus.forwardslash.minus")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text("New Rule")
                        .font(.system(size: 17, weight: .semibold))
                    Text("Profile: \(profile.capitalized)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            NinjaTabBar(tabs: [
                NinjaTab(value: RuleAction.deny, title: "Deny"),
                NinjaTab(value: RuleAction.allow, title: "Allow"),
                NinjaTab(value: RuleAction.ask, title: "Ask"),
            ], selection: $action)

            VStack(alignment: .leading, spacing: 12) {
                fieldLabel("Match")
                HStack(spacing: 10) {
                    Picker("Match", selection: $scope) {
                        Text("Domain").tag(RuleScope.domain)
                        Text("IPv4 / CIDR").tag(RuleScope.ip)
                        Text("Port").tag(RuleScope.port)
                        Text("Any endpoint").tag(RuleScope.any)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .tint(NinjaTheme.controlGrey)
                    .frame(width: 150)
                    .accessibilityIdentifier("webRule.scope")

                    Picker("Direction", selection: $direction) {
                        Text("Outgoing").tag(RuleDirection.outgoing)
                        Text("Incoming").tag(RuleDirection.incoming)
                        Text("Both").tag(RuleDirection.any)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .tint(NinjaTheme.controlGrey)
                    .frame(width: 140)
                    .accessibilityIdentifier("webRule.direction")

                    Spacer(minLength: 0)
                }

                if scope != .port {
                    VStack(alignment: .leading, spacing: 6) {
                        fieldLabel(scope == .ip ? "IPv4 address or CIDR" : (scope == .domain ? "Domain" : "Target (optional)"))
                        TextField(targetPlaceholder, text: $target)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .foregroundStyle(.white)
                            .focused($targetFocused)
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .ninjaGlass(in: RoundedRectangle(cornerRadius: 10, style: .continuous), tier: .field)
                            .accessibilityIdentifier("webRule.target")
                    }
                }

                if scope != .any {
                    VStack(alignment: .leading, spacing: 6) {
                        fieldLabel(scope == .port ? "Port (1–65535)" : "Port (optional)")
                        TextField(scope == .port ? "443" : "Any port", text: $port)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .frame(maxWidth: 170, alignment: .leading)
                            .ninjaGlass(in: RoundedRectangle(cornerRadius: 10, style: .continuous), tier: .field)
                            .accessibilityIdentifier("webRule.port")
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    fieldLabel("Note (optional)")
                    TextField("Why this rule exists", text: $notes)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .ninjaGlass(in: RoundedRectangle(cornerRadius: 10, style: .continuous), tier: .field)
                        .accessibilityIdentifier("webRule.notes")
                }

                if let errorText {
                    Label {
                        Text(verbatim: errorText)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(ninjaHex: 0xFF8A8A))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("webRule.error")
                }

                Text("Domain rules are enforced through /etc/hosts once protection is on. IPv4 / CIDR and port rules are enforced through the macOS packet filter. Port-qualified domain rules and process-scoped rules stay monitoring-only.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.52))
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .buttonStyle(.ninjaSecondary)
                    .keyboardShortcut(.cancelAction)
                Button("Add Rule") { save() }
                    .buttonStyle(.ninjaPrimary)
                    .keyboardShortcut(.defaultAction)
                    .disabled(scope == .port && port.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("webRule.save")
            }
        }
        .padding(22)
        .frame(width: 480)
        .background(
            ZStack {
                Color(ninjaHex: 0x14082E)
                LinearGradient(
                    colors: [Color(ninjaHex: 0x0F5F52).opacity(0.5), Color(ninjaHex: 0x2E1065).opacity(0.55)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            }
        )
        .preferredColorScheme(.dark)
        .onAppear { targetFocused = true }
    }

    private var targetPlaceholder: String {
        switch scope {
        case .ip: return "203.0.113.10 or 203.0.113.0/24"
        case .any: return "example.com or 203.0.113.10"
        default: return "ads.example.com or *.example.com"
        }
    }

    private func fieldLabel(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white.opacity(0.68))
    }

    private func save() {
        let error = store.addRule(
            action: action,
            scope: scope,
            target: target,
            port: port,
            direction: direction,
            profile: profile,
            notes: notes
        )
        if let error {
            errorText = error
        } else {
            dismiss()
        }
    }
}
