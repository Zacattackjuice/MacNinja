import AppKit
import Combine
import Darwin
import Foundation
import IOKit
import IOKit.ps
import SystemConfiguration

// MARK: - Tray telemetry models (pure parsing lives here so it is testable)

struct NinjaBatteryInfo: Equatable, Sendable {
    var hasBattery = false
    var percent = 0
    var isCharging = false
    var isCharged = false
    var isPluggedIn = false
    var minutesRemaining: Int?
    var cycleCount: Int?
    var designCapacitymAh: Int?
    var maxCapacitymAh: Int?
    var healthPercent: Int?
    var permanentFailure = false

    /// "Good" / "Service Recommended" following Apple's 80% threshold, with the
    /// IOKit failure flag taking precedence.
    var conditionLabel: String {
        guard hasBattery else { return "No battery" }
        if permanentFailure { return "Service Recommended" }
        if let health = healthPercent, health < 80 { return "Service Recommended" }
        return "Good"
    }

    var healthDetail: String {
        guard hasBattery else { return "Runs on wall power" }
        var parts: [String] = []
        if let healthPercent { parts.append("\(healthPercent)% capacity") }
        if let cycleCount { parts.append("\(cycleCount) cycle\(cycleCount == 1 ? "" : "s")") }
        return parts.isEmpty ? conditionLabel : parts.joined(separator: " · ")
    }
}

enum NinjaBatteryReader {
    static func read() -> NinjaBatteryInfo {
        parse(powerSource: readPowerSource(), registry: readRegistry())
    }

    static func parse(powerSource: [String: Any]?, registry: [String: Any]?) -> NinjaBatteryInfo {
        var info = NinjaBatteryInfo()
        if let registry {
            let design = intValue(registry["DesignCapacity"])
            let rawMax = intValue(registry["AppleRawMaxCapacity"]) ?? intValue(registry["NominalChargeCapacity"])
            info.cycleCount = intValue(registry["CycleCount"])
            info.designCapacitymAh = design
            info.maxCapacitymAh = rawMax
            info.permanentFailure = (intValue(registry["PermanentFailureStatus"]) ?? 0) != 0
            if let design, design > 0, let rawMax, rawMax > 0 {
                info.healthPercent = min(100, Int((Double(rawMax) / Double(design) * 100).rounded()))
            }
        }
        guard let powerSource else { return info }
        let current = intValue(powerSource[kIOPSCurrentCapacityKey as String])
        let maxCapacity = intValue(powerSource[kIOPSMaxCapacityKey as String]) ?? 100
        guard current != nil || (powerSource[kIOPSTypeKey as String] as? String) == kIOPSInternalBatteryType else {
            return info
        }
        info.hasBattery = true
        let rawPercent = maxCapacity > 0 ? Double(current ?? 0) / Double(maxCapacity) * 100 : Double(current ?? 0)
        info.percent = min(100, max(0, Int(rawPercent.rounded())))
        info.isCharging = boolValue(powerSource[kIOPSIsChargingKey as String]) ?? false
        info.isCharged = boolValue(powerSource[kIOPSIsChargedKey as String]) ?? false
        let state = powerSource[kIOPSPowerSourceStateKey as String] as? String
        info.isPluggedIn = state == kIOPSACPowerValue as String
        if info.isCharging {
            let minutes = intValue(powerSource[kIOPSTimeToFullChargeKey as String])
            info.minutesRemaining = minutes.flatMap { $0 > 0 ? $0 : nil }
        } else if !info.isPluggedIn {
            let minutes = intValue(powerSource[kIOPSTimeToEmptyKey as String])
            info.minutesRemaining = minutes.flatMap { $0 > 0 ? $0 : nil }
        }
        if !info.permanentFailure {
            if let condition = powerSource[kIOPSBatteryHealthConditionKey as String] as? String,
               !condition.isEmpty, condition.lowercased() != "good" {
                // IOPS reports conditions like "Service Battery"; keep the
                // numeric health percentage as the primary signal.
                info.permanentFailure = condition.lowercased().contains("service") || condition.lowercased().contains("replace")
            }
        }
        if info.healthPercent == nil {
            if let health = powerSource[kIOPSBatteryHealthKey as String] as? String {
                if health.lowercased().contains("poor") || health.lowercased().contains("replace") {
                    info.permanentFailure = true
                }
            }
        }
        return info
    }

    private static func readPowerSource() -> [String: Any]? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return nil }
        let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [AnyObject] ?? []
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any] else { continue }
            if (desc[kIOPSTypeKey as String] as? String) == kIOPSInternalBatteryType || desc[kIOPSCurrentCapacityKey as String] != nil {
                return desc
            }
        }
        return nil
    }

    private static func readRegistry() -> [String: Any]? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = properties?.takeRetainedValue() as? [String: Any] else { return nil }
        return dict
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let int = value as? Int { return int }
        return nil
    }

    private static func boolValue(_ value: Any?) -> Bool? {
        if let number = value as? NSNumber { return number.boolValue }
        if let bool = value as? Bool { return bool }
        return nil
    }
}

// MARK: Network rate sampling

struct NinjaNetworkCounters: Equatable, Sendable {
    var interface: String
    var received: UInt32
    var sent: UInt32
}

struct NinjaNetworkRate: Equatable, Sendable {
    var available: Bool
    var interface: String
    var downloadBytesPerSecond: Double
    var uploadBytesPerSecond: Double
}

enum NinjaNetworkSampler {
    static func primaryInterface() -> String {
        guard let store = SCDynamicStoreCreate(nil, "com.macninja.tray" as CFString, nil, nil),
              let value = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
              let interface = value["PrimaryInterface"] as? String, !interface.isEmpty else {
            return "en0"
        }
        return interface
    }

    /// `getifaddrs` exposes 32-bit interface counters (`if_data`). We keep
    /// them as UInt32 and unwrap resets with `wrapDelta` at sampling time.
    static func counters(interface: String) -> NinjaNetworkCounters? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return nil }
        defer { freeifaddrs(first) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let pointer = cursor {
            let entry = pointer.pointee
            if let address = entry.ifa_addr, Int32(address.pointee.sa_family) == AF_LINK,
               let name = entry.ifa_name, String(cString: name) == interface,
               let dataPointer = entry.ifa_data {
                let data = dataPointer.assumingMemoryBound(to: if_data.self).pointee
                return NinjaNetworkCounters(interface: interface, received: data.ifi_ibytes, sent: data.ifi_obytes)
            }
            cursor = entry.ifa_next
        }
        return nil
    }

    /// Difference between two 32-bit interface counters, tolerating a wrap.
    static func wrapDelta(previous: UInt32, current: UInt32) -> UInt64 {
        if current >= previous { return UInt64(current - previous) }
        return UInt64(UInt32.max - previous) + UInt64(current) + 1
    }

    static func rate(previous: NinjaNetworkCounters?, current: NinjaNetworkCounters, elapsed: TimeInterval) -> NinjaNetworkRate {
        guard let previous, previous.interface == current.interface, elapsed > 0.01 else {
            return NinjaNetworkRate(available: true, interface: current.interface, downloadBytesPerSecond: 0, uploadBytesPerSecond: 0)
        }
        let down = Double(wrapDelta(previous: previous.received, current: current.received)) / elapsed
        let up = Double(wrapDelta(previous: previous.sent, current: current.sent)) / elapsed
        return NinjaNetworkRate(available: true, interface: current.interface,
                                downloadBytesPerSecond: down, uploadBytesPerSecond: up)
    }

    /// Current IPv4 address of the primary interface (shown as secondary info).
    static func ipv4Address(interface: String) -> String? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return nil }
        defer { freeifaddrs(first) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let pointer = cursor {
            let entry = pointer.pointee
            if let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
               let name = entry.ifa_name, String(cString: name) == interface {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    return String(cString: host)
                }
            }
            cursor = entry.ifa_next
        }
        return nil
    }
}

// MARK: Schedule summary (reads the same defaults SchedulerService writes)

struct NinjaTraySchedule: Equatable, Sendable {
    var isEnabled = false
    var intervalTitle = "Daily"
    var nextRun: Date?
    var lastRun: Date?

    static let configKey = "PureMac.ScheduleConfig"
    static let consentKey = "PureMac.ScheduleEnabledByUser"
    static let onboardingKey = "PureMac.OnboardingComplete"

    static func load(defaults: UserDefaults = .standard) -> NinjaTraySchedule {
        guard let data = defaults.data(forKey: configKey),
              let config = try? JSONDecoder().decode(ScheduleConfig.self, from: data) else {
            return NinjaTraySchedule()
        }
        let consent = defaults.object(forKey: consentKey) as? Bool
        let onboarding = defaults.bool(forKey: onboardingKey)
        let enabled = config.isEnabled && (consent ?? onboarding)
        return NinjaTraySchedule(
            isEnabled: enabled,
            intervalTitle: config.interval.rawValue,
            nextRun: enabled ? config.nextRunDate : nil,
            lastRun: config.lastRunDate
        )
    }
}

// MARK: Health score

struct NinjaTrayHealth: Equatable, Sendable {
    enum Level: String, Sendable {
        case excellent, good, fair, attention
    }

    let score: Int
    let level: Level

    var title: String {
        switch level {
        case .excellent: return "Excellent"
        case .good: return "Good"
        case .fair: return "Fair"
        case .attention: return "Needs attention"
        }
    }

    /// Weighted 0…100 score: storage headroom, memory pressure, battery
    /// health/charge and CPU load. Every component is optional so missing
    /// hardware (e.g. a desktop Mac with no battery) simply doesn't penalise.
    static func evaluate(
        diskFreeFraction: Double?,
        memoryUsedFraction: Double?,
        battery: NinjaBatteryInfo,
        cpuUsage: Double
    ) -> NinjaTrayHealth {
        var penalty = 0.0
        if let free = diskFreeFraction {
            let clamped = min(1, max(0, free))
            if clamped < 0.20 {
                penalty += ((0.20 - clamped) / 0.20) * 32
            }
        }
        if let memory = memoryUsedFraction {
            let clamped = min(1, max(0, memory))
            if clamped > 0.65 {
                penalty += ((clamped - 0.65) / 0.35) * 24
            }
        }
        if battery.hasBattery {
            if battery.permanentFailure {
                penalty += 22
            } else if let health = battery.healthPercent, health < 80 {
                penalty += (Double(80 - max(health, 0)) / 80.0) * 22
            }
            if !battery.isPluggedIn, battery.percent < 15 {
                penalty += 6
            }
        }
        let cpu = min(1, max(0, cpuUsage))
        if cpu > 0.70 {
            penalty += ((cpu - 0.70) / 0.30) * 10
        }
        let score = max(0, min(100, Int((100 - penalty).rounded())))
        let level: Level
        switch score {
        case 85...: level = .excellent
        case 70..<85: level = .good
        case 50..<70: level = .fair
        default: level = .attention
        }
        return NinjaTrayHealth(score: score, level: level)
    }
}

// MARK: Formatting

enum NinjaTrayFormat {
    static func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, value), countStyle: .memory)
    }

    static func rate(bytesPerSecond: Double) -> String {
        guard bytesPerSecond.isFinite, bytesPerSecond > 0.5 else { return "0 KB/s" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = bytesPerSecond < 1_000_000 ? [.useKB] : [.useMB, .useGB]
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: Int64(bytesPerSecond)) + "/s"
    }

    /// "1h 49m" / "12m" / "<1m"
    static func duration(minutes: Int) -> String {
        if minutes < 1 { return "<1m" }
        let hours = minutes / 60
        let mins = minutes % 60
        if hours > 0 { return mins > 0 ? "\(hours)h \(mins)m" : "\(hours)h" }
        return "\(mins)m"
    }
}

// MARK: - Telemetry observer (owned by the menu-bar controller / panel)

@MainActor
final class NinjaTrayTelemetry: ObservableObject {
    let monitor: SystemMonitor
    let processMonitor = ProcessResourceMonitor()
    let cpuName: String
    let coreCount: Int

    @Published private(set) var battery = NinjaBatteryInfo()
    @Published private(set) var networkRate: NinjaNetworkRate?
    @Published private(set) var networkAddress: String?
    @Published private(set) var schedule = NinjaTraySchedule()
    @Published private(set) var cpuUsage: Double = 0
    @Published private(set) var memoryUsed: Int64 = 0
    @Published private(set) var memoryTotal: Int64 = 0
    @Published private(set) var diskUsed: Int64 = 0
    @Published private(set) var diskTotal: Int64 = 0
    @Published private(set) var health = NinjaTrayHealth(score: 100, level: .excellent)
    @Published private(set) var topMemoryApps: [ProcessResourceConsumer] = []
    @Published private(set) var lastQuitMessage: String?
    @Published private(set) var ports: [NinjaPortBinding] = []
    @Published private(set) var isLoadingPorts = false

    private let monitorOwner = UUID()
    private var timer: Timer?
    private var previousCounters: NinjaNetworkCounters?
    private var previousNetworkSample: Date?
    private var lastBatterySample = Date.distantPast
    private var lastPortsSample = Date.distantPast
    private var portsTask: Task<Void, Never>?
    private var portsGeneration = 0
    private var cancellables: Set<AnyCancellable> = []
    private var isRunning = false

    init(monitor: SystemMonitor = .shared) {
        self.monitor = monitor
        self.cpuName = Self.chipName()
        self.coreCount = ProcessInfo.processInfo.processorCount
        self.battery = NinjaBatteryReader.read()
        self.memoryTotal = Int64(ProcessInfo.processInfo.physicalMemory)
        syncFromMonitor()
        bindMonitor()
        bindProcesses()
        accountUsage()
    }

    // MARK: Lifecycle

    func start() {
        guard !isRunning else { return }
        isRunning = true
        previousCounters = nil
        previousNetworkSample = nil
        lastBatterySample = .distantPast
        lastPortsSample = .distantPast
        battery = NinjaBatteryReader.read()
        lastBatterySample = Date()
        schedule = NinjaTraySchedule.load()
        samplePorts()
        // Sampling only runs while the tray panel is open; the menu-bar item
        // itself is a static icon and keeps no background CPU timer alive.
        monitor.start(owner: monitorOwner, interval: 1.0)
        syncFromMonitor()
        sampleNetwork()
        processMonitor.setActive(true)
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        isRunning = false
        timer?.invalidate()
        timer = nil
        processMonitor.setActive(false)
        monitor.stop(owner: monitorOwner)
        previousCounters = nil
        previousNetworkSample = nil
        portsTask?.cancel()
        portsTask = nil
        portsGeneration &+= 1
        isLoadingPorts = false
    }

    /// Stops telemetry permanently (controller teardown / tests).
    func shutdown() {
        stop()
        cancellables.removeAll()
        lastQuitMessage = nil
    }

    private func tick() {
        sampleNetwork()
        if Date().timeIntervalSince(lastBatterySample) >= 5 {
            lastBatterySample = Date()
            battery = NinjaBatteryReader.read()
        }
        schedule = NinjaTraySchedule.load()
        if Date().timeIntervalSince(lastPortsSample) >= 5 {
            samplePorts()
        }
        syncFromMonitor()
        accountUsage()
    }

    // MARK: Open ports sampling

    private func samplePorts() {
        lastPortsSample = Date()
        portsGeneration &+= 1
        let generation = portsGeneration
        portsTask?.cancel()
        isLoadingPorts = true
        portsTask = Task { [weak self] in
            let scanned = await Task.detached(priority: .utility) {
                NinjaPortsScanner.scan()
            }.value
            guard !Task.isCancelled, let self, self.portsGeneration == generation else { return }
            self.ports = scanned
            self.isLoadingPorts = false
        }
    }

    // MARK: Bindings

    private func bindMonitor() {
        monitor.$cpuUsage
            .receive(on: RunLoop.main)
            .sink { [weak self] value in
                self?.cpuUsage = value
                self?.accountUsage()
            }
            .store(in: &cancellables)
        monitor.$memoryUsed
            .receive(on: RunLoop.main)
            .sink { [weak self] value in
                self?.memoryUsed = value
                self?.accountUsage()
            }
            .store(in: &cancellables)
        monitor.$memoryTotal
            .receive(on: RunLoop.main)
            .sink { [weak self] value in self?.memoryTotal = value }
            .store(in: &cancellables)
        monitor.$diskUsed
            .receive(on: RunLoop.main)
            .sink { [weak self] value in
                self?.diskUsed = value
                self?.accountUsage()
            }
            .store(in: &cancellables)
        monitor.$diskTotal
            .receive(on: RunLoop.main)
            .sink { [weak self] value in
                self?.diskTotal = value
                self?.accountUsage()
            }
            .store(in: &cancellables)
    }

    private func bindProcesses() {
        processMonitor.$consumers
            .receive(on: RunLoop.main)
            .sink { [weak self] consumers in
                guard let self else { return }
                if self.processMonitor.isWarmingUp && consumers.isEmpty {
                    self.topMemoryApps = []
                    return
                }
                let apps = consumers.filter { $0.applicationPath != nil && $0.residentBytes > 0 }
                self.topMemoryApps = Array(apps.sorted { lhs, rhs in
                    if lhs.residentBytes != rhs.residentBytes { return lhs.residentBytes > rhs.residentBytes }
                    return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                }.prefix(3))
            }
            .store(in: &cancellables)
    }

    private func syncFromMonitor() {
        cpuUsage = monitor.cpuUsage
        memoryUsed = monitor.memoryUsed
        if monitor.memoryTotal > 0 { memoryTotal = monitor.memoryTotal }
        diskUsed = monitor.diskUsed
        diskTotal = monitor.diskTotal
    }

    private func accountUsage() {
        let total = memoryTotal > 0 ? Int64(memoryTotal) : Int64(ProcessInfo.processInfo.physicalMemory)
        let memoryFraction: Double? = total > 0 ? Double(memoryUsed) / Double(total) : nil
        let diskFreeFraction: Double? = diskTotal > 0 ? Double(diskTotal - diskUsed) / Double(diskTotal) : nil
        health = NinjaTrayHealth.evaluate(
            diskFreeFraction: diskFreeFraction,
            memoryUsedFraction: memoryFraction,
            battery: battery,
            cpuUsage: cpuUsage
        )
    }

    private func sampleNetwork() {
        let interface = NinjaNetworkSampler.primaryInterface()
        guard let counters = NinjaNetworkSampler.counters(interface: interface) else {
            previousCounters = nil
            previousNetworkSample = nil
            networkRate = NinjaNetworkRate(available: false, interface: interface, downloadBytesPerSecond: 0, uploadBytesPerSecond: 0)
            networkAddress = nil
            return
        }
        let now = Date()
        if let previous = previousCounters, let last = previousNetworkSample {
            networkRate = NinjaNetworkSampler.rate(previous: previous, current: counters, elapsed: now.timeIntervalSince(last))
        } else {
            networkRate = NinjaNetworkRate(available: true, interface: interface, downloadBytesPerSecond: 0, uploadBytesPerSecond: 0)
        }
        previousCounters = counters
        previousNetworkSample = now
        if networkAddress == nil { networkAddress = NinjaNetworkSampler.ipv4Address(interface: interface) }
    }

    // MARK: Derived values

    var diskFree: Int64 { max(0, diskTotal - diskUsed) }

    var diskUsedFraction: Double {
        guard diskTotal > 0 else { return 0 }
        return min(1, max(0, Double(diskUsed) / Double(diskTotal)))
    }

    var memoryFraction: Double {
        guard memoryTotal > 0 else { return 0 }
        return min(1, max(0, Double(memoryUsed) / Double(memoryTotal)))
    }

    var memoryPressureLabel: String {
        switch memoryFraction {
        case ..<0.60: return "Comfortable"
        case ..<0.80: return "Moderate"
        default: return "High"
        }
    }

    /// Resident memory of the suggested apps (what quitting them would free).
    var topAppsMemory: Int64 {
        topMemoryApps.reduce(0) { $0 + Int64($1.residentBytes) }
    }

    // MARK: Actions

    /// Politely asks the app owning this consumer group to quit (same as
    /// Activity Monitor's Quit). Returns true if a running app was asked.
    @discardableResult
    func quitApp(_ consumer: ProcessResourceConsumer) -> Bool {
        guard let path = consumer.applicationPath else { return false }
        let running = NSWorkspace.shared.runningApplications.filter { app in
            app.bundleURL?.path == path && !app.isTerminated
        }
        guard let app = running.first(where: { $0.activationPolicy == .regular }) ?? running.first else {
            lastQuitMessage = "\(consumer.name) is no longer running."
            return false
        }
        let asked = app.terminate()
        lastQuitMessage = asked ? "Asked \(consumer.name) to quit." : "Couldn't ask \(consumer.name) to quit."
        return asked
    }

    func clearQuitMessage() {
        lastQuitMessage = nil
    }

    private static func chipName() -> String {
        var size = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0, size > 0 else { return "Mac" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 else { return "Mac" }
        return String(cString: buffer)
    }
}
