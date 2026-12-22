import Foundation

// MARK: - Apple's Unified Asset Framework bridge (adapted from RemoveMacAI / pared, MIT)
//
// Reads how much of each Apple Intelligence model set is on disk and asks the
// asset service to remove downloaded models. Mirrors upstream `System.swift`
// and `UAF.m`; on macOS releases where the private framework or asset service
// is unavailable every call fails closed (unknown / not present).

struct AppleIntelligenceModelRemovalResult: Equatable, Sendable {
    let before: Int64?
    let after: Int64?
    let failures: [String]
    let verified: Bool

    var complete: Bool { failures.isEmpty && verified && after == 0 }

    var deletedBytes: Int64? {
        guard let before, let after else { return nil }
        return max(0, before - after)
    }
}

enum AppleIntelligenceFailure: Error, LocalizedError, Equatable {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

enum AppleIntelligenceModels {
    static let lockedReason = "macOS is still using these models, so it wouldn't delete them yet. Restart your Mac, then try again to delete them."

    static func available() -> Bool {
        UAFLoad() && UAFAssetType(AppleIntelligenceCatalog.foundationModels) != nil
    }

    /// Bytes on disk for a set, or nil when the service does not say.
    static func bytes(_ set: String) -> Int64? {
        if let model = AppleIntelligenceCatalog.modelSet(set), let inventory = inventory() {
            return inventory[model.assetType] ?? 0
        }
        var error: NSError?
        let n = UAFDownloadedBytes(set, &error)
        return n >= 0 ? n : nil
    }

    /// Bytes of present assets by asset type, from the asset service's inventory.
    static func parseInventory(_ info: [String: Any]) -> [String: Int64] {
        var bytes: [String: Int64] = [:]
        for asset in info["SystemAssets"] as? [[String: Any]] ?? [] {
            guard asset["isPresentOnDevice"] as? Bool == true,
                  let meta = asset["metadata"] as? [String: Any],
                  let type = meta["AssetType"] as? String
            else { continue }
            let size = meta["com.apple.UnifiedAssetFramework.UnarchivedSize"] ?? meta["_UnarchivedSize"]
            bytes[type, default: 0] += Int64("\(size ?? 0)") ?? 0
        }
        return bytes
    }

    private static var cached: (at: Date, value: [String: Int64]?)?

    static func inventory() -> [String: Int64]? {
        if let c = cached, Date().timeIntervalSince(c.at) < 1 { return c.value }
        var error: NSError?
        let value = UAFLoad() ? UAFInformation(&error).map { parseInventory($0 as? [String: Any] ?? [:]) } : nil
        cached = (Date(), value)
        return value
    }

    /// Whether anything of the set may still be on disk.
    static func present(_ set: String) -> Bool {
        if (bytes(set) ?? 0) > 0 { return true }
        guard let model = AppleIntelligenceCatalog.modelSet(set) else { return false }
        return folderHoldsFiles(model.assetType)
    }

    static func folderHoldsFiles(_ assetType: String, root: String = "/System/Library/AssetsV2") -> Bool {
        let name = assetType.replacingOccurrences(of: ".", with: "_")
        let folder = root + "/" + name
        var info = stat()
        if lstat(folder, &info) != 0 { return errno != ENOENT }
        let files = FileManager.default
        guard let top = entryCount(folder) else { return true }
        let purpose = folder + "/purpose_auto"
        guard files.fileExists(atPath: purpose) else { return top > 0 }
        guard let before = modified(purpose), let inner = entryCount(purpose) else { return true }
        let catalog = [name + ".xml", name + ".xml.purged"].filter { files.fileExists(atPath: purpose + "/" + $0) }
        guard let after = modified(purpose), after == before else { return true }
        return top > 1 || inner > catalog.count
    }

    static func entryCount(_ path: String) -> Int? {
        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.dirattr = attrgroup_t(ATTR_DIR_ENTRYCOUNT)
        var reply: (length: UInt32, count: UInt32) = (0, 0)
        let status = withUnsafeMutableBytes(of: &reply) { getattrlist(path, &request, $0.baseAddress, $0.count, 0) }
        return status == 0 && reply.length >= UInt32(MemoryLayout.size(ofValue: reply)) ? Int(reply.count) : nil
    }

    static func modified(_ path: String) -> (seconds: Int, nanoseconds: Int)? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return (info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec)
    }

    /// A total is only known when every selected set answered.
    static func total(_ sets: [String], read: (String) -> Int64? = bytes) -> Int64? {
        var total: Int64 = 0
        for set in sets {
            guard let bytes = read(set) else { return nil }
            total += bytes
        }
        return total
    }

    /// Splits sets whose asset type still matches the catalog from ones to leave alone.
    static func matching(_ sets: [String], assetType: (String) -> String? = UAFAssetType) throws
        -> (matched: [String], skipped: [(String, String)])
    {
        var matched: [String] = []
        var skipped: [(String, String)] = []
        for name in sets {
            guard let known = AppleIntelligenceCatalog.modelSet(name) else {
                throw AppleIntelligenceFailure.message("unknown model set \(name)")
            }
            let type = assetType(name)
            if type == known.assetType {
                matched.append(name)
            } else if let type {
                skipped.append((name, "its asset type is \(type) on this version of macOS, so it was left alone"))
            } else {
                skipped.append((name, "not found on this version of macOS, so it was left alone"))
            }
        }
        return (matched, skipped)
    }

    enum ResetOutcome: Equatable {
        case done
        case locked
        case noAnswer
        case failed(String)
    }

    /// Removes downloaded models for the named sets, one set per request.
    @discardableResult
    static func remove(_ sets: [String], timeout: TimeInterval = 120, retryDelays: [TimeInterval] = [5, 15]) throws
        -> [(String, String)]
    {
        guard !sets.isEmpty else { throw AppleIntelligenceFailure.message("no model sets selected") }
        var (matched, failed) = try matching(sets)
        for name in matched where present(name) {
            switch retrying({ reset(name, timeout: timeout) }, delays: retryDelays) {
            case .done: break
            case .locked: failed.append((name, lockedReason))
            case .noAnswer: failed.append((name, "no answer in \(Int(timeout)) seconds"))
            case .failed(let reason): if present(name) { failed.append((name, reason)) }
            }
        }
        return failed
    }

    static func retrying(_ attempt: () -> ResetOutcome, delays: [TimeInterval],
                         sleep: (TimeInterval) -> Void = Thread.sleep) -> ResetOutcome {
        var outcome = attempt()
        for delay in delays where outcome == .locked {
            sleep(delay)
            outcome = attempt()
        }
        return outcome
    }

    static func reset(_ name: String, timeout: TimeInterval) -> ResetOutcome {
        let done = DispatchSemaphore(value: 0)
        var failure: NSError?
        UAFResetAssetSets([name]) { error in
            failure = error as NSError?
            done.signal()
        }
        if done.wait(timeout: .now() + timeout) != .success { return .noAnswer }
        guard let failure else { return .done }
        return isLocked(failure) ? .locked : .failed("\(failure.localizedDescription) (\(failure.domain) \(failure.code))")
    }

    static func isLocked(_ error: NSError) -> Bool {
        error.userInfo["currentLockUsage"] != nil || error.localizedDescription.contains("current locks")
    }
}

// MARK: - Feature state

enum AppleIntelligenceFeatureState: Equatable, Sendable {
    case lockedOff, off, on, unknown

    var isOff: Bool { self == .lockedOff || self == .off }
}

enum AppleIntelligenceSettings {
    static func state(_ feature: AppleIntelligenceFeature) -> AppleIntelligenceFeatureState {
        let forced =
            feature.restrictions.allSatisfy { isForced("com.apple.applicationaccess", $0, value: false) }
            && feature.preferences.allSatisfy { isForced($0.domain, $0.key, value: $0.off) }
        let locked = forced && (!feature.restrictions.isEmpty || !feature.preferences.isEmpty)
        if locked || lockedByProfile(feature) { return .lockedOff }
        if !feature.preferences.isEmpty,
           feature.preferences.allSatisfy({ value($0.domain, $0.key) == $0.off }) {
            return .off
        }
        // A feature that is only models is on while its models are on disk.
        if feature.restrictions.isEmpty && feature.preferences.isEmpty {
            return modelState(feature.modelSets)
        }
        return .on
    }

    /// Pure helper used by tests.
    static func modelState(_ sets: [String], read: (String) -> Int64? = AppleIntelligenceModels.bytes) -> AppleIntelligenceFeatureState {
        let readings = sets.map(read)
        if readings.contains(where: { ($0 ?? 0) > 0 }) { return .on }
        return readings.allSatisfy { $0 == 0 } ? .off : .unknown
    }

    static func lockedByProfile(_ feature: AppleIntelligenceFeature) -> Bool {
        guard feature.restrictions.isEmpty, feature.preferences.isEmpty else { return false }
        let profile = AppleIntelligenceProfile.installed()
        return profile.on && profile.ai && !profile.kept.contains(feature.id)
    }

    static func isForced(_ domain: String, _ key: String, value: Bool) -> Bool {
        CFPreferencesAppSynchronize(domain as CFString)
        return CFPreferencesAppValueIsForced(key as CFString, domain as CFString)
            && self.value(domain, key) == value
    }

    static func value(_ domain: String, _ key: String) -> Bool? {
        CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? Bool
    }
}
