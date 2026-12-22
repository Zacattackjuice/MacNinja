import AppKit
import CryptoKit
import Foundation

// MARK: - Apple Intelligence configuration profile (adapted from RemoveMacAI, MIT)
//
// macOS only lets the Apple Intelligence restrictions stay locked through a
// configuration profile. The profile also points the asset service at a
// folder that doesn't exist for each removed model set, so macOS can't
// download the models again. MacNinja writes the .mobileconfig and opens it
// plus System Settings > General > Device Management; the person approves it
// there, and removing the profile restores everything.

enum AppleIntelligenceProfile {
    static let identifier = "com.macninja.appleintelligence"
    static let displayName = "MacNinja Apple Intelligence"
    static let downloadDomain = "com.apple.MobileAsset"
    static let downloadKeyPrefix = "DownloadServerBaseURLOverride-"
    static let blockedURL = "https://updates.cdn-apple.com/macninja-ai-blocked/"
    static let retriedURL = "https://127.0.0.1:9/"

    struct Contents: Equatable {
        /// nil leaves Apple Intelligence alone; a set turns it off except those kept.
        var ai: Set<String>?

        var isEmpty: Bool { ai == nil }
    }

    struct Installed: Equatable {
        var on = false
        var ai = false
        var kept: Set<String> = []
        /// The features the profile was made for (nil for older profiles).
        var features: Set<String>? = nil
        /// Made with an old download-block URL that macOS retries.
        var retries = false

        /// Made on an older macOS that lacked some of this one's features.
        func stale(against currentFeatureIDs: Set<String>) -> Bool {
            guard ai, let features else { return false }
            return !currentFeatureIDs.isSubset(of: features)
        }

        var stale: Bool {
            stale(against: Set(AppleIntelligenceCatalog.availableFeatures.map(\.id)))
        }

        var contents: Contents? {
            on && ai && !stale && !retries ? Contents(ai: kept) : nil
        }
    }

    static var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("MacNinja", isDirectory: true)
            .appendingPathComponent("AppleIntelligence", isDirectory: true)
    }

    static var file: URL {
        supportDirectory.appendingPathComponent("MacNinja-Apple-Intelligence.mobileconfig")
    }

    static func downloadKey(_ set: AppleIntelligenceModelSet) -> String {
        downloadKeyPrefix + set.assetType
    }

    static func data(keeping kept: Set<String>,
                     version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) throws -> Data {
        var restrictions = payload(
            type: "com.apple.applicationaccess", suffix: "restrictions", name: "Restrictions")
        var forced: [String: [String: Any]] = [:]

        let features = AppleIntelligenceCatalog.supportedFeatures(for: version)
        for feature in features where !kept.contains(feature.id) {
            for key in feature.restrictions { restrictions[key] = false }
            for pref in feature.preferences { forced[pref.domain, default: [:]][pref.key] = pref.off }
        }
        for name in AppleIntelligenceCatalog.setsToRemove(keeping: kept, version: version) {
            guard let set = AppleIntelligenceCatalog.modelSet(name) else { continue }
            forced[downloadDomain, default: [:]][downloadKey(set)] = blockedURL
        }

        // Marker of our own, so status can tell the profile is in force and
        // what it was made with.
        let marker: [String: Any] = [
            "installed": true,
            "ai": true,
            "kept": kept.sorted().joined(separator: ","),
            "features": features.map(\.id).sorted().joined(separator: ",")
        ]
        forced[identifier] = marker

        let preferences = forced.keys.sorted().map { domain -> [String: Any] in
            var payload = self.payload(
                type: "com.apple.ManagedClient.preferences", suffix: "preferences." + domain,
                name: "Forced settings: \(domain)")
            payload["PayloadContent"] = [domain: ["Forced": [["mcx_preference_settings": forced[domain]!]]]]
            return payload
        }

        var profile: [String: Any] = [
            "PayloadType": "Configuration",
            "PayloadVersion": 1,
            "PayloadIdentifier": identifier,
            "PayloadUUID": uuid(identifier),
            "PayloadDisplayName": displayName,
            "PayloadDescription":
                "Turns off Apple Intelligence features and stops removed models downloading again. Installed by MacNinja; remove this profile to undo.",
            "PayloadOrganization": "MacNinja",
            "PayloadScope": "System",
            "PayloadRemovalDisallowed": false
        ]
        let hasRestrictions = restrictions.keys.contains { $0.hasPrefix("allow") }
        profile["PayloadContent"] = (hasRestrictions ? [restrictions] : []) + preferences
        return try PropertyListSerialization.data(fromPropertyList: profile, format: .xml, options: 0)
    }

    private static func payload(type: String, suffix: String, name: String) -> [String: Any] {
        [
            "PayloadType": type,
            "PayloadVersion": 1,
            "PayloadIdentifier": identifier + "." + suffix,
            "PayloadUUID": uuid(identifier + "." + suffix),
            "PayloadDisplayName": name
        ]
    }

    /// A stable UUID per payload (version 5 style, from its identifier), so
    /// installing a new version replaces the old one.
    static func uuid(_ name: String) -> String {
        var bytes = Array(Insecure.SHA1.hash(data: Data(name.utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15])).uuidString
    }

    /// Whether our profile is in force, and what it holds.
    static func installed() -> Installed {
        let domain = identifier as CFString
        CFPreferencesAppSynchronize(domain)
        guard CFPreferencesAppValueIsForced("installed" as CFString, domain) else { return Installed() }
        let keptString = CFPreferencesCopyAppValue("kept" as CFString, domain) as? String ?? ""
        let featuresValue = CFPreferencesCopyAppValue("features" as CFString, domain)
        let features = featuresValue == nil ? nil : Set((featuresValue as? String ?? "").split(separator: ",").map(String.init))
        let ai = CFPreferencesCopyAppValue("ai" as CFString, domain) as? Bool ?? true
        CFPreferencesAppSynchronize(downloadDomain as CFString)
        let retries = AppleIntelligenceCatalog.modelSets.contains {
            (CFPreferencesCopyAppValue(downloadKey($0) as CFString, downloadDomain as CFString) as? String)?.hasPrefix(retriedURL) == true
        }
        return Installed(
            on: true, ai: ai, kept: Set(keptString.split(separator: ",").map(String.init)),
            features: features, retries: retries
        )
    }

    static func matches(_ contents: Contents,
                        version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> Bool {
        installed().contents == contents
    }

    /// Writes the profile and opens it, so System Settings shows it for approval.
    static func present(_ contents: Contents) throws {
        try FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        let data = try Self.data(keeping: contents.ai ?? [])
        try data.write(to: file, options: .atomic)
        NSWorkspace.shared.open(file)
    }

    /// Opens System Settings at General > Device Management / Profiles so the
    /// person can approve or remove the MacNinja profile.
    static func openProfilesSettings() {
        for url in [
            "x-apple.systempreferences:com.apple.Profiles-Settings.extension",
            "x-apple.systempreferences:com.apple.preferences.configurationprofiles"
        ] {
            if let u = URL(string: url), NSWorkspace.shared.open(u) { return }
        }
    }
}
