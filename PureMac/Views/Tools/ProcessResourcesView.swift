import AppKit
import SwiftUI

/// Mounted only while the resource disclosure is open. Sampling also pauses
/// when PureMac is not the foreground application.
struct ProcessResourcesView: View {
    let isActive: Bool
    @StateObject private var monitor = ProcessResourceMonitor()
    private enum ProcessSortColumn: String { case name, cpu, memory }
    @State private var sortColumn: ProcessSortColumn = .cpu
    @State private var sortAscending = false
    @State private var search = ""
    @State private var showAll = false
    @State private var isVisible = false

    var body: some View {
        let matchingConsumers = sortedConsumers(monitor.consumers)
        let visibleConsumers = showAll || !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? matchingConsumers : Array(matchingConsumers.prefix(8))
        return VStack(alignment: .leading, spacing: 12) {
            // Header row: title on the left; Open Activity Monitor and the
            // round expandable search control on the right.
            HStack(spacing: 12) {
                Text("Apps and processes")
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 12)
                Button {
                    openActivityMonitor()
                } label: {
                    Label("Open Activity Monitor", systemImage: "chart.bar.fill")
                }
                .buttonStyle(NinjaButtonStyle(kind: .secondary, fixedHeight: 34))
                .accessibilityIdentifier("performance.openActivityMonitor")

                NinjaExpandableSearch(
                    text: $search,
                    placeholder: "Search apps and processes",
                    fieldIdentifier: "performance.processSearch",
                    buttonIdentifier: "performance.processSearchButton",
                    width: 250,
                    height: 34
                )
            }

            // Pausing keeps the last sample on screen under the notice.
            if !isActive {
                Label("Live updates paused", systemImage: "pause.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            if isActive && monitor.samplingFailed {
                Label("Process information is unavailable. Try Activity Monitor for more detail.", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else if isActive && monitor.consumers.isEmpty && monitor.isWarmingUp {
                HStack(spacing: 9) {
                    ProgressView().controlSize(.small)
                    Text("Measuring apps and processes…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 10)
            } else if visibleConsumers.isEmpty {
                if isActive || !monitor.consumers.isEmpty {
                    Text("No matching apps or processes")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 10)
                }
            } else {
                // Column headers are clickable sort controls: a subtle arrow
                // beside each label shows the active column and direction.
                HStack(spacing: 10) {
                    sortHeader("Name", column: .name)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    sortHeader("CPU", column: .cpu)
                        .frame(width: 92, alignment: .trailing)
                    sortHeader("Memory", column: .memory)
                        .frame(width: 122, alignment: .trailing)
                }

                LazyVStack(spacing: 0) {
                    ForEach(visibleConsumers) { consumer in
                        ProcessResourceRow(consumer: consumer, icon: monitor.icon(for: consumer))
                        if consumer.id != visibleConsumers.last?.id {
                            Divider().padding(.leading, 40)
                        }
                    }
                }

                if matchingConsumers.count > 8 && search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        showAll.toggle()
                    } label: {
                        Text(showAll ? "Show top 8" : "Show all apps and processes")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.ninjaText)
                    .accessibilityIdentifier("performance.showAllProcesses")
                }
            }
        }
        .onAppear {
            isVisible = true
            monitor.setActive(isActive)
        }
        .onDisappear {
            isVisible = false
            monitor.setActive(false)
        }
        .onChange(of: isActive) { active in
            monitor.setActive(isVisible && active)
        }
    }

    private func sortHeader(_ title: LocalizedStringKey, column: ProcessSortColumn) -> some View {
        let active = sortColumn == column
        return Button {
            if active {
                sortAscending.toggle()
            } else {
                sortColumn = column
                sortAscending = column == .name
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: active
                      ? (sortAscending ? "chevron.up" : "chevron.down")
                      : "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white.opacity(active ? 0.78 : 0.30))
                    .accessibilityHidden(true)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.white.opacity(active ? 0.88 : 0.56))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(title))
        .accessibilityLabel(Text(title))
        .accessibilityIdentifier("performance.processSort.\(column.rawValue)")
    }

    /// Filters by name and sorts by the chosen column (Name / CPU / Memory)
    /// in either direction. Defaults: CPU descending, Name ascending.
    private func sortedConsumers(_ consumers: [ProcessResourceConsumer]) -> [ProcessResourceConsumer] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = query.isEmpty ? consumers : consumers.filter { $0.name.localizedStandardContains(query) }
        return filtered.sorted { lhs, rhs in
            switch sortColumn {
            case .name:
                let order = lhs.name.localizedStandardCompare(rhs.name)
                if order != .orderedSame {
                    return sortAscending ? order == .orderedAscending : order == .orderedDescending
                }
            case .cpu:
                let left = lhs.cpuFraction ?? -1
                let right = rhs.cpuFraction ?? -1
                if left != right { return sortAscending ? left < right : left > right }
                if lhs.residentBytes != rhs.residentBytes {
                    return sortAscending ? lhs.residentBytes < rhs.residentBytes : lhs.residentBytes > rhs.residentBytes
                }
            case .memory:
                if lhs.residentBytes != rhs.residentBytes {
                    return sortAscending ? lhs.residentBytes < rhs.residentBytes : lhs.residentBytes > rhs.residentBytes
                }
                let left = lhs.cpuFraction ?? -1
                let right = rhs.cpuFraction ?? -1
                if left != right { return sortAscending ? left < right : left > right }
            }
            let order = lhs.name.localizedStandardCompare(rhs.name)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.id < rhs.id
        }
    }

    private func openActivityMonitor() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
    }
}

private struct ProcessResourceRow: View {
    let consumer: ProcessResourceConsumer
    let icon: NSImage?
    private let memoryTotal = ProcessInfo.processInfo.physicalMemory

    var body: some View {
        HStack(spacing: 10) {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 30, height: 30)
                    .accessibilityHidden(true)
            } else {
                ToolSymbol(systemName: "gearshape.2.fill", tint: .secondary, size: 30)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(consumer.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Group {
                    if consumer.processCount == 1 {
                        Text("1 process")
                    } else {
                        Text("\(consumer.processCount) processes")
                    }
                }
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            }
            .help(consumer.applicationPath ?? consumer.name)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 5) {
                Text(cpuText)
                    .monospacedDigit()
                    .help(consumer.cpuIsPartial && consumer.cpuFraction != nil
                          ? String(localized: "Some of this app's processes have no CPU reading yet, so this total is partial.") : "")
                ProgressView(value: consumer.cpuFraction ?? 0)
                    .tint(Tint.accent)
                    .accessibilityHidden(true)
            }
            .frame(width: 92)
            VStack(alignment: .trailing, spacing: 5) {
                Text(ByteCountFormatter.string(fromByteCount: Int64(clamping: consumer.residentBytes), countStyle: .memory))
                    .monospacedDigit()
                ProgressView(value: memoryTotal > 0 ? min(1, Double(consumer.residentBytes) / Double(memoryTotal)) : 0)
                    .tint(Tint.purple)
                    .accessibilityHidden(true)
            }
            .frame(width: 122)
        }
        .font(.system(size: 11.5, weight: .medium, design: .rounded))
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    /// A trailing plus marks a group whose CPU is the sum of its measured members only.
    private var cpuText: String {
        guard let cpu = consumer.cpuFraction else { return "—" }
        let value = cpu.formatted(.percent.precision(.fractionLength(1)))
        return consumer.cpuIsPartial ? value + "+" : value
    }
}
