import AppKit
import Darwin
import Foundation

// MARK: - Manual security acceptance detection (Needs attention)
//
// Downloaded apps carry the com.apple.quarantine xattr. If Gatekeeper rejects
// a quarantined app (spctl) AND the Gatekeeper policy scan (gktool) still
// refuses it, the app is waiting for the user to approve it in System
// Settings → Privacy & Security → Security ("Open Anyway"). gktool scan
// respects approvals the user has already granted, so a previously approved
// quarantined app (like an ad-hoc MacNinja build) is not reported again.

struct NinjaBlockedApp: Identifiable, Equatable, Hashable, Sendable {
    let path: String
    let name: String
    var id: String { path }
}

struct NinjaQuarantinedApp: Equatable, Hashable, Sendable {
    let path: String
    let name: String
    /// Quarantine xattr value — changes when the app is re-downloaded.
    let stamp: String
    /// Bundle modification date, so an in-place update invalidates cached
    /// assessment results.
    let modified: Date?

    var url: URL { URL(fileURLWithPath: path) }
    var cacheKey: String { "\(stamp)|\(modified?.timeIntervalSince1970 ?? 0)" }
}

enum NinjaSecurityAttention {
    /// Privacy & Security → Security, where macOS shows "Open Anyway".
    static let settingsURLString = "x-apple.systempreferences:com.apple.preference.security?Security"

    static var securitySettingsURL: URL? {
        URL(string: settingsURLString)
    }

    @MainActor
    static func openSecuritySettings() {
        if let url = securitySettingsURL {
            NSWorkspace.shared.open(url)
        }
    }
}

enum NinjaSecurityAttentionScanner {
    static var defaultDirectories: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            home.appendingPathComponent("Applications", isDirectory: true),
            home.appendingPathComponent("Downloads", isDirectory: true)
        ]
    }

    static func quarantineStamp(for url: URL) -> String? {
        let path = url.path
        let name = "com.apple.quarantine"
        let size = getxattr(path, name, nil, 0, 0, 0)
        guard size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        let read = getxattr(path, name, &buffer, size, 0, 0)
        guard read > 0 else { return nil }
        return String(decoding: buffer.prefix(read), as: UTF8.self)
    }

    /// Finds `.app` bundles carrying a quarantine attribute under the given
    /// directories. Directory contents are listed directly plus one nested
    /// level (e.g. `/Applications/Utilities`) to stay fast.
    static func quarantinedApps(in directories: [URL] = defaultDirectories, maxNestedDepth: Int = 1) -> [NinjaQuarantinedApp] {
        var seenPaths = Set<String>()
        var apps: [NinjaQuarantinedApp] = []

        func visit(_ directory: URL, remainingDepth: Int) {
            let contents = (try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )) ?? []
            for item in contents {
                let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
                let isDirectory = values?.isDirectory == true
                if item.pathExtension.lowercased() == "app", isDirectory {
                    let path = item.standardizedFileURL.path
                    guard seenPaths.insert(path).inserted else { continue }
                    guard let stamp = quarantineStamp(for: item) else { continue }
                    apps.append(NinjaQuarantinedApp(
                        path: path,
                        name: item.deletingPathExtension().lastPathComponent,
                        stamp: stamp,
                        modified: values?.contentModificationDate
                    ))
                } else if isDirectory, remainingDepth > 0 {
                    visit(item, remainingDepth: remainingDepth - 1)
                }
            }
        }

        for directory in directories {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                continue
            }
            visit(directory, remainingDepth: maxNestedDepth)
        }
        return apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// True when the app is quarantined and would be refused by Gatekeeper
    /// right now (i.e. it needs manual approval in System Settings).
    static func requiresManualSecurityAcceptance(for url: URL) -> Bool {
        guard quarantineStamp(for: url) != nil else { return false }
        // Fast path: validly signed + notarized apps are accepted by spctl.
        if run("/usr/sbin/spctl", ["--assess", "--type", "execute", url.path]) == 0 {
            return false
        }
        // gktool scan performs the full Gatekeeper policy evaluation and
        // honours user approvals already recorded by syspolicyd. Exit 0 =
        // allowed, any other status = still blocked and waiting for approval.
        return run("/usr/bin/gktool", ["scan", url.path]) != 0
    }

    static func scan(
        directories: [URL] = defaultDirectories,
        maxNestedDepth: Int = 1,
        evaluate: (NinjaQuarantinedApp) -> Bool = { requiresManualSecurityAcceptance(for: $0.url) }
    ) -> [NinjaBlockedApp] {
        quarantinedApps(in: directories, maxNestedDepth: maxNestedDepth)
            .filter(evaluate)
            .map { NinjaBlockedApp(path: $0.path, name: $0.name) }
    }

    private static func run(_ executable: String, _ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return -1
        }
        process.waitUntilExit()
        return process.terminationStatus
    }
}
