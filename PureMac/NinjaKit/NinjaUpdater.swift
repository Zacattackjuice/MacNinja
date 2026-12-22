import AppKit
import CryptoKit
import Foundation

// MARK: - MacNinja update feed
//
// Source lives at github.com/Zacattackjuice/MacNinja; release builds and the appcast are
// published to a public releases repository so any user can check for and
// install updates without a GitHub account. The feed is a small JSON file:
//
// {
//   "version": "3.5.0",
//   "build": 34,
//   "minimumSystemVersion": "14.0",
//   "publishedAt": "2026-12-20T10:00:00Z",
//   "downloadURL": "https://github.com/.../MacNinja-3.5.0.zip",
//   "sha256": "<64 hex chars>",
//   "notes": "What's new…",
//   "notesURL": "https://github.com/.../releases/tag/v3.5.0"
// }
//
// Downloads are verified against the SHA-256 in the feed before installation.
// The installer waits for this process to exit, swaps the app bundle, clears
// the quarantine flag and relaunches.

struct NinjaAppcast: Decodable, Equatable, Identifiable {
    let version: String
    let build: Int?
    let minimumSystemVersion: String?
    let downloadURL: URL
    let sha256: String
    let notes: String?
    let notesURL: URL?
    let publishedAt: Date?

    var id: String { displayVersion }

    /// Feed versions may carry a leading `v`; UI and comparisons use the
    /// plain numeric form.
    var displayVersion: String {
        version.hasPrefix("v") ? String(version.dropFirst()) : version
    }

    enum CodingKeys: String, CodingKey {
        case version, build, minimumSystemVersion, downloadURL, sha256
        case notes, notesURL, publishedAt
    }
}

@MainActor
final class NinjaUpdater: ObservableObject {
    static let shared = NinjaUpdater()

    // MARK: Release channel

    /// Public release channel. The source repository is public; the updater
    /// built app ZIPs and this feed are public.
    nonisolated static let releasesRepository = "Zacattackjuice/MacNinja-Releases"
    nonisolated static let releasesURL = URL(string: "https://github.com/\(releasesRepository)/releases")!
    nonisolated static let feedURL = URL(string: "https://raw.githubusercontent.com/\(releasesRepository)/main/appcast.json")!

    /// Testing hook: point the updater at a local appcast with
    /// `defaults write com.macninja.app MacNinja.Update.feedURL <url>`.
    nonisolated static var activeFeedURL: URL {
        if let raw = UserDefaults.standard.string(forKey: "MacNinja.Update.feedURL"),
           let url = URL(string: raw) {
            return url
        }
        return feedURL
    }

    nonisolated static let installedVersion =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    nonisolated static let installedBuild =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(NinjaAppcast)
        case downloading
        case installing
        case failed(String)
    }

    enum UpdateError: LocalizedError {
        case invalidInstalledVersion
        case invalidFeed
        case badResponse
        case missingChecksum
        case checksumMismatch
        case unzipFailed
        case invalidBundle
        case appNotWritable

        var errorDescription: String? {
            switch self {
            case .invalidInstalledVersion:
                return String(localized: "This build has no readable version. Open the releases page to check manually.")
            case .invalidFeed:
                return String(localized: "The update feed could not be read. Try again later.")
            case .badResponse:
                return String(localized: "The release service is unavailable. Please try again later.")
            case .missingChecksum:
                return String(localized: "This update has no checksum and cannot be installed safely.")
            case .checksumMismatch:
                return String(localized: "The downloaded update did not match its checksum and was discarded.")
            case .unzipFailed:
                return String(localized: "The update archive could not be opened.")
            case .invalidBundle:
                return String(localized: "The update package does not contain a valid MacNinja app.")
            case .appNotWritable:
                return String(localized: "MacNinja cannot replace itself here. Move the app to Applications and try again.")
            }
        }
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastChecked: Date?
    @Published private(set) var availableVersion: String?

    private enum Keys {
        static let lastChecked = "MacNinja.Update.lastChecked"
        static let skippedVersion = "MacNinja.Update.skippedVersion"
    }

    private let defaults: UserDefaults
    private let fetchData: (URLRequest) async throws -> (Data, URLResponse)
    private let downloadData: (URL) async throws -> (Data, URLResponse)
    private var automaticTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard,
         fetchData: @escaping (URLRequest) async throws -> (Data, URLResponse) = NinjaUpdater.defaultFetch,
         downloadData: @escaping (URL) async throws -> (Data, URLResponse) = NinjaUpdater.defaultDownload) {
        self.defaults = defaults
        self.fetchData = fetchData
        self.downloadData = downloadData
        if let saved = defaults.object(forKey: Keys.lastChecked) as? Date {
            lastChecked = saved
        }
    }

    var isChecking: Bool {
        if case .checking = state { return true }
        return false
    }

    var isInstalling: Bool {
        switch state {
        case .downloading, .installing: return true
        default: return false
        }
    }

    // MARK: - Checking

    /// Called once at launch. A silent check never replaces the current UI
    /// state with an error, but a found update surfaces in the sidebar.
    func startAutomaticChecks() {
        guard automaticTask == nil else { return }
        automaticTask = Task { [weak self] in
            // Let the window settle before the first network request.
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            await self?.check(silent: true)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 24 * 60 * 60 * 1_000_000_000)
                await self?.check(silent: true)
            }
        }
    }

    func checkForUpdates() {
        Task { await check(silent: false) }
    }

    func check(silent: Bool = false) async {
        guard !isChecking, !isInstalling else { return }
        if !silent { state = .checking }
        do {
            let appcast = try await fetchAppcast()
            let now = Date()
            lastChecked = now
            defaults.set(now, forKey: Keys.lastChecked)

            guard let installed = AppReleaseVersion(NinjaUpdater.installedVersion) else {
                throw UpdateError.invalidInstalledVersion
            }
            guard let latest = AppReleaseVersion(appcast.version) else {
                throw UpdateError.invalidFeed
            }
            let installedBuildNumber = Int(NinjaUpdater.installedBuild) ?? 0
            let isNewer = latest > installed
                || (latest == installed && (appcast.build ?? 0) > installedBuildNumber)
            guard isNewer else {
                availableVersion = nil
                state = .upToDate
                return
            }
            guard defaults.string(forKey: Keys.skippedVersion) != appcast.displayVersion else {
                availableVersion = nil
                state = .upToDate
                return
            }
            availableVersion = appcast.displayVersion
            state = .available(appcast)
        } catch is CancellationError {
            if !silent { state = .idle }
        } catch {
            if !silent {
                state = .failed(error.localizedDescription)
            }
        }
    }

    /// Hides this specific version until a newer one is published.
    func skipAvailableVersion() {
        guard case .available(let appcast) = state else { return }
        defaults.set(appcast.displayVersion, forKey: Keys.skippedVersion)
        availableVersion = nil
        state = .upToDate
    }

    private func fetchAppcast() async throws -> NinjaAppcast {
        var request = URLRequest(url: NinjaUpdater.activeFeedURL)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let (data, response) = try await fetchData(request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw UpdateError.badResponse
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(NinjaAppcast.self, from: data)
    }

    // MARK: - Downloading and installing

    func downloadAndInstall() {
        guard case .available(let appcast) = state else { return }
        Task { await install(appcast) }
    }

    private func install(_ appcast: NinjaAppcast) async {
        guard !isInstalling else { return }
        guard canReplaceCurrentApp else {
            state = .failed(UpdateError.appNotWritable.localizedDescription)
            return
        }
        state = .downloading
        do {
            let (data, response) = try await downloadData(appcast.downloadURL)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw UpdateError.badResponse
            }
            try verify(data, expectedSHA256: appcast.sha256)

            let workDirectory = try makeWorkDirectory()
            let archive = workDirectory.appendingPathComponent("update.zip")
            try data.write(to: archive, options: .atomic)
            let extracted = try unzip(archive, into: workDirectory.appendingPathComponent("payload"))
            let app = try locateApp(in: extracted, matching: appcast)

            state = .installing
            try launchInstaller(replacing: Bundle.main.bundleURL, with: app)
            try await Task.sleep(nanoseconds: 400_000_000)
            NSApp.terminate(nil)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private var canReplaceCurrentApp: Bool {
        let parent = Bundle.main.bundleURL.deletingLastPathComponent()
        return FileManager.default.isWritableFile(atPath: parent.path)
    }

    private func verify(_ data: Data, expectedSHA256: String) throws {
        let expected = expectedSHA256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard expected.count == 64, expected.allSatisfy(\.isHexDigit) else {
            throw UpdateError.missingChecksum
        }
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard actual == expected else { throw UpdateError.checksumMismatch }
    }

    private func makeWorkDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacNinjaUpdate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func unzip(_ archive: URL, into destination: URL) throws -> URL {
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", archive.path, destination.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError.unzipFailed }
        return destination
    }

    private func locateApp(in directory: URL, matching appcast: NinjaAppcast) throws -> URL {
        let contents = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        let candidates = contents.filter { $0.pathExtension == "app" }
        let preferred = candidates.first { $0.lastPathComponent == "MacNinja.app" } ?? candidates.first
        guard let app = preferred,
              let bundle = Bundle(url: app),
              bundle.bundleIdentifier == Bundle.main.bundleIdentifier,
              let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              AppReleaseVersion(version) == AppReleaseVersion(appcast.version) else {
            throw UpdateError.invalidBundle
        }
        return app
    }

    /// Detached post-update installer. It waits for this process to exit,
    /// replaces the running bundle, clears quarantine, refreshes Launch
    /// Services, restarts Dock (in-place replacement otherwise leaves the old
    /// app-icon tile cached in the Dock) and reopens the app.
    nonisolated static let installerScript = """
    #!/bin/sh
    set -eu
    PID="$1"
    TARGET="$2"
    SOURCE="$3"
    while kill -0 "$PID" 2>/dev/null; do sleep 0.25; done
    rm -rf "$TARGET"
    /usr/bin/ditto "$SOURCE" "$TARGET"
    /usr/bin/xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
    /usr/bin/touch "$TARGET"
    LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
    if [ -x "$LSREGISTER" ]; then
      "$LSREGISTER" -f "$TARGET" >/dev/null 2>&1 || true
    fi
    /usr/bin/killall Dock >/dev/null 2>&1 || true
    /usr/bin/open "$TARGET"
    """

    /// Writes the installer script to a temporary location and launches it
    /// detached so the app can terminate cleanly.
    private func launchInstaller(replacing target: URL, with source: URL) throws {
        let script = try makeWorkDirectory().appendingPathComponent("install.sh")
        try Self.installerScript.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            script.path,
            String(ProcessInfo.processInfo.processIdentifier),
            target.path,
            source.path
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    // MARK: - URLSession defaults

    private nonisolated static func defaultFetch(_ request: URLRequest) async throws -> (Data, URLResponse) {
        if let url = request.url, url.isFileURL {
            let data = try Data(contentsOf: url)
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (data, response)
        }
        return try await URLSession.shared.data(for: request)
    }

    private nonisolated static func defaultDownload(_ url: URL) async throws -> (Data, URLResponse) {
        if url.isFileURL {
            let data = try Data(contentsOf: url)
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (data, response)
        }
        return try await URLSession.shared.data(from: url)
    }
}
