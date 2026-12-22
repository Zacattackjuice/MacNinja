import Foundation

// MARK: - Apple Intelligence removal catalog (adapted from RemoveMacAI, MIT)
//
// Only the Apple Intelligence part of RemoveMacAI is integrated into MacNinja:
// feature switches/restrictions, model-set catalog, configuration-profile
// generation and asset-service model removal. Tweaks, storage cleanup,
// background items, knowledge graph and Pro features are intentionally left
// out. Original: https://github.com/omlahore/RemoveMacAI (MIT) and pared by
// 4evy (MIT). See docs/REMOVEMACAI-LICENSE.txt.

/// A preference the profile forces while a feature is off.
struct AppleIntelligenceForcedPreference: Equatable, Sendable {
    let domain: String
    let key: String
    let off: Bool
}

struct AppleIntelligenceFeature: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let blurb: String
    let restrictions: [String]
    let preferences: [AppleIntelligenceForcedPreference]
    let modelSets: [String]
    let sinceMajor: Int
    let sinceMinor: Int

    init(id: String, title: String, blurb: String, restrictions: [String],
         preferences: [AppleIntelligenceForcedPreference] = [], modelSets: [String],
         since: (Int, Int) = (15, 1)) {
        self.id = id
        self.title = title
        self.blurb = blurb
        self.restrictions = restrictions
        self.preferences = preferences
        self.modelSets = modelSets
        self.sinceMajor = since.0
        self.sinceMinor = since.1
    }

    func isSupported(by version: OperatingSystemVersion) -> Bool {
        (version.majorVersion, version.minorVersion) >= (sinceMajor, sinceMinor)
    }
}

/// A downloadable model set in Apple's asset service.
struct AppleIntelligenceModelSet: Identifiable, Equatable, Sendable {
    let name: String
    let assetType: String
    let title: String
    var id: String { name }
}

enum AppleIntelligenceCatalog {
    static let foundationModels = "com.apple.modelcatalog"
    static let visualModels = "com.apple.MobileAsset.UAF.FM.Visual"
    static let codeModels = "com.apple.MobileAsset.UAF.FM.CodeLM"
    static let cleanUpModels = "com.apple.MobileAsset.UAF.Photos.MagicCleanup"
    static let spatialModels = "com.apple.MobileAsset.UAF.Photos.SpatialPhotosRelive"

    static let minimumOS = "macOS 15.1 or later"

    static let modelSets: [AppleIntelligenceModelSet] = [
        AppleIntelligenceModelSet(
            name: foundationModels, assetType: "com.apple.MobileAsset.UAF.FM.GenerativeModels",
            title: "Apple Intelligence foundation models"),
        AppleIntelligenceModelSet(name: visualModels, assetType: visualModels, title: "Image and Genmoji models"),
        AppleIntelligenceModelSet(name: spatialModels, assetType: spatialModels, title: "Spatial Photos models"),
        AppleIntelligenceModelSet(name: cleanUpModels, assetType: cleanUpModels, title: "Photos Clean Up models"),
        AppleIntelligenceModelSet(name: codeModels, assetType: codeModels, title: "Xcode code completion models")
    ]

    static let features: [AppleIntelligenceFeature] = [
        AppleIntelligenceFeature(
            id: "siri", title: "Siri and Siri AI",
            blurb: "The voice assistant. Keep it and basic Siri still works without the big models.",
            restrictions: ["allowAssistant"],
            preferences: [
                AppleIntelligenceForcedPreference(domain: "com.apple.assistant.support", key: "Assistant Enabled", off: false),
                AppleIntelligenceForcedPreference(domain: "com.apple.Siri", key: "StatusMenuVisible", off: false),
                AppleIntelligenceForcedPreference(domain: "com.apple.Siri", key: "VoiceTriggerUserEnabled", off: false)
            ],
            modelSets: [foundationModels]),
        AppleIntelligenceFeature(
            id: "chatgpt", title: "ChatGPT and other AI extensions",
            blurb: "Lets Siri and Writing Tools hand requests to ChatGPT.",
            restrictions: ["allowExternalIntelligenceIntegrations", "allowExternalIntelligenceIntegrationsSignIn"],
            modelSets: [], since: (15, 2)),
        AppleIntelligenceFeature(
            id: "writing-tools", title: "Writing Tools",
            blurb: "Rewrites, proofreads and summarizes text you select.",
            restrictions: ["allowWritingTools"], modelSets: [foundationModels]),
        AppleIntelligenceFeature(
            id: "genmoji", title: "Genmoji",
            blurb: "Makes new emoji from a description.",
            restrictions: ["allowGenmoji"], modelSets: [foundationModels, visualModels]),
        AppleIntelligenceFeature(
            id: "image-playground", title: "Image Playground",
            blurb: "Generates pictures from a prompt.",
            restrictions: ["allowImagePlayground"], modelSets: [foundationModels, visualModels]),
        AppleIntelligenceFeature(
            id: "mail", title: "Mail summaries and smart replies",
            blurb: "Summarizes emails and suggests replies in Mail.",
            restrictions: ["allowMailSummary", "allowMailSmartReplies"],
            preferences: [
                AppleIntelligenceForcedPreference(domain: "group.com.apple.mail", key: "DisableAutomaticMessageSummarization", off: true),
                AppleIntelligenceForcedPreference(domain: "group.com.apple.mail", key: "PersonalizedSmartReplies", off: false)
            ],
            modelSets: [foundationModels]),
        AppleIntelligenceFeature(
            id: "notification-summaries", title: "Notification summaries",
            blurb: "Condenses a stack of notifications into one line.",
            restrictions: [],
            preferences: [AppleIntelligenceForcedPreference(domain: "group.com.apple.usernoted", key: "summarize_previews", off: false)],
            modelSets: [foundationModels]),
        AppleIntelligenceFeature(
            id: "messages-summaries", title: "Messages summaries",
            blurb: "Summarizes long conversations in Messages.",
            restrictions: [],
            preferences: [AppleIntelligenceForcedPreference(domain: "com.apple.MobileSMS", key: "messageSummarizationEnabled", off: false)],
            modelSets: [foundationModels]),
        AppleIntelligenceFeature(
            id: "safari-summaries", title: "Safari summaries",
            blurb: "Summarizes web pages in Safari.",
            restrictions: ["allowSafariSummary"], modelSets: [foundationModels], since: (15, 4)),
        AppleIntelligenceFeature(
            id: "notes-summaries", title: "Notes transcription summaries",
            blurb: "Summarizes recordings and transcripts in Notes.",
            restrictions: ["allowNotesTranscriptionSummary"], modelSets: [foundationModels], since: (15, 3)),
        AppleIntelligenceFeature(
            id: "inline-predictions", title: "Inline text predictions",
            blurb: "Suggests the rest of a word or sentence as you type.",
            restrictions: [],
            preferences: [AppleIntelligenceForcedPreference(domain: ".GlobalPreferences", key: "NSAutomaticInlinePredictionEnabled", off: false)],
            modelSets: []),
        AppleIntelligenceFeature(
            id: "spatial-photos", title: "Spatial Photos",
            blurb: "Turns flat photos into 3D spatial scenes.",
            restrictions: [],
            preferences: [AppleIntelligenceForcedPreference(domain: "com.apple.spatialphotosrelive", key: "LocallyDisabled", off: true)],
            modelSets: [spatialModels], since: (26, 0)),
        AppleIntelligenceFeature(
            id: "photos-clean-up", title: "Photos Clean Up",
            blurb: "Removes objects from photos in Photos.",
            restrictions: [], modelSets: [cleanUpModels]),
        AppleIntelligenceFeature(
            id: "xcode-completion", title: "Xcode predictive code completion",
            blurb: "Predicts code as you type in Xcode.",
            restrictions: [], modelSets: [codeModels])
    ]

    static func feature(_ id: String) -> AppleIntelligenceFeature? {
        features.first { $0.id == id }
    }

    static func modelSet(_ name: String) -> AppleIntelligenceModelSet? {
        modelSets.first { $0.name == name }
    }

    static func supportedFeatures(for version: OperatingSystemVersion) -> [AppleIntelligenceFeature] {
        features.filter { $0.isSupported(by: version) }
    }

    static func supportedModelSets(for version: OperatingSystemVersion) -> [AppleIntelligenceModelSet] {
        let supported = supportedFeatures(for: version)
        return modelSets.filter { set in
            supported.contains { $0.modelSets.contains(set.name) }
        }
    }

    /// The features this macOS has. On older releases (including macOS 14 and
    /// earlier) this is empty and the UI explains the requirement instead of
    /// offering switches with keys the system ignores.
    static var availableFeatures: [AppleIntelligenceFeature] {
        supportedFeatures(for: ProcessInfo.processInfo.operatingSystemVersion)
    }

    static var availableModelSets: [AppleIntelligenceModelSet] {
        supportedModelSets(for: ProcessInfo.processInfo.operatingSystemVersion)
    }

    /// Model sets to remove: every available set whose features are all being
    /// turned off. A set a kept feature still needs stays on disk.
    static func setsToRemove(keeping kept: Set<String>,
                             version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> [String] {
        let features = supportedFeatures(for: version)
        return supportedModelSets(for: version).map(\.name).filter { set in
            let users = features.filter { $0.modelSets.contains(set) }
            return !users.isEmpty && users.allSatisfy { !kept.contains($0.id) }
        }
    }

    static var isCurrentOSSupported: Bool {
        !availableFeatures.isEmpty
    }

    static var currentOSDescription: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(version.majorVersion).\(version.minorVersion)"
    }
}
