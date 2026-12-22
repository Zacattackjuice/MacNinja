import AppKit
import SwiftUI
import UserNotifications

// MARK: - Schedule (MacNinja My Tools page)
//
// Scheduled Smart Scans moved out of Settings into their own My Tools page.
// Drives the same SchedulerService / ScheduleConfig as before; presentation
// only, with the page's amber palette tinting its switches and pickers.

struct NinjaScheduleView: View {
    @ObservedObject var scheduler: SchedulerService
    @Environment(\.ninjaBackAction) private var backAction
    @Environment(\.interfaceMotionEnabled) private var motionEnabled
    @State private var notificationStatus: UNAuthorizationStatus?
    @State private var notificationError: String?

    private var pageTint: Color { Color(ninjaHex: NinjaPalette.amber.iconHex) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header

                VStack(spacing: 0) {
                    HStack(alignment: .center, spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Enable scheduled scanning")
                                .font(.system(size: 13.5, weight: .semibold))
                            Text("Automatic Scanning")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 12)
                        Toggle("", isOn: Binding(
                            get: { scheduler.config.isEnabled },
                            set: { scheduler.toggleEnabled($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(Text("Enable scheduled scanning"))
                        .accessibilityIdentifier("schedule.enabled")
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 13)

                    if scheduler.config.isEnabled {
                        rowDivider

                        HStack(spacing: 14) {
                            Text("Scan interval")
                                .font(.system(size: 13.5, weight: .medium))
                            Spacer(minLength: 12)
                            Picker("Scan interval", selection: Binding(
                                get: { scheduler.config.interval },
                                set: { scheduler.updateSchedule(interval: $0) }
                            )) {
                                ForEach(ScheduleInterval.allCases) { interval in
                                    Text(LocalizedStringKey(interval.rawValue)).tag(interval)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .tint(NinjaTheme.controlGrey)
                            .frame(width: 190)
                            .accessibilityIdentifier("schedule.interval")
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)

                        rowDivider

                        HStack(alignment: .center, spacing: 14) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Auto-clean after scan")
                                    .font(.system(size: 13.5, weight: .semibold))
                                Text(String(format: String(localized: "Auto-clean can permanently remove files when eligible items reach %@. Trash stays for manual review."),
                                            ByteCountFormatter.string(fromByteCount: scheduler.config.minimumCleanSize, countStyle: .file)))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 12)
                            Toggle("", isOn: $scheduler.config.autoClean)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .accessibilityLabel(Text("Auto-clean after scan"))
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 13)

                        rowDivider

                        HStack(alignment: .center, spacing: 14) {
                            Text("Notify on completion")
                                .font(.system(size: 13.5, weight: .semibold))
                            Spacer(minLength: 12)
                            Toggle("", isOn: $scheduler.config.notifyOnCompletion)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .accessibilityLabel(Text("Notify on completion"))
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 13)

                        if scheduler.config.notifyOnCompletion {
                            rowDivider
                            notificationControls
                                .padding(.horizontal, 18)
                                .padding(.vertical, 11)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .ninjaGlass(cornerRadius: 18, tier: .card)

                if scheduler.config.isEnabled || scheduler.config.lastRunDate != nil {
                    statusCard
                }

                Text("Scheduled scans run while PureMac is open. An unfinished review waits for you.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
            .frame(maxWidth: 780, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .tint(pageTint)
        .navigationTitle("Schedule")
        .animation(motionEnabled ? .easeInOut(duration: 0.22) : nil, value: scheduler.config.isEnabled)
        .task(id: scheduler.config.isEnabled && scheduler.config.notifyOnCompletion) {
            await refreshNotificationStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await refreshNotificationStatus() }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            if let backAction {
                NinjaBackButton(action: backAction)
            }
            VStack(alignment: .leading, spacing: 4) {
                NinjaPageTitle("Schedule")
                Text("Run Smart Scans automatically on a schedule.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
        }
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(NinjaTheme.hairline)
            .frame(height: 1)
            .padding(.leading, 18)
    }

    private var statusCard: some View {
        VStack(spacing: 0) {
            if scheduler.config.isEnabled {
                HStack(spacing: 10) {
                    Label("Next run", systemImage: "calendar.badge.clock")
                        .font(.system(size: 13, weight: .medium))
                    Spacer(minLength: 12)
                    nextRunStatus
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("schedule.next")
                rowDivider
            }
            HStack(spacing: 10) {
                Label("Last completed scan", systemImage: "clock.fill")
                    .font(.system(size: 13, weight: .medium))
                Spacer(minLength: 12)
                if let last = scheduler.config.lastRunDate {
                    Text(last.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 12.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    Text("Never")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .ninjaGlass(cornerRadius: 18, tier: .card)
    }

    @ViewBuilder
    private var nextRunStatus: some View {
        if scheduler.isRunning {
            Label("In progress", systemImage: "magnifyingglass")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(pageTint)
        } else if scheduler.isDeferred {
            Label("Waiting for the current operation or review", systemImage: "pause.circle.fill")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
        } else if let next = scheduler.config.nextRunDate {
            Text(next.formatted(date: .abbreviated, time: .shortened))
                .font(.system(size: 12.5).monospacedDigit())
                .foregroundStyle(.secondary)
        } else {
            Text("Not scheduled")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var notificationControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            if notificationStatus == .notDetermined {
                HStack {
                    Spacer(minLength: 0)
                    Button("Allow notifications") {
                        Task {
                            do {
                                _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                                notificationError = nil
                                await refreshNotificationStatus()
                            } catch {
                                notificationError = error.localizedDescription
                            }
                        }
                    }
                    .buttonStyle(.ninjaSecondary)
                }
            } else if notificationStatus == .denied {
                HStack {
                    Spacer(minLength: 0)
                    if let settings = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                        Link("Open Notification Settings", destination: settings)
                            .buttonStyle(.plain)
                            .foregroundStyle(.white.opacity(0.86))
                            .underline()
                    }
                }
            }
            if let notificationError {
                Text(notificationError)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func refreshNotificationStatus() async {
        guard scheduler.config.isEnabled && scheduler.config.notifyOnCompletion else { return }
        notificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
}
