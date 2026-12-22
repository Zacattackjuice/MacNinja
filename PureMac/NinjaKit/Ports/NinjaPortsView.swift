import Darwin
import SwiftUI

// MARK: - Ports page (MacNinja My Tools)
//
// Developer-friendly overview of the local TCP and UDP ports in use right
// now, read live from macOS `lsof`. Every row shows the port, protocol, bind
// address, owning process and PID; search and protocol filters narrow long
// lists (multiple dev servers, Electron helpers, etc.).

struct NinjaPortsView: View {
    @StateObject private var service = NinjaPortsService()
    @Environment(\.ninjaBackAction) private var backAction
    @Environment(\.interfaceMotionEnabled) private var motionEnabled

    @State private var search = ""
    @State private var filter: PortsFilter = .all
    @State private var bindingPendingClose: NinjaPortBinding?
    @State private var actionMessage: String?

    private var tint: Color { AppSection.ports.ninjaTint }
    private let cyan = Color(ninjaHex: 0x67E8F9)
    private let violet = Color(ninjaHex: 0xC084FC)
    private let emerald = Color(ninjaHex: 0x34D399)
    private let pink = Color(ninjaHex: 0xF472B6)

    private enum PortsFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case tcp = "TCP"
        case udp = "UDP"

        var id: String { rawValue }
    }

    private var filtered: [NinjaPortBinding] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return service.bindings.filter { binding in
            switch filter {
            case .all: break
            case .tcp: if binding.transport != .tcp { return false }
            case .udp: if binding.transport != .udp { return false }
            }
            guard !term.isEmpty else { return true }
            if String(binding.port).contains(term) { return true }
            if binding.processName.localizedStandardContains(term) { return true }
            if binding.address.localizedStandardContains(term) { return true }
            if String(binding.pid).contains(term) { return true }
            return binding.transport.rawValue.localizedStandardContains(term)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                summaryCard
                if let actionMessage {
                    messageBanner(actionMessage)
                }
                portsCard
                footnote
            }
            .frame(maxWidth: 1040, alignment: .leading)
            .padding(.horizontal, 30)
            .padding(.top, 16)
            .padding(.bottom, 34)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .tint(tint)
        .accessibilityIdentifier("ports")
        .onAppear { service.start() }
        .onDisappear { service.stop() }
        .alert("Close port?", isPresented: Binding(
            get: { bindingPendingClose != nil },
            set: { if !$0 { bindingPendingClose = nil } }
        )) {
            Button("Cancel", role: .cancel) { bindingPendingClose = nil }
            Button("Close Port", role: .destructive) {
                guard let binding = bindingPendingClose else { return }
                bindingPendingClose = nil
                Task { await close(binding) }
            }
        } message: {
            Text(verbatim: closeConfirmationMessage)
        }
    }

    private var closeConfirmationMessage: String {
        guard let binding = bindingPendingClose else { return "" }
        let shared = service.bindings.filter { $0.pid == binding.pid }.count
        let extra = shared > 1 ? " It is also using \(shared - 1) other socket\(shared - 1 == 1 ? "" : "s")." : ""
        return "This will quit \(binding.processName) (PID \(binding.pid)) and close \(binding.transport.rawValue) port \(binding.port).\(extra) Unsaved work in that process may be lost."
    }

    private func close(_ binding: NinjaPortBinding) async {
        actionMessage = nil
        let error = await service.close(binding)
        if let error {
            actionMessage = error
        }
    }

    private func messageBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(ninjaHex: 0xFF6B6B))
                .padding(.top, 1)
            Text(verbatim: text)
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 0)
            Button {
                actionMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.62))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Dismiss"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color(ninjaHex: 0xFF6B6B).opacity(0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color(ninjaHex: 0xFF6B6B).opacity(0.28), lineWidth: 1)
        )
        .accessibilityIdentifier("ports.banner")
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            if let backAction {
                NinjaBackButton(action: backAction)
            }
            VStack(alignment: .leading, spacing: 5) {
                NinjaPageTitle("Ports")
                Text("See which local TCP and UDP ports are in use right now.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            HStack(spacing: 7) {
                Circle()
                    .fill(service.uniquePortCount > 0 ? emerald : Color.white.opacity(0.4))
                    .frame(width: 7, height: 7)
                    .shadow(color: service.uniquePortCount > 0 ? emerald.opacity(0.75) : .clear, radius: 3)
                    .accessibilityHidden(true)
                Text(verbatim: "\(service.uniquePortCount)")
                    .font(.system(size: 12.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                Text(service.uniquePortCount == 1 ? "port in use" : "ports in use")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.78))
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .ninjaGlass(in: Capsule(), tier: .pill, tint: service.uniquePortCount > 0 ? tint : nil)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("ports.countPill")

            Button {
                service.refresh()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(service.isRefreshing ? 360 : 0))
                        .animation(
                            service.isRefreshing && motionEnabled
                                ? .linear(duration: 0.8).repeatForever(autoreverses: false)
                                : nil,
                            value: service.isRefreshing
                        )
                    Text("Refresh")
                }
            }
            .buttonStyle(.ninjaSecondary)
            .disabled(service.isRefreshing)
            .accessibilityIdentifier("ports.refresh")
        }
    }

    // MARK: Summary

    private var summaryCard: some View {
        HStack(spacing: 0) {
            statTile(
                title: "Open ports",
                value: service.uniquePortCount,
                icon: "number",
                tint: tint,
                identifier: "ports.stat.total"
            )
            statDivider
            statTile(
                title: "Listening TCP",
                value: service.tcpCount,
                icon: "arrow.up.right",
                tint: cyan,
                identifier: "ports.stat.tcp"
            )
            statDivider
            statTile(
                title: "Bound UDP",
                value: service.udpCount,
                icon: "dot.radiowaves.left.and.right",
                tint: pink,
                identifier: "ports.stat.udp"
            )
            statDivider
            statTile(
                title: "Processes",
                value: service.processCount,
                icon: "app.dashed",
                tint: violet,
                identifier: "ports.stat.processes"
            )
        }
        .padding(.vertical, 14)
        .ninjaGlass(cornerRadius: 18, tier: .card, tint: tint)
        .accessibilityElement(children: .contain)
    }

    private var statDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.09))
            .frame(width: 1, height: 34)
            .accessibilityHidden(true)
    }

    private func statTile(title: LocalizedStringKey, value: Int, icon: String, tint: Color, identifier: String) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(tint.opacity(0.16))
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 32, height: 32)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: "\(value)")
                    .font(.system(size: 19, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.58))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: "\(value)"))
        .accessibilityIdentifier(identifier)
    }

    // MARK: Ports list

    private var portsCard: some View {
        let matching = filtered
        let total = service.bindings.count
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Open ports")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(portsSubtitle(total: total))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("ports.subtitle")
                }
                Spacer(minLength: 10)
                NinjaExpandableSearch(
                    text: $search,
                    placeholder: "Search ports, processes or addresses",
                    fieldIdentifier: "ports.search",
                    buttonIdentifier: "ports.searchButton",
                    width: 270,
                    height: 32
                )
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)

            Rectangle().fill(NinjaTheme.hairline).frame(height: 1)

            HStack(spacing: 6) {
                ForEach(PortsFilter.allCases) { option in
                    Button {
                        withAnimation(motionEnabled ? MotionTokens.snappy : nil) { filter = option }
                    } label: {
                        Text(LocalizedStringKey(option.rawValue))
                            .font(.system(size: 11, weight: filter == option ? .semibold : .medium))
                            .foregroundStyle(.white.opacity(filter == option ? 0.95 : 0.58))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(filter == option ? 0.16 : 0.05), in: Capsule())
                            .overlay(
                                Capsule().strokeBorder(
                                    Color.white.opacity(filter == option ? 0.34 : 0.08),
                                    lineWidth: 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ports.filter.\(option.rawValue.lowercased())")
                }
                Spacer(minLength: 8)
                if service.isRefreshing {
                    ProgressView().controlSize(.mini)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            if matching.isEmpty {
                emptyState(total: total)
            } else {
                Rectangle().fill(NinjaTheme.hairline).frame(height: 1)
                columnHeader
                Rectangle().fill(NinjaTheme.hairline).frame(height: 1)
                LazyVStack(spacing: 0) {
                    ForEach(Array(matching.prefix(250).enumerated()), id: \.element.id) { index, binding in
                        portRow(binding)
                        if index < min(matching.count, 250) - 1 {
                            Rectangle().fill(NinjaTheme.hairline).frame(height: 1).padding(.leading, 16)
                        }
                    }
                }
                if matching.count > 250 {
                    Text(verbatim: "Showing the first 250 of \(matching.count) matching sockets. Use search or a filter to narrow the list.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
            }
        }
        .ninjaGlass(cornerRadius: 18, tier: .card)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ports.listCard")
    }

    private func portsSubtitle(total: Int) -> String {
        if service.isRefreshing && total == 0 { return String(localized: "Scanning open ports…") }
        let updated: String
        if let last = service.lastRefresh {
            updated = " · \(String(localized: "Updated")) \(last.formatted(date: .omitted, time: .standard))"
        } else {
            updated = ""
        }
        return "\(total) socket\(total == 1 ? "" : "s") · refreshes every 3 seconds\(updated)"
    }

    private var columnHeader: some View {
        HStack(spacing: 10) {
            Text("Port")
                .frame(width: 62, alignment: .leading)
            Text("Protocol")
                .frame(width: 52, alignment: .leading)
            Text("Address")
                .frame(width: 170, alignment: .leading)
            Text("Process")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("PID")
                .frame(width: 54, alignment: .trailing)
            Text("Close")
                .frame(width: 58, alignment: .trailing)
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(.white.opacity(0.46))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .accessibilityHidden(true)
    }

    private func portRow(_ binding: NinjaPortBinding) -> some View {
        let transportTint = binding.transport == .tcp ? cyan : pink
        return HStack(spacing: 10) {
            Text(verbatim: "\(binding.port)")
                .font(.system(size: 13.5, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 62, alignment: .leading)

            Text(binding.transport.rawValue)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(transportTint)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(transportTint.opacity(0.15), in: Capsule())
                .overlay(Capsule().strokeBorder(transportTint.opacity(0.30), lineWidth: 0.8))
                .frame(width: 52, alignment: .leading)

            addressCell(binding)
                .frame(width: 170, alignment: .leading)

            Text(verbatim: binding.processName)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.94))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(verbatim: "\(binding.pid)")
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(.white.opacity(0.56))
                .frame(width: 54, alignment: .trailing)

            Button {
                bindingPendingClose = binding
            } label: {
                Text("Close")
            }
            .buttonStyle(NinjaButtonStyle(kind: .ghost, fixedHeight: 26, fontSize: 11))
            .disabled(binding.pid == getpid())
            .help(Text(verbatim: "Close port \(binding.port)"))
            .accessibilityLabel(Text(verbatim: "Close port \(binding.port)"))
            .accessibilityIdentifier("ports.close.\(binding.port).\(binding.transport.rawValue.lowercased()).\(binding.pid).\(binding.family.lowercased())")
            .frame(width: 58, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ports.row.\(binding.port).\(binding.transport.rawValue.lowercased()).\(binding.pid).\(binding.family.lowercased()).\(binding.address.replacingOccurrences(of: ":", with: "-"))")
    }

    @ViewBuilder
    private func addressCell(_ binding: NinjaPortBinding) -> some View {
        let familyTag = Text(verbatim: binding.family)
            .font(.system(size: 8.5, weight: .semibold))
            .foregroundStyle(.white.opacity(0.42))
            .padding(.horizontal, 4)
            .padding(.vertical, 1.5)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 4, style: .continuous))

        if let url = NinjaPortURLBuilder.browserURL(for: binding) {
            Link(destination: url) {
                HStack(spacing: 5) {
                    Text(verbatim: binding.address)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(tint)
                        .underline()
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(tint.opacity(0.85))
                        .accessibilityHidden(true)
                    familyTag
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(Text("Open in browser"))
            .accessibilityLabel(Text(verbatim: "Open \(binding.address):\(binding.port) in browser"))
            .accessibilityIdentifier("ports.browser.\(binding.port).\(binding.transport.rawValue.lowercased()).\(binding.pid).\(binding.family.lowercased())")
        } else {
            HStack(spacing: 5) {
                Text(verbatim: binding.address)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.82))
                    .lineLimit(1)
                    .truncationMode(.middle)
                familyTag
            }
        }
    }

    private func emptyState(total: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if total == 0 {
                if service.hasLoaded {
                    Label("No open ports right now", systemImage: "checkmark.circle")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                    Text("Start a local server and it will show up here within a few seconds.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Scanning open ports…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("No ports match this view")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                Text("Try another search or filter.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 20)
        .accessibilityIdentifier("ports.empty")
    }

    private var footnote: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "info.circle")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .padding(.top, 1)
            Text("Ports are read with macOS lsof. Ports owned by other users or system processes may not be listed.")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.5))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ports.footnote")
    }
}
