import Combine
import Foundation

// MARK: - Open ports live service (page)
//
// Owns the periodic `lsof` scan for the Ports page. Scanning happens off the
// main actor so opening the page and refreshing never blocks the UI.

@MainActor
final class NinjaPortsService: ObservableObject {
    @Published private(set) var bindings: [NinjaPortBinding] = []
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var isRefreshing = false
    @Published private(set) var hasLoaded = false

    private var timer: Timer?
    private var generation = 0

    func start() {
        guard timer == nil else { return }
        refresh()
        let timer = Timer(timeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        generation &+= 1
        isRefreshing = false
    }

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        generation &+= 1
        let current = generation
        Task { [weak self] in
            let scanned = await Task.detached(priority: .userInitiated) {
                NinjaPortsScanner.scan()
            }.value
            guard let self, self.generation == current else { return }
            self.bindings = scanned
            self.lastRefresh = Date()
            self.isRefreshing = false
            self.hasLoaded = true
        }
    }

    /// Closes the process that owns this port (SIGTERM, then SIGKILL if it
    /// ignores the polite request). Returns a user-facing error, or nil on
    /// success. Refreshes the live list once the process has had a moment to
    /// release its sockets.
    func close(_ binding: NinjaPortBinding) async -> String? {
        let pid = binding.pid
        let error = await Task.detached(priority: .userInitiated) {
            NinjaPortCloser.terminate(pid: pid)
        }.value
        if let error {
            refresh()
            return error
        }
        try? await Task.sleep(nanoseconds: 250_000_000)
        refresh()
        return nil
    }

    /// Distinct local ports currently in use, for summary counts.
    var uniquePortCount: Int {
        Set(bindings.map(\.port)).count
    }

    var tcpCount: Int {
        bindings.filter { $0.transport == .tcp }.count
    }

    var udpCount: Int {
        bindings.filter { $0.transport == .udp }.count
    }

    var processCount: Int {
        Set(bindings.map(\.pid)).count
    }
}
