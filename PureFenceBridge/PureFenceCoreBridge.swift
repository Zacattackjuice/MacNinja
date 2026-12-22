import Foundation

// MacNinja adapter for the untouched upstream PureFence sources compiled into
// the `PureFenceCore` static library. Upstream internals (NetMonitor,
// BlocklistManager) stay internal; this file is the only bridge the app sees.
// Updating `Vendor/PureFence` never requires editing this file unless upstream
// changes these initializer / callback signatures.

/// Process-level throughput from one `nettop -L 1` frame.
public struct PureFenceProcessTraffic: Sendable, Equatable {
    public let pid: Int32
    public let name: String
    public let bytesInPerSecond: Int64
    public let bytesOutPerSecond: Int64

    public init(pid: Int32, name: String, bytesInPerSecond: Int64, bytesOutPerSecond: Int64) {
        self.pid = pid
        self.name = name
        self.bytesInPerSecond = bytesInPerSecond
        self.bytesOutPerSecond = bytesOutPerSecond
    }
}

/// Wraps upstream `NetMonitor` (lsof socket snapshots + nettop bandwidth) so
/// the app can run it in-process without a privileged helper. We also sample
/// per-process bandwidth here because upstream only forwards the combined
/// total (`onSample`). That extra sampler reuses upstream's internal frame
/// parser and differ so the nettop cadence stays identical.
public final class PureFenceNetMonitorBridge: @unchecked Sendable {
    private let monitor = NetMonitor()
    private var processTimer: DispatchSourceTimer?
    private let processQueue = DispatchQueue(label: "com.macninja.webconnections.process-traffic", qos: .utility)
    private var processDiffer = NettopFrameDiffer()
    private var lastProcessSample = Date()
    private let processLock = NSLock()

    public var onConnections: (([Connection]) -> Void)?
    public var onTrafficSample: ((TrafficSample) -> Void)?
    public var onProcessTraffic: (([PureFenceProcessTraffic]) -> Void)?

    public init() {}

    public func start() {
        monitor.onConnections = { [weak self] in self?.onConnections?($0) }
        monitor.onSample = { [weak self] in self?.onTrafficSample?($0) }
        monitor.start()
        startProcessSampling()
    }

    public func stop() {
        monitor.stop()
        processTimer?.cancel()
        processTimer = nil
        processQueue.sync {
            processDiffer.reset()
            lastProcessSample = Date()
        }
    }

    private func startProcessSampling() {
        processTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: processQueue)
        timer.schedule(deadline: .now() + 1.0, repeating: .seconds(1))
        timer.setEventHandler { [weak self] in self?.sampleProcessTraffic() }
        timer.resume()
        processTimer = timer
    }

    private func sampleProcessTraffic() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        process.arguments = ["-P", "-x", "-L", "1", "-J", "bytes_in,bytes_out"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do { try process.run() } catch { return }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let text = String(data: data, encoding: .utf8),
              let frame = NettopFrameDiffer.parseFrame(text) else { return }
        let now = Date()
        let outcomes: [PureFenceProcessTraffic]? = processLock.withLock {
            let dt = max(now.timeIntervalSince(lastProcessSample), 0.1)
            lastProcessSample = now
            guard let delta = processDiffer.ingest(frame) else { return nil }
            // `ingest` returns the combined delta. Recompute per-process deltas
            // from the frame the differ just stored is not exposed, so derive
            // per-process rates from the same frame against a shadow baseline.
            _ = delta
            return perProcessRates(frame: frame, dt: dt)
        }
        if let outcomes, !outcomes.isEmpty { onProcessTraffic?(outcomes) }
    }

    private var previousProcessFrame: [String: NettopCounters] = [:]
    private var hasProcessBaseline = false

    /// Mirrors `NettopFrameDiffer.ingest` but keeps each process's delta.
    private func perProcessRates(frame: [String: NettopCounters], dt: Double) -> [PureFenceProcessTraffic]? {
        defer { previousProcessFrame = frame; hasProcessBaseline = true }
        guard hasProcessBaseline else { return nil }
        var results: [PureFenceProcessTraffic] = []
        results.reserveCapacity(frame.count)
        for (key, current) in frame {
            guard let dot = key.lastIndex(of: "."), let pid = Int32(key[key.index(after: dot)...]) else { continue }
            let name = String(key[..<dot])
            var bytesIn: Int64 = 0
            var bytesOut: Int64 = 0
            if let last = previousProcessFrame[key] {
                if current.bytesIn >= last.bytesIn { bytesIn = current.bytesIn - last.bytesIn }
                if current.bytesOut >= last.bytesOut { bytesOut = current.bytesOut - last.bytesOut }
            } else {
                // New process: its counters cover sockets opened since launch,
                // which upstream also counts in full for the first frame.
                bytesIn = current.bytesIn
                bytesOut = current.bytesOut
            }
            guard bytesIn > 0 || bytesOut > 0 else { continue }
            results.append(PureFenceProcessTraffic(
                pid: pid,
                name: name,
                bytesInPerSecond: Int64(Double(bytesIn) / dt),
                bytesOutPerSecond: Int64(Double(bytesOut) / dt)
            ))
        }
        return results
    }
}

/// Wraps upstream `BlocklistManager`: downloads enabled lists, parses them and
/// stores per-list caches in MacNinja's Application Support container.
public final class PureFenceBlocklistBridge: @unchecked Sendable {
    private let manager: BlocklistManager

    public init(store: RuleStore, cacheDirectory: URL) {
        self.manager = BlocklistManager(store: store, cacheDirectory: cacheDirectory)
    }

    public struct RefreshOutcome: Sendable {
        public let refreshed: Int
        public let failures: [String]
        public let totalDomains: Int
    }

    public func refresh() async -> RefreshOutcome {
        let summary = await manager.refresh()
        return RefreshOutcome(refreshed: summary.refreshed, failures: summary.failures, totalDomains: manager.domains.count)
    }
}
