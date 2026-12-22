import AppKit
import Combine
import Foundation

// MARK: - Background attention monitor (MacNinja)
//
// Runs while MacNinja is open (including tray-only background mode) and
// publishes items for the tray's "Needs attention" card while sending local
// notifications for:
//   • downloaded apps waiting for manual Gatekeeper approval
//   • a scheduled Smart Scan / clean coming due
//   • storage crossing 25% usage milestones
//   • memory use above 75%
//   • newly opened TCP/UDP ports
//
// SystemMonitor owns sampling for memory/disk; the lightweight 5-second timer
// only runs the schedule check and rotates the slower port/security scans.

@MainActor
final class NinjaAttentionCenter: ObservableObject {
    static let shared = NinjaAttentionCenter()

    @Published private(set) var blockedApps: [NinjaBlockedApp] = []

    private enum Keys {
        static let storageMilestone = "ninja.attention.storageMilestone"
        static let memoryAbove = "ninja.attention.memoryAbove"
        static let memoryLastNotified = "ninja.attention.memoryLastNotified"
        static let scheduleNotifiedDue = "ninja.attention.scheduleNotifiedDue"
        static let notifiedSecurityPaths = "ninja.attention.notifiedSecurityPaths"
    }

    private let defaults: UserDefaults
    private let monitor: SystemMonitor
    private let monitorOwner = UUID()

    private var timer: Timer?
    private var tickCount = 0
    private var cancellables: Set<AnyCancellable> = []
    private var isRunning = false
    private var portsScanTask: Task<Void, Never>?
    private var securityScanTask: Task<Void, Never>?
    private var previousPortKeys: Set<String>?
    private var securityCache: [String: (cacheKey: String, blocked: Bool)] = [:]

    private var lastStorageMilestone: Int
    private var memoryRule: NinjaMemoryAlertRule
    private var lastNotifiedDue: Double
    private var notifiedSecurityPaths: Set<String>

    init(defaults: UserDefaults = .standard, monitor: SystemMonitor = .shared) {
        self.defaults = defaults
        self.monitor = monitor
        self.lastStorageMilestone = defaults.integer(forKey: Keys.storageMilestone)
        let lastMemory = defaults.double(forKey: Keys.memoryLastNotified)
        self.memoryRule = NinjaMemoryAlertRule(
            isAbove: defaults.bool(forKey: Keys.memoryAbove),
            lastNotified: lastMemory > 0 ? Date(timeIntervalSince1970: lastMemory) : nil
        )
        self.lastNotifiedDue = defaults.double(forKey: Keys.scheduleNotifiedDue)
        self.notifiedSecurityPaths = Set(defaults.stringArray(forKey: Keys.notifiedSecurityPaths) ?? [])
    }

    // MARK: Lifecycle

    func start() {
        guard !isRunning else { return }
        isRunning = true
        bindSystemMonitor()
        monitor.start(owner: monitorOwner, interval: 15.0)
        evaluateSystemSample()
        runScheduleCheck()
        scanPorts()
        scanSecurity()
        Task { _ = await NinjaNotifier.requestAuthorization() }

        let timer = Timer(timeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        isRunning = false
        timer?.invalidate()
        timer = nil
        monitor.stop(owner: monitorOwner)
        portsScanTask?.cancel()
        portsScanTask = nil
        securityScanTask?.cancel()
        securityScanTask = nil
    }

    private func tick() {
        tickCount += 1
        runScheduleCheck()
        if tickCount % 2 == 0 {
            scanPorts()
        }
        if tickCount % 12 == 0 {
            scanSecurity()
        }
    }

    /// Called when the tray opens so fresh Gatekeeper results appear without
    /// waiting for the next 60-second security scan.
    func refreshSecurityNow() {
        scanSecurity()
    }

    // MARK: System monitor (storage + memory)

    private func bindSystemMonitor() {
        Publishers.CombineLatest4(
            monitor.$memoryUsed,
            monitor.$memoryTotal,
            monitor.$diskUsed,
            monitor.$diskTotal
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.evaluateSystemSample()
        }
        .store(in: &cancellables)
    }

    private func evaluateSystemSample() {
        guard isRunning else { return }
        let now = Date()

        if monitor.diskTotal > 0 {
            let fraction = Double(monitor.diskUsed) / Double(monitor.diskTotal)
            let result = NinjaStorageMilestones.evaluate(usedFraction: fraction, lastNotified: lastStorageMilestone)
            if result.lastNotified != lastStorageMilestone {
                lastStorageMilestone = result.lastNotified
                defaults.set(lastStorageMilestone, forKey: Keys.storageMilestone)
            }
            if let milestone = result.notify {
                let used = ByteCountFormatter.string(fromByteCount: monitor.diskUsed, countStyle: .file)
                let total = ByteCountFormatter.string(fromByteCount: monitor.diskTotal, countStyle: .file)
                post(
                    .storage,
                    identifier: "ninja.storage.\(milestone).\(Int(now.timeIntervalSince1970))",
                    title: "Storage is \(milestone)% full",
                    body: "\(used) of \(total) is in use. Open MacNinja to free up space."
                )
            }
        }

        if monitor.memoryTotal > 0 {
            let fraction = Double(monitor.memoryUsed) / Double(monitor.memoryTotal)
            let shouldNotify = memoryRule.evaluate(fraction: fraction, now: now)
            if defaults.bool(forKey: Keys.memoryAbove) != memoryRule.isAbove {
                defaults.set(memoryRule.isAbove, forKey: Keys.memoryAbove)
            }
            if let last = memoryRule.lastNotified {
                let timestamp = last.timeIntervalSince1970
                if defaults.double(forKey: Keys.memoryLastNotified) != timestamp {
                    defaults.set(timestamp, forKey: Keys.memoryLastNotified)
                }
            }
            if shouldNotify {
                let percent = Int((min(1, max(0, fraction)) * 100).rounded())
                let used = ByteCountFormatter.string(fromByteCount: monitor.memoryUsed, countStyle: .memory)
                let total = ByteCountFormatter.string(fromByteCount: monitor.memoryTotal, countStyle: .memory)
                post(
                    .memory,
                    identifier: "ninja.memory.\(Int(now.timeIntervalSince1970))",
                    title: "Memory is above 75%",
                    body: "Memory is at \(percent)% (\(used) of \(total)). You can reduce memory usage in MacNinja by quitting apps using the most memory."
                )
            }
        }
    }

    // MARK: Scheduled clean due

    private func runScheduleCheck() {
        let schedule = NinjaTraySchedule.load(defaults: defaults)
        guard let due = NinjaScheduleDueRule.dueDate(schedule: schedule, now: Date()) else { return }
        let timestamp = due.timeIntervalSince1970
        guard abs(lastNotifiedDue - timestamp) > 0.5 else { return }
        lastNotifiedDue = timestamp
        defaults.set(timestamp, forKey: Keys.scheduleNotifiedDue)
        post(
            .schedule,
            identifier: "ninja.schedule.due.\(Int(timestamp))",
            title: "Scheduled clean is due",
            body: "Your scheduled Smart Scan is ready. Open MacNinja to run it or review the schedule."
        )
    }

    // MARK: New ports

    private func scanPorts() {
        guard portsScanTask == nil else { return }
        portsScanTask = Task { [weak self] in
            let scanned = await Task.detached(priority: .utility) {
                NinjaPortsScanner.scan()
            }.value
            guard let self else { return }
            self.portsScanTask = nil
            guard self.isRunning, !Task.isCancelled else { return }
            let newlyOpened = NinjaPortNotificationRule.newlyOpened(previous: self.previousPortKeys, bindings: scanned)
            self.previousPortKeys = NinjaPortNotificationRule.presenceKeys(for: scanned)
            self.notifyNewPorts(newlyOpened)
        }
    }

    private func notifyNewPorts(_ bindings: [NinjaPortBinding]) {
        guard !bindings.isEmpty else { return }
        let title: String
        let body: String
        if bindings.count == 1, let binding = bindings.first {
            title = "New port opened"
            let location = binding.address == "*" ? "" : " on \(binding.address)"
            body = "\(binding.processName) opened \(binding.transport.rawValue) port \(binding.port)\(location)."
        } else {
            title = "\(bindings.count) new ports opened"
            let list = bindings.prefix(4).map { "\($0.port) (\($0.processName))" }.joined(separator: ", ")
            body = bindings.count > 4 ? "\(list), and \(bindings.count - 4) more." : "\(list)."
        }
        post(
            .ports,
            identifier: "ninja.port.new.\(UUID().uuidString)",
            title: title,
            body: body
        )
    }

    // MARK: Manual security acceptance

    private func scanSecurity() {
        guard securityScanTask == nil else { return }
        securityScanTask = Task { [weak self] in
            let candidates = await Task.detached(priority: .utility) {
                NinjaSecurityAttentionScanner.quarantinedApps()
            }.value
            guard let self else { return }
            guard !Task.isCancelled, self.isRunning else {
                self.securityScanTask = nil
                return
            }

            var assessed: [String: Bool] = [:]
            var missing: [NinjaQuarantinedApp] = []
            for candidate in candidates {
                if let cached = self.securityCache[candidate.path], cached.cacheKey == candidate.cacheKey {
                    assessed[candidate.path] = cached.blocked
                } else {
                    missing.append(candidate)
                }
            }
            if !missing.isEmpty {
                let evaluated = await Task.detached(priority: .utility) {
                    missing.map { ($0, NinjaSecurityAttentionScanner.requiresManualSecurityAcceptance(for: $0.url)) }
                }.value
                guard !Task.isCancelled else {
                    self.securityScanTask = nil
                    return
                }
                for (candidate, blocked) in evaluated {
                    self.securityCache[candidate.path] = (candidate.cacheKey, blocked)
                    assessed[candidate.path] = blocked
                }
            }
            let livePaths = Set(candidates.map(\.path))
            self.securityCache = self.securityCache.filter { livePaths.contains($0.key) }
            self.securityScanTask = nil
            guard self.isRunning else { return }

            let blocked = candidates
                .filter { assessed[$0.path] == true }
                .map { NinjaBlockedApp(path: $0.path, name: $0.name) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            self.blockedApps = blocked
            self.notifyNewSecurityItems(blocked)
        }
    }

    private func notifyNewSecurityItems(_ blocked: [NinjaBlockedApp]) {
        let currentPaths = Set(blocked.map(\.path))
        for app in blocked where !notifiedSecurityPaths.contains(app.path) {
            post(
                .security,
                identifier: "ninja.security.\(UUID().uuidString)",
                title: "App needs security approval",
                body: "\(app.name) requires approval in System Settings → Privacy & Security → Security."
            )
        }
        if notifiedSecurityPaths != currentPaths {
            notifiedSecurityPaths = currentPaths
            defaults.set(Array(currentPaths), forKey: Keys.notifiedSecurityPaths)
        }
    }

    // MARK: Notification delivery

    /// Sends a local notification only when the user has left this kind
    /// enabled in Settings → Notifications. Callers update their detection /
    /// de-duplication state regardless, so unmuting never replays old events.
    private func post(
        _ kind: NinjaNotificationKind,
        identifier: String,
        title: String,
        body: String
    ) {
        guard NinjaNotificationKind.isEnabled(kind, defaults: defaults) else { return }
        NinjaNotifier.post(
            identifier: identifier,
            title: title,
            body: body,
            destination: kind.destination
        )
    }
}
