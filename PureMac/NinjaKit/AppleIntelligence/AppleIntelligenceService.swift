import Combine
import Foundation

/// Pure, injectable model-removal verification shared by the service and tests.
enum AppleIntelligenceRemovalLogic {
    static func removeModels(
        _ sets: [String], before: Int64?,
        remove: ([String]) throws -> [(String, String)],
        total: @escaping ([String]) -> Int64?,
        wait: (() -> Bool) -> Bool
    ) rethrows -> AppleIntelligenceModelRemovalResult {
        if sets.isEmpty || before == 0 {
            return AppleIntelligenceModelRemovalResult(before: before, after: 0, failures: [], verified: true)
        }
        let failures = try remove(sets).map { name, reason in "\(name): \(reason)" }
        var after: Int64?
        let verified = wait {
            after = total(sets)
            return after == 0
        }
        return AppleIntelligenceModelRemovalResult(before: before, after: after, failures: failures, verified: verified)
    }
}

// MARK: - Apple Intelligence service (MacNinja × RemoveMacAI)

@MainActor
final class AppleIntelligenceService: ObservableObject {
    struct Outcome: Equatable {
        var problems: [String]
        var freedBytes: Int64?
        var message: String
    }

    enum Phase: Equatable {
        case idle
        case preparingProfile
        case awaitingProfileApproval
        case deletingModels
        case awaitingProfileRemoval
        case finished(Outcome)
    }

    let features: [AppleIntelligenceFeature]
    let modelSets: [AppleIntelligenceModelSet]

    @Published private(set) var featureStates: [String: AppleIntelligenceFeatureState] = [:]
    @Published private(set) var modelBytes: [String: Int64] = [:]
    @Published private(set) var modelsAvailable = false
    @Published private(set) var loadingModels = false
    @Published private(set) var profile = AppleIntelligenceProfile.Installed()
    @Published var keepFeatures: Set<String> = []
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var statusMessage: String?
    @Published private(set) var errorMessage: String?
    @Published private(set) var lastFreedBytes: Int64?
    @Published private(set) var lastProblems: [String] = []

    private var cancelRequested = false
    private var loadGeneration = 0
    private var loadTask: Task<Void, Never>?
    private var runTask: Task<Void, Never>?

    init() {
        features = AppleIntelligenceCatalog.availableFeatures
        modelSets = AppleIntelligenceCatalog.availableModelSets
        profile = AppleIntelligenceProfile.installed()
        if profile.on && profile.ai { keepFeatures = profile.kept }
        reloadFeatureStates()
    }

    deinit {
        loadTask?.cancel()
        runTask?.cancel()
    }

    // MARK: Derived state

    var isSupported: Bool { !features.isEmpty }
    var isProfileInstalled: Bool { profile.on && profile.ai }
    var isBusy: Bool {
        switch phase {
        case .preparingProfile, .awaitingProfileApproval, .deletingModels, .awaitingProfileRemoval: return true
        default: return false
        }
    }
    var isFinished: Bool {
        if case .finished = phase { return true }
        return false
    }
    var isAwaitingApproval: Bool { phase == .awaitingProfileApproval }
    var isAwaitingRemoval: Bool { phase == .awaitingProfileRemoval }
    var isDeletingModels: Bool { phase == .deletingModels }

    var modelTotal: Int64 {
        modelSets.reduce(0) { $0 + (modelBytes[$1.name] ?? 0) }
    }

    /// Models on disk that no kept feature needs.
    var leftoverBytes: Int64 {
        guard let kept = profile.contents?.ai else { return 0 }
        return AppleIntelligenceCatalog.setsToRemove(keeping: kept).reduce(0) { $0 + (modelBytes[$1] ?? 0) }
    }

    /// Models that would be removed with the current "keep" selection.
    var potentialFreedBytes: Int64 {
        AppleIntelligenceCatalog.setsToRemove(keeping: keepFeatures).reduce(0) { $0 + (modelBytes[$1] ?? 0) }
    }

    var setsToRemoveForSelection: [String] {
        AppleIntelligenceCatalog.setsToRemove(keeping: keepFeatures)
    }

    var pendingProfileChange: Bool {
        AppleIntelligenceProfile.Contents(ai: keepFeatures) != (profile.contents ?? AppleIntelligenceProfile.Contents(ai: nil))
    }

    var keptCount: Int { keepFeatures.count }

    var enabledFeatureCount: Int {
        features.filter { keepFeatures.contains($0.id) == false }.count
    }

    var statusHeadline: String {
        guard isSupported else { return "Not available on this Mac" }
        if profile.on && profile.ai {
            return keepFeatures.isEmpty ? "Apple Intelligence is off" : "Apple Intelligence is partly off"
        }
        return "Apple Intelligence is on"
    }

    var statusDetail: String {
        guard isSupported else {
            return "Apple Intelligence removal needs \(AppleIntelligenceCatalog.minimumOS). This Mac is running \(AppleIntelligenceCatalog.currentOSDescription)."
        }
        if profile.on && profile.ai {
            if leftoverBytes > 0 {
                return "\(formatBytes(leftoverBytes)) of models are still on disk. macOS won't download more."
            }
            if keepFeatures.isEmpty {
                return "Its models are gone and macOS won't download them again."
            }
            let keptModels = modelTotal - leftoverBytes
            if keptModels > 0 {
                return "\(keepFeatures.count) feature\(keepFeatures.count == 1 ? " is" : "s are") kept on and need \(formatBytes(keptModels)) of models."
            }
            return "\(keepFeatures.count) feature\(keepFeatures.count == 1 ? " is" : "s are") kept on. Everything else is off."
        }
        if loadingModels { return "Checking how much space its models take…" }
        if modelTotal > 0 {
            return "Its models take \(formatBytes(modelTotal)) on this Mac, whether you use them or not."
        }
        return "Turn off the features you don't use, delete their models and block them from downloading again."
    }

    /// Short one-liner for the Overview feature card.
    var overviewSummary: String {
        guard isSupported else {
            return "Turn off Apple Intelligence and delete its models on supported Macs."
        }
        if profile.on && profile.ai {
            if leftoverBytes > 0 { return "\(formatBytes(leftoverBytes)) of leftover models can be removed" }
            return keepFeatures.isEmpty
                ? "Off · models removed and downloads blocked"
                : "Off · \(keepFeatures.count) feature\(keepFeatures.count == 1 ? "" : "s") kept on"
        }
        if loadingModels { return "Checking Apple Intelligence models…" }
        if modelTotal > 0 { return "\(formatBytes(modelTotal)) of models on disk · turn off what you don't use" }
        return "Turn off Apple Intelligence and stop its models downloading again"
    }

    func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = bytes >= 1_000_000_000 ? [.useGB] : (bytes >= 1_000_000 ? [.useMB] : [.useKB])
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: max(0, bytes))
    }

    func featureState(for feature: AppleIntelligenceFeature) -> AppleIntelligenceFeatureState {
        featureStates[feature.id] ?? .unknown
    }

    func setKeep(_ feature: AppleIntelligenceFeature, keep: Bool) {
        if keep { keepFeatures.insert(feature.id) } else { keepFeatures.remove(feature.id) }
    }

    // MARK: Refresh

    private func reloadFeatureStates() {
        var states: [String: AppleIntelligenceFeatureState] = [:]
        for feature in features {
            states[feature.id] = AppleIntelligenceSettings.state(feature)
        }
        featureStates = states
    }

    func refresh() {
        profile = AppleIntelligenceProfile.installed()
        if !isBusy {
            keepFeatures = profile.on && profile.ai ? profile.kept : keepFeatures
        }
        reloadFeatureStates()
        loadModels()
    }

    func loadModels() {
        loadGeneration &+= 1
        let generation = loadGeneration
        loadTask?.cancel()
        guard isSupported else {
            modelsAvailable = false
            loadingModels = false
            modelBytes = [:]
            return
        }
        loadingModels = true
        loadTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> (Bool, [String: Int64]) in
                let available = AppleIntelligenceModels.available()
                var bytes: [String: Int64] = [:]
                if available {
                    for set in AppleIntelligenceCatalog.availableModelSets {
                        if let b = AppleIntelligenceModels.bytes(set.name) { bytes[set.name] = b }
                    }
                }
                return (available, bytes)
            }.value
            guard let self, generation == self.loadGeneration else { return }
            self.modelsAvailable = result.0
            self.modelBytes = result.1
            self.loadingModels = false
        }
    }

    // MARK: Turn off Apple Intelligence

    func turnOff() {
        guard isSupported, !isBusy else { return }
        cancelRequested = false
        errorMessage = nil
        statusMessage = nil
        lastFreedBytes = nil
        lastProblems = []
        let target = AppleIntelligenceProfile.Contents(ai: keepFeatures)
        runTask = Task { [weak self] in await self?.runTurnOff(target: target) }
    }

    private func runTurnOff(target: AppleIntelligenceProfile.Contents) async {
        phase = .preparingProfile
        var problems: [String] = []

        // 1. Install the configuration profile that switches features off and
        //    blocks removed models from downloading again.
        if !AppleIntelligenceProfile.matches(target) {
            do {
                try AppleIntelligenceProfile.present(target)
            } catch {
                errorMessage = "Could not write the configuration profile: \(error.localizedDescription)"
                phase = .idle
                return
            }
            AppleIntelligenceProfile.openProfilesSettings()
            phase = .awaitingProfileApproval
            let approved = await waitFor(condition: { AppleIntelligenceProfile.matches(target) }, timeout: 600)
            if !approved {
                if cancelRequested {
                    statusMessage = "Cancelled. The profile was not approved, so nothing changed."
                } else {
                    errorMessage = "The profile wasn't approved, so Apple Intelligence wasn't changed. Approve it in System Settings > General > Device Management, then try again."
                }
                phase = .idle
                return
            }
        }

        // 2. Delete the models now that the profile blocks their downloads.
        phase = .deletingModels
        let sets = setsToRemoveForSelection.filter { AppleIntelligenceModels.present($0) }
        let report = await Task.detached(priority: .userInitiated) {
            Self.deleteModelsSync(sets)
        }.value
        problems += report.problems
        lastFreedBytes = report.freed
        lastProblems = problems

        profile = AppleIntelligenceProfile.installed()
        reloadFeatureStates()
        let message: String
        if problems.isEmpty {
            if keepFeatures.isEmpty {
                message = "Apple Intelligence is off. Its models were removed and macOS can't download them again."
            } else {
                message = "Apple Intelligence is off except the kept feature\(keepFeatures.count == 1 ? "" : "s"). Models no longer needed were removed."
            }
            errorMessage = nil
        } else {
            message = "Apple Intelligence is off, but some steps need attention."
            errorMessage = problems.joined(separator: " ")
        }
        statusMessage = message
        phase = .finished(Outcome(problems: problems, freedBytes: report.freed, message: message))
        loadModels()
    }

    /// Deletes models left on disk while Apple Intelligence is already off.
    func deleteLeftoverModels() {
        guard isSupported, !isBusy, let kept = profile.contents?.ai else { return }
        cancelRequested = false
        errorMessage = nil
        statusMessage = nil
        lastFreedBytes = nil
        lastProblems = []
        let sets = AppleIntelligenceCatalog.setsToRemove(keeping: kept).filter { AppleIntelligenceModels.present($0) }
        runTask = Task { [weak self] in
            guard let self else { return }
            self.phase = .deletingModels
            let report = await Task.detached(priority: .userInitiated) {
                Self.deleteModelsSync(sets)
            }.value
            self.lastFreedBytes = report.freed
            self.lastProblems = report.problems
            if report.problems.isEmpty {
                let freed = report.freed.map { " Freed \(self.formatBytes($0))." } ?? ""
                self.statusMessage = "Leftover models were removed.\(freed)"
                self.errorMessage = nil
            } else {
                self.statusMessage = "Some leftover models could not be removed yet."
                self.errorMessage = report.problems.joined(separator: " ")
            }
            self.phase = .finished(Outcome(problems: report.problems, freedBytes: report.freed, message: self.statusMessage ?? ""))
            self.profile = AppleIntelligenceProfile.installed()
            self.reloadFeatureStates()
            self.loadModels()
        }
    }

    // MARK: Turn back on / remove profile

    /// macOS only lets the person remove a configuration profile, so open
    /// System Settings at Device Management and wait until it's gone.
    func turnBackOn() {
        guard isProfileInstalled, !isBusy else { return }
        cancelRequested = false
        errorMessage = nil
        statusMessage = nil
        AppleIntelligenceProfile.openProfilesSettings()
        phase = .awaitingProfileRemoval
        runTask = Task { [weak self] in
            guard let self else { return }
            let removed = await self.waitFor(condition: { !AppleIntelligenceProfile.installed().on }, timeout: 600)
            if self.cancelRequested {
                self.statusMessage = "Cancelled. The profile is still installed."
                self.phase = .idle
                return
            }
            if removed {
                self.keepFeatures = []
                self.profile = AppleIntelligenceProfile.installed()
                self.reloadFeatureStates()
                self.statusMessage = "The profile was removed. Apple Intelligence is back on, and macOS downloads models again when a feature needs them."
                self.errorMessage = nil
                self.phase = .idle
                self.loadModels()
            } else {
                self.errorMessage = "The MacNinja Apple Intelligence profile is still installed. Remove it in System Settings > General > Device Management."
                self.phase = .idle
            }
        }
    }

    func cancel() {
        cancelRequested = true
    }

    func openProfilesSettings() {
        AppleIntelligenceProfile.openProfilesSettings()
    }

    func dismissOutcome() {
        if case .finished = phase { phase = .idle }
    }

    // MARK: Waiting / deletion helpers

    private func waitFor(condition: @escaping () -> Bool, timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            if cancelRequested { return false }
            try? await Task.sleep(nanoseconds: 700_000_000)
        }
        return condition()
    }

    struct DeletionReport: Sendable {
        let problems: [String]
        let freed: Int64?
    }

    nonisolated static func deleteModelsSync(_ sets: [String]) -> DeletionReport {
        guard !sets.isEmpty else { return DeletionReport(problems: [], freed: 0) }
        guard AppleIntelligenceModels.available() else {
            return DeletionReport(problems: ["Apple's asset service didn't answer, so the models stay for now."], freed: nil)
        }
        var problems: [String] = []
        var removing = sets
        do {
            let split = try AppleIntelligenceModels.matching(sets)
            removing = split.matched
            problems += split.skipped.map { name, reason in
                "\(AppleIntelligenceCatalog.modelSet(name)?.title ?? name) stayed: \(reason)"
            }
        } catch {
            return DeletionReport(problems: [error.localizedDescription], freed: nil)
        }
        let before = AppleIntelligenceModels.total(removing)
        do {
            let result = try AppleIntelligenceRemovalLogic.removeModels(
                removing, before: before,
                remove: { try AppleIntelligenceModels.remove($0, timeout: 60, retryDelays: [3, 8]) },
                total: { AppleIntelligenceModels.total($0) },
                wait: { condition in waitUntilVerified(condition, timeout: 30) }
            )
            problems += result.failures
            if !result.verified {
                problems.append("Removal couldn't be confirmed yet. Check again in a minute.")
            }
            return DeletionReport(problems: problems, freed: result.deletedBytes)
        } catch {
            return DeletionReport(problems: problems + [error.localizedDescription], freed: nil)
        }
    }

    nonisolated static func waitUntilVerified(_ condition: () -> Bool, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 1.0)
        }
        return condition()
    }
}
