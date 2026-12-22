import Combine
import Foundation

// MARK: - Speed Test (Cloudflare edge, no API key)

enum NinjaSpeedTestPhase: Equatable, Sendable {
    case idle
    case latency
    case download
    case upload
    case finished
    case failed

    var isRunning: Bool {
        switch self {
        case .latency, .download, .upload: return true
        default: return false
        }
    }
}

/// Pure conversions/formatting so the maths is unit-testable without network.
enum NinjaSpeedTestFormat {
    static func mbps(bytes: Int64, duration: TimeInterval) -> Double {
        guard bytes > 0, duration.isFinite, duration > 0 else { return 0 }
        return Double(bytes) * 8 / duration / 1_000_000
    }

    static func mbps(_ value: Double?) -> String {
        guard let value, value.isFinite, value > 0 else { return "—" }
        if value >= 100 { return String(format: "%.0f", value) }
        if value >= 10 { return String(format: "%.1f", value) }
        return String(format: "%.2f", value)
    }

    static func latency(_ ms: Double?) -> String {
        guard let ms, ms.isFinite, ms >= 0 else { return "—" }
        if ms < 1 { return String(format: "%.1f", ms) }
        if ms < 10 { return String(format: "%.1f", ms) }
        return String(format: "%.0f", ms)
    }

    /// Log-scaled 0…1 gauge fraction (1 Mbps → 0, 1000 Mbps → 1).
    static func gaugeFraction(mbps: Double?) -> Double {
        guard let mbps, mbps.isFinite, mbps > 0 else { return 0 }
        return min(1, max(0, log10(1 + mbps) / log10(1 + 1000)))
    }

    static func median(_ values: [Double]) -> Double? {
        let sorted = values.filter(\.isFinite).sorted()
        guard !sorted.isEmpty else { return nil }
        let middle = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[middle - 1] + sorted[middle]) / 2
        }
        return sorted[middle]
    }

    static func megabytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = bytes < 1_000_000 ? [.useKB] : [.useMB]
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: max(0, bytes))
    }
}

enum NinjaSpeedTestError: LocalizedError, Equatable {
    case cancelled
    case http(Int)
    case unavailable

    var errorDescription: String? {
        switch self {
        case .cancelled: return "The test was stopped."
        case .http(let code): return "The speed test server answered with HTTP \(code)."
        case .unavailable: return "Couldn't reach the speed test server. Check your internet connection and try again."
        }
    }
}

// MARK: - Transfer probe

/// One measured HTTP transfer with throttled progress and cancel-safe partial
/// results (used when the user stops or a phase hits its time limit).
private final class SpeedTestProbe: NSObject, URLSessionDataDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    struct Result: Sendable {
        let bytes: Int64
        let duration: TimeInterval
        let wasCancelled: Bool
        let colo: String?
    }

    private let lock = NSLock()
    private var continuation: CheckedContinuation<Result, Error>?
    private var session: URLSession?
    private var task: URLSessionTask?
    private var queue: OperationQueue?
    private var bytesReceived: Int64 = 0
    private var bytesSent: Int64 = 0
    private var expectedBytes: Int64 = 0
    private var startedAt = Date()
    private var lastReport = Date.distantPast
    private var finished = false
    private var cancelled = false
    private var colo: String?
    private var statusCode: Int?
    private let isUpload: Bool
    private let progress: (@Sendable (Int64, Int64) -> Void)?

    init(isUpload: Bool, expectedBytes: Int64, progress: (@Sendable (Int64, Int64) -> Void)?) {
        self.isUpload = isUpload
        self.expectedBytes = expectedBytes
        self.progress = progress
    }

    func run(_ request: URLRequest) async throws -> Result {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            self.continuation = continuation
            lock.unlock()

            let configuration = URLSessionConfiguration.ephemeral
            configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            configuration.urlCache = nil
            configuration.timeoutIntervalForRequest = 40
            configuration.timeoutIntervalForResource = 45
            configuration.httpMaximumConnectionsPerHost = 1
            configuration.waitsForConnectivity = false
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 1
            let session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
            let task: URLSessionTask = isUpload
                ? session.uploadTask(with: request, from: request.httpBody ?? Data())
                : session.dataTask(with: request)
            lock.lock()
            self.session = session
            self.queue = queue
            self.task = task
            self.startedAt = Date()
            self.lastReport = Date.distantPast
            lock.unlock()
            task.resume()
        }
    }

    func cancel() {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        cancelled = true
        let task = self.task
        lock.unlock()
        task?.cancel()
    }

    private func reportProgress(_ bytes: Int64) {
        guard let progress else { return }
        lock.lock()
        let now = Date()
        guard now.timeIntervalSince(lastReport) >= 0.08 else { lock.unlock(); return }
        lastReport = now
        lock.unlock()
        progress(bytes, expectedBytes)
    }

    // MARK: URLSessionDataDelegate

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse {
            lock.lock()
            statusCode = http.statusCode
            if !(200...299).contains(http.statusCode) {
                #if DEBUG
                NSLog("MacNinjaSpeedTest probe HTTP %ld for %@", http.statusCode, response.url?.absoluteString ?? "?")
                #endif
            }
            if let ray = http.value(forHTTPHeaderField: "cf-ray") {
                let suffix = ray.split(separator: "-").last.map(String.init)
                if let suffix, !suffix.isEmpty { colo = suffix }
            }
            lock.unlock()
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        bytesReceived += Int64(data.count)
        let total = bytesReceived
        lock.unlock()
        reportProgress(total)
    }

    // MARK: URLSessionTaskDelegate

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        lock.lock()
        self.bytesSent = totalBytesSent
        let total = totalBytesSent
        lock.unlock()
        reportProgress(total)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        guard !finished, let continuation else { lock.unlock(); return }
        finished = true
        let wasCancelled = cancelled
        let status = statusCode
        let bytes = isUpload ? bytesSent : bytesReceived
        let duration = Date().timeIntervalSince(startedAt)
        let colo = self.colo
        self.continuation = nil
        self.task = nil
        self.session = nil
        lock.unlock()

        session.invalidateAndCancel()

        if let error, !wasCancelled {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
                continuation.resume(returning: Result(bytes: bytes, duration: duration, wasCancelled: true, colo: colo))
            } else {
                continuation.resume(throwing: NinjaSpeedTestError.unavailable)
            }
            return
        }
        if let status, !(200...299).contains(status), !wasCancelled {
            continuation.resume(throwing: NinjaSpeedTestError.http(status))
            return
        }
        continuation.resume(returning: Result(bytes: bytes, duration: duration, wasCancelled: wasCancelled, colo: colo))
    }
}

// MARK: - Service

@MainActor
final class NinjaSpeedTestService: ObservableObject {
    @Published private(set) var phase: NinjaSpeedTestPhase = .idle
    @Published private(set) var latencyMs: Double?
    @Published private(set) var downloadMbps: Double?
    @Published private(set) var uploadMbps: Double?
    @Published private(set) var liveMbps: Double = 0
    @Published private(set) var liveProgress: Double = 0
    @Published private(set) var liveBytes: Int64 = 0
    @Published private(set) var liveTotalBytes: Int64 = 0
    @Published private(set) var serverLabel: String?
    @Published private(set) var errorMessage: String?

    private static let base = "https://speed.cloudflare.com"
    private static let downloadWarmupBytes = 2_000_000
    private static let uploadBytes = 8_000_000

    private var runTask: Task<Void, Never>?
    private var runGeneration = 0
    private var stopRequested = false
    private var activeProbe: SpeedTestProbe?

    var isRunning: Bool { phase.isRunning }

    func start() {
        guard !isRunning else { return }
        runGeneration &+= 1
        let generation = runGeneration
        stopRequested = false
        errorMessage = nil
        latencyMs = nil
        downloadMbps = nil
        uploadMbps = nil
        serverLabel = nil
        liveMbps = 0
        liveProgress = 0
        liveBytes = 0
        liveTotalBytes = 0
        phase = .latency
        runTask = Task { [weak self] in
            await self?.run(generation: generation)
        }
    }

    func stop() {
        guard isRunning else { return }
        stopRequested = true
        activeProbe?.cancel()
    }

    // MARK: Run loop

    private func run(generation: Int) async {
        do {
            let latency = try await measureLatency(generation: generation)
            guard generation == runGeneration else { return }
            if stopRequested { finishStopped(); return }
            latencyMs = latency.ms
            if let colo = latency.colo { serverLabel = "Cloudflare · \(colo)" }

            phase = .download
            liveMbps = 0
            liveProgress = 0
            liveBytes = 0
            liveTotalBytes = 0
            let download = try await measureDownload(generation: generation)
            guard generation == runGeneration else { return }
            downloadMbps = download.mbps
            if let colo = download.colo, serverLabel == nil || serverLabel == "Cloudflare" {
                serverLabel = "Cloudflare · \(colo)"
            }
            if stopRequested { finishStopped(); return }

            phase = .upload
            liveMbps = 0
            liveProgress = 0
            liveBytes = 0
            liveTotalBytes = 0
            let upload = try await measureUpload(generation: generation)
            guard generation == runGeneration else { return }
            uploadMbps = upload.mbps
            if let colo = upload.colo, serverLabel == nil || serverLabel == "Cloudflare" {
                serverLabel = "Cloudflare · \(colo)"
            }
            if stopRequested { finishStopped(); return }

            liveMbps = 0
            liveProgress = 0
            phase = .finished
        } catch is CancellationError {
            finishStopped()
        } catch {
            guard generation == runGeneration else { return }
            if stopRequested {
                finishStopped()
            } else {
                liveMbps = 0
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                #if DEBUG
                NSLog("MacNinjaSpeedTest failed in phase %@: %@", String(describing: phase), String(describing: error))
                #endif
                phase = .failed
            }
        }
    }

    private func finishStopped() {
        liveMbps = 0
        liveProgress = 0
        phase = (latencyMs == nil && downloadMbps == nil && uploadMbps == nil) ? .idle : .finished
    }

    private func failIfStopped() -> Bool {
        if stopRequested { finishStopped(); return true }
        return false
    }

    // MARK: Latency

    private func measureLatency(generation: Int) async throws -> (ms: Double, colo: String?) {
        let session = Self.makeSession()
        defer { session.finishTasksAndInvalidate() }
        var samples: [Double] = []
        var colo: String?
        // Warm-up request establishes DNS/TLS, then five measured pings.
        for index in 0..<6 {
            if stopRequested { break }
            var request = URLRequest(url: URL(string: "\(Self.base)/__down?bytes=0")!)
            request.httpMethod = "GET"
            request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            request.timeoutInterval = 8
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            request.setValue("MacNinja-SpeedTest", forHTTPHeaderField: "User-Agent")
            let started = Date()
            let (_, response) = try await session.data(for: request)
            let elapsedMs = Date().timeIntervalSince(started) * 1000
            if let http = response as? HTTPURLResponse {
                if !(200...299).contains(http.statusCode) { throw NinjaSpeedTestError.http(http.statusCode) }
                if let ray = http.value(forHTTPHeaderField: "cf-ray"),
                   let suffix = ray.split(separator: "-").last.map(String.init), !suffix.isEmpty {
                    colo = suffix
                }
            }
            guard generation == runGeneration else { throw CancellationError() }
            if index > 0 { samples.append(elapsedMs) }
        }
        guard let median = NinjaSpeedTestFormat.median(samples) else { throw NinjaSpeedTestError.unavailable }
        return (median, colo)
    }

    // MARK: Download

    private func measureDownload(generation: Int) async throws -> (mbps: Double, colo: String?) {
        // Warm-up: size the measured transfer so it lasts long enough to be
        // meaningful without making slow connections wait forever.
        let warm = try await transfer(
            url: "\(Self.base)/__down?bytes=\(Self.downloadWarmupBytes)",
            expectedBytes: Int64(Self.downloadWarmupBytes),
            isUpload: false,
            generation: generation,
            phase: .download,
            timeLimit: 8,
            reportsProgress: false,
            body: nil
        )
        guard generation == runGeneration else { throw CancellationError() }
        if stopRequested { return (warm.mbps ?? 0, warm.colo) }
        var targetBytes = 5_000_000
        if let warmMbps = warm.mbps, warmMbps > 0 {
            let warmBytesPerSecond = warmMbps * 1_000_000 / 8
            targetBytes = Int(min(50_000_000, max(5_000_000, warmBytesPerSecond * 6)))
        }
        let measured = try await transfer(
            url: "\(Self.base)/__down?bytes=\(targetBytes)",
            expectedBytes: Int64(targetBytes),
            isUpload: false,
            generation: generation,
            phase: .download,
            timeLimit: 20,
            reportsProgress: true,
            body: nil
        )
        guard generation == runGeneration else { throw CancellationError() }
        return (measured.mbps ?? 0, measured.colo ?? warm.colo)
    }

    // MARK: Upload

    private func measureUpload(generation: Int) async throws -> (mbps: Double, colo: String?) {
        let payload = Data(count: Self.uploadBytes)
        let result = try await transfer(
            url: "\(Self.base)/__up",
            expectedBytes: Int64(Self.uploadBytes),
            isUpload: true,
            generation: generation,
            phase: .upload,
            timeLimit: 20,
            reportsProgress: true,
            body: payload
        )
        guard generation == runGeneration else { throw CancellationError() }
        return (result.mbps ?? 0, result.colo)
    }

    private func transfer(
        url: String,
        expectedBytes: Int64,
        isUpload: Bool,
        generation: Int,
        phase targetPhase: NinjaSpeedTestPhase,
        timeLimit: TimeInterval,
        reportsProgress: Bool,
        body: Data?
    ) async throws -> (mbps: Double?, colo: String?) {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = isUpload ? "POST" : "GET"
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.timeoutInterval = 40
        request.setValue("MacNinja-SpeedTest", forHTTPHeaderField: "User-Agent")
        if isUpload {
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            request.setValue("\(expectedBytes)", forHTTPHeaderField: "Content-Length")
            request.httpBody = body
        } else {
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        }

        let startedAt = Date()
        let probe = SpeedTestProbe(isUpload: isUpload, expectedBytes: expectedBytes) { [weak self] total, expected in
            Task { @MainActor [weak self] in
                guard let self, generation == self.runGeneration, self.phase == targetPhase, reportsProgress else { return }
                self.liveBytes = total
                self.liveTotalBytes = expected > 0 ? expected : expectedBytes
                let elapsed = max(Date().timeIntervalSince(startedAt), 0.05)
                self.liveMbps = NinjaSpeedTestFormat.mbps(bytes: total, duration: elapsed)
                self.liveProgress = expected > 0 ? min(1, Double(total) / Double(expected)) : 0
            }
        }
        activeProbe = probe
        defer {
            if activeProbe === probe { activeProbe = nil }
        }
        let deadline = Task { [weak probe] in
            try? await Task.sleep(nanoseconds: UInt64(timeLimit * 1_000_000_000))
            probe?.cancel()
        }
        defer { deadline.cancel() }

        let result = try await probe.run(request)
        let mbps: Double? = result.bytes > 0 && result.duration > 0.05
            ? NinjaSpeedTestFormat.mbps(bytes: result.bytes, duration: result.duration)
            : nil
        return (mbps, result.colo)
    }

    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 20
        configuration.httpMaximumConnectionsPerHost = 1
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }
}
