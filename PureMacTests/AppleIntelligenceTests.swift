import XCTest
@testable import PureMac

final class AppleIntelligenceTests: XCTestCase {
    private let v15_1 = OperatingSystemVersion(majorVersion: 15, minorVersion: 1, patchVersion: 0)
    private let v15_4 = OperatingSystemVersion(majorVersion: 15, minorVersion: 4, patchVersion: 0)
    private let v26_0 = OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0)

    // MARK: Catalog / OS gating

    func testSupportedFeaturesFollowmacOSVersion() {
        let ids15_1 = Set(AppleIntelligenceCatalog.supportedFeatures(for: v15_1).map(\.id))
        XCTAssertTrue(ids15_1.contains("siri"))
        XCTAssertTrue(ids15_1.contains("writing-tools"))
        XCTAssertTrue(ids15_1.contains("genmoji"))
        XCTAssertTrue(ids15_1.contains("image-playground"))
        XCTAssertTrue(ids15_1.contains("mail"))
        XCTAssertTrue(ids15_1.contains("notification-summaries"))
        XCTAssertTrue(ids15_1.contains("messages-summaries"))
        XCTAssertTrue(ids15_1.contains("inline-predictions"))
        XCTAssertTrue(ids15_1.contains("photos-clean-up"))
        XCTAssertTrue(ids15_1.contains("xcode-completion"))
        // Features introduced after 15.1 are hidden on 15.1.
        XCTAssertFalse(ids15_1.contains("chatgpt"))
        XCTAssertFalse(ids15_1.contains("notes-summaries"))
        XCTAssertFalse(ids15_1.contains("safari-summaries"))
        XCTAssertFalse(ids15_1.contains("spatial-photos"))
        XCTAssertEqual(ids15_1.count, 10)

        let ids15_4 = Set(AppleIntelligenceCatalog.supportedFeatures(for: v15_4).map(\.id))
        XCTAssertTrue(ids15_4.isSuperset(of: ["chatgpt", "notes-summaries", "safari-summaries"]))
        XCTAssertFalse(ids15_4.contains("spatial-photos"))

        let ids26 = Set(AppleIntelligenceCatalog.supportedFeatures(for: v26_0).map(\.id))
        XCTAssertTrue(ids26.contains("spatial-photos"))
        XCTAssertEqual(ids26.count, AppleIntelligenceCatalog.features.count)
    }

    func testModelSetsFollowSupportedFeatures() {
        let sets15_1 = Set(AppleIntelligenceCatalog.supportedModelSets(for: v15_1).map(\.name))
        XCTAssertTrue(sets15_1.contains(AppleIntelligenceCatalog.foundationModels))
        XCTAssertTrue(sets15_1.contains(AppleIntelligenceCatalog.visualModels))
        XCTAssertTrue(sets15_1.contains(AppleIntelligenceCatalog.cleanUpModels))
        XCTAssertTrue(sets15_1.contains(AppleIntelligenceCatalog.codeModels))
        // Spatial Photos only exists from macOS 26.
        XCTAssertFalse(sets15_1.contains(AppleIntelligenceCatalog.spatialModels))

        let sets26 = Set(AppleIntelligenceCatalog.supportedModelSets(for: v26_0).map(\.name))
        XCTAssertTrue(sets26.contains(AppleIntelligenceCatalog.spatialModels))
        XCTAssertEqual(sets26.count, AppleIntelligenceCatalog.modelSets.count)
    }

    func testSetsToRemoveRespectsKeptFeatures() {
        let all15_1 = AppleIntelligenceCatalog.setsToRemove(keeping: [], version: v15_1)
        XCTAssertEqual(Set(all15_1), [
            AppleIntelligenceCatalog.foundationModels,
            AppleIntelligenceCatalog.visualModels,
            AppleIntelligenceCatalog.cleanUpModels,
            AppleIntelligenceCatalog.codeModels
        ])

        // Keeping Siri keeps the foundation models but frees the others.
        let keepSiri = AppleIntelligenceCatalog.setsToRemove(keeping: ["siri"], version: v15_1)
        XCTAssertFalse(keepSiri.contains(AppleIntelligenceCatalog.foundationModels))
        XCTAssertTrue(keepSiri.contains(AppleIntelligenceCatalog.visualModels))
        XCTAssertTrue(keepSiri.contains(AppleIntelligenceCatalog.cleanUpModels))
        XCTAssertTrue(keepSiri.contains(AppleIntelligenceCatalog.codeModels))

        // Keeping Xcode keeps only the code-completion models.
        let keepXcode = Set(AppleIntelligenceCatalog.setsToRemove(keeping: ["xcode-completion"], version: v15_1))
        XCTAssertTrue(keepXcode.contains(AppleIntelligenceCatalog.foundationModels))
        XCTAssertFalse(keepXcode.contains(AppleIntelligenceCatalog.codeModels))

        // Visual models stay if either Genmoji or Image Playground is kept.
        let keepGenmoji = Set(AppleIntelligenceCatalog.setsToRemove(keeping: ["genmoji"], version: v15_1))
        XCTAssertFalse(keepGenmoji.contains(AppleIntelligenceCatalog.visualModels))
        let keepPlayground = Set(AppleIntelligenceCatalog.setsToRemove(keeping: ["image-playground"], version: v15_1))
        XCTAssertFalse(keepPlayground.contains(AppleIntelligenceCatalog.visualModels))

        // On macOS 26 the spatial set joins the removal list unless kept.
        let all26 = Set(AppleIntelligenceCatalog.setsToRemove(keeping: [], version: v26_0))
        XCTAssertTrue(all26.contains(AppleIntelligenceCatalog.spatialModels))
        let keepSpatial = Set(AppleIntelligenceCatalog.setsToRemove(keeping: ["spatial-photos"], version: v26_0))
        XCTAssertFalse(keepSpatial.contains(AppleIntelligenceCatalog.spatialModels))
    }

    func testEveryFeatureHasTitleBlurbAndValidModelReferences() {
        XCTAssertFalse(AppleIntelligenceCatalog.features.isEmpty)
        for feature in AppleIntelligenceCatalog.features {
            XCTAssertFalse(feature.title.isEmpty)
            XCTAssertFalse(feature.blurb.isEmpty)
            XCTAssertTrue(!feature.restrictions.isEmpty || !feature.preferences.isEmpty || !feature.modelSets.isEmpty,
                          "\(feature.id) should have a restriction, preference or model set")
            for set in feature.modelSets {
                XCTAssertNotNil(AppleIntelligenceCatalog.modelSet(set), "\(feature.id) references unknown model set \(set)")
            }
        }
        XCTAssertEqual(Set(AppleIntelligenceCatalog.features.map(\.id)).count, AppleIntelligenceCatalog.features.count)
    }

    // MARK: Profile generation

    private func profilePlist(keeping kept: Set<String>, version: OperatingSystemVersion) throws -> [String: Any] {
        let data = try AppleIntelligenceProfile.data(keeping: kept, version: version)
        let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        return try XCTUnwrap(plist as? [String: Any])
    }

    private func forcedPreferences(in profile: [String: Any]) -> [String: [String: Any]] {
        var result: [String: [String: Any]] = [:]
        for payload in profile["PayloadContent"] as? [[String: Any]] ?? [] {
            guard payload["PayloadType"] as? String == "com.apple.ManagedClient.preferences",
                  let content = payload["PayloadContent"] as? [String: Any] else { continue }
            for (domain, value) in content {
                guard let domainDict = value as? [String: Any],
                      let forced = domainDict["Forced"] as? [[String: Any]],
                      let settings = forced.first?["mcx_preference_settings"] as? [String: Any] else { continue }
                result[domain] = settings
            }
        }
        return result
    }

    private func restrictions(in profile: [String: Any]) -> [String: Any] {
        for payload in profile["PayloadContent"] as? [[String: Any]] ?? [] {
            // Restriction keys live directly on the applicationaccess payload.
            if payload["PayloadType"] as? String == "com.apple.applicationaccess" {
                return payload
            }
        }
        return [:]
    }

    func testProfileTurnsOffFeaturesAndBlocksModelDownloads() throws {
        let profile = try profilePlist(keeping: [], version: v15_1)
        XCTAssertEqual(profile["PayloadType"] as? String, "Configuration")
        XCTAssertEqual(profile["PayloadIdentifier"] as? String, AppleIntelligenceProfile.identifier)
        XCTAssertEqual(profile["PayloadDisplayName"] as? String, AppleIntelligenceProfile.displayName)
        XCTAssertEqual(profile["PayloadScope"] as? String, "System")
        XCTAssertEqual(profile["PayloadRemovalDisallowed"] as? Bool, false)

        let restrictions = restrictions(in: profile)
        XCTAssertEqual(restrictions["allowAssistant"] as? Bool, false)
        XCTAssertEqual(restrictions["allowWritingTools"] as? Bool, false)
        XCTAssertEqual(restrictions["allowGenmoji"] as? Bool, false)
        XCTAssertEqual(restrictions["allowImagePlayground"] as? Bool, false)
        XCTAssertEqual(restrictions["allowMailSummary"] as? Bool, false)
        XCTAssertEqual(restrictions["allowMailSmartReplies"] as? Bool, false)
        // Not available on 15.1.
        XCTAssertNil(restrictions["allowSafariSummary"])
        XCTAssertNil(restrictions["allowNotesTranscriptionSummary"])

        let forced = forcedPreferences(in: profile)
        XCTAssertEqual(forced["com.apple.assistant.support"]?["Assistant Enabled"] as? Bool, false)
        XCTAssertEqual(forced["com.apple.Siri"]?["VoiceTriggerUserEnabled"] as? Bool, false)
        XCTAssertEqual(forced["group.com.apple.mail"]?["DisableAutomaticMessageSummarization"] as? Bool, true)
        XCTAssertEqual(forced["group.com.apple.mail"]?["PersonalizedSmartReplies"] as? Bool, false)
        XCTAssertEqual(forced[".GlobalPreferences"]?["NSAutomaticInlinePredictionEnabled"] as? Bool, false)
        // Spatial Photos is not available on 15.1.
        XCTAssertNil(forced["com.apple.spatialphotosrelive"]?["LocallyDisabled"])

        let download = forced[AppleIntelligenceProfile.downloadDomain]
        for set in [AppleIntelligenceCatalog.foundationModels, AppleIntelligenceCatalog.visualModels,
                    AppleIntelligenceCatalog.cleanUpModels, AppleIntelligenceCatalog.codeModels] {
            let model = try XCTUnwrap(AppleIntelligenceCatalog.modelSet(set))
            XCTAssertEqual(download?[AppleIntelligenceProfile.downloadKey(model)] as? String, AppleIntelligenceProfile.blockedURL)
        }
        // Spatial models are not blocked on 15.1.
        let spatial = try XCTUnwrap(AppleIntelligenceCatalog.modelSet(AppleIntelligenceCatalog.spatialModels))
        XCTAssertNil(download?[AppleIntelligenceProfile.downloadKey(spatial)])

        let marker = forced[AppleIntelligenceProfile.identifier]
        XCTAssertEqual(marker?["installed"] as? Bool, true)
        XCTAssertEqual(marker?["ai"] as? Bool, true)
        XCTAssertEqual(marker?["kept"] as? String, "")
        let features = try XCTUnwrap(marker?["features"] as? String)
        XCTAssertFalse(features.contains("safari-summaries"))
        XCTAssertTrue(features.contains("siri"))
    }

    func testProfileOnNewerOSAndKeptFeature() throws {
        let profile = try profilePlist(keeping: ["siri", "xcode-completion"], version: v26_0)
        let restrictions = restrictions(in: profile)
        // Kept features are not restricted.
        XCTAssertNil(restrictions["allowAssistant"])
        XCTAssertEqual(restrictions["allowWritingTools"] as? Bool, false)
        XCTAssertEqual(restrictions["allowSafariSummary"] as? Bool, false)
        XCTAssertEqual(restrictions["allowNotesTranscriptionSummary"] as? Bool, false)
        XCTAssertEqual(restrictions["allowExternalIntelligenceIntegrations"] as? Bool, false)
        let forced = forcedPreferences(in: profile)
        XCTAssertEqual(forced["com.apple.spatialphotosrelive"]?["LocallyDisabled"] as? Bool, true)
        let download = forced[AppleIntelligenceProfile.downloadDomain]
        let foundation = try XCTUnwrap(AppleIntelligenceCatalog.modelSet(AppleIntelligenceCatalog.foundationModels))
        let code = try XCTUnwrap(AppleIntelligenceCatalog.modelSet(AppleIntelligenceCatalog.codeModels))
        let visual = try XCTUnwrap(AppleIntelligenceCatalog.modelSet(AppleIntelligenceCatalog.visualModels))
        XCTAssertNil(download?[AppleIntelligenceProfile.downloadKey(foundation)], "Siri keeps foundation models")
        XCTAssertNil(download?[AppleIntelligenceProfile.downloadKey(code)], "Xcode completion keeps code models")
        XCTAssertEqual(download?[AppleIntelligenceProfile.downloadKey(visual)] as? String, AppleIntelligenceProfile.blockedURL)
        XCTAssertEqual(forced[AppleIntelligenceProfile.identifier]?["kept"] as? String, "siri,xcode-completion")
    }

    func testProfileUUIDIsStable() {
        XCTAssertEqual(AppleIntelligenceProfile.uuid("test.identifier"), AppleIntelligenceProfile.uuid("test.identifier"))
        XCTAssertNotEqual(AppleIntelligenceProfile.uuid("test.identifier"), AppleIntelligenceProfile.uuid("test.other"))
        XCTAssertEqual(AppleIntelligenceProfile.uuid("test.identifier").count, 36)
    }

    func testInstalledProfileContentsInvalidWhenStaleOrRetrying() {
        var installed = AppleIntelligenceProfile.Installed()
        installed.on = true
        installed.ai = true
        installed.kept = ["siri"]
        XCTAssertEqual(installed.contents, AppleIntelligenceProfile.Contents(ai: ["siri"]))

        installed.retries = true
        XCTAssertNil(installed.contents)
        installed.retries = false

        // A profile made on an older macOS (missing a newer feature) is stale
        // and must be reinstalled before its contents are trusted.
        installed.features = ["siri", "writing-tools"]
        XCTAssertTrue(installed.stale(against: ["siri", "writing-tools", "safari-summaries"]))
        XCTAssertFalse(installed.stale(against: ["siri", "writing-tools"]))
        installed.features = Set(AppleIntelligenceCatalog.availableFeatures.map(\.id))
        XCTAssertFalse(installed.stale)
        XCTAssertEqual(installed.contents, AppleIntelligenceProfile.Contents(ai: ["siri"]))

        var notOn = AppleIntelligenceProfile.Installed()
        notOn.ai = true
        XCTAssertNil(notOn.contents)
    }

    // MARK: Models / parsing

    func testParseInventorySumsPresentAssetsByType() {
        let info: [String: Any] = [
            "SystemAssets": [
                [
                    "isPresentOnDevice": true,
                    "metadata": [
                        "AssetType": "com.apple.MobileAsset.UAF.FM.GenerativeModels",
                        "com.apple.UnifiedAssetFramework.UnarchivedSize": 5_000_000_000
                    ]
                ],
                [
                    "isPresentOnDevice": true,
                    "metadata": [
                        "AssetType": "com.apple.MobileAsset.UAF.FM.GenerativeModels",
                        "_UnarchivedSize": "1500000000"
                    ]
                ],
                [
                    "isPresentOnDevice": false,
                    "metadata": [
                        "AssetType": "com.apple.MobileAsset.UAF.FM.Visual",
                        "com.apple.UnifiedAssetFramework.UnarchivedSize": 999_999
                    ]
                ],
                [
                    "isPresentOnDevice": true,
                    "metadata": ["AssetType": "com.apple.MobileAsset.UAF.FM.CodeLM"]
                ]
            ]
        ]
        let parsed = AppleIntelligenceModels.parseInventory(info)
        XCTAssertEqual(parsed["com.apple.MobileAsset.UAF.FM.GenerativeModels"], 6_500_000_000)
        XCTAssertNil(parsed["com.apple.MobileAsset.UAF.FM.Visual"])
        XCTAssertEqual(parsed["com.apple.MobileAsset.UAF.FM.CodeLM"], 0)
        XCTAssertTrue(AppleIntelligenceModels.parseInventory([:]).isEmpty)
    }

    func testModelTotalRequiresEverySetToAnswer() {
        let readings: [String: Int64?] = ["a": 100, "b": 50]
        XCTAssertEqual(AppleIntelligenceModels.total(["a", "b"], read: { readings[$0] ?? nil }), 150)
        XCTAssertEqual(AppleIntelligenceModels.total(["a"], read: { readings[$0] ?? nil }), 100)
        XCTAssertNil(AppleIntelligenceModels.total(["a", "missing"], read: { readings[$0] ?? nil }))
        XCTAssertEqual(AppleIntelligenceModels.total([], read: { _ in 0 }), 0)
    }

    func testMatchingSeparatesMismatchedAndUnknownSets() throws {
        let known = try XCTUnwrap(AppleIntelligenceCatalog.modelSet(AppleIntelligenceCatalog.visualModels))
        let types: [String: String?] = [
            AppleIntelligenceCatalog.visualModels: known.assetType,
            AppleIntelligenceCatalog.foundationModels: "com.apple.MobileAsset.UAF.FM.Changed"
        ]
        let split = try AppleIntelligenceModels.matching(
            [AppleIntelligenceCatalog.visualModels, AppleIntelligenceCatalog.foundationModels,
             AppleIntelligenceCatalog.spatialModels],
            assetType: { types[$0] ?? nil }
        )
        XCTAssertEqual(split.matched, [AppleIntelligenceCatalog.visualModels])
        XCTAssertEqual(split.skipped.map(\.0), [AppleIntelligenceCatalog.foundationModels, AppleIntelligenceCatalog.spatialModels])
        XCTAssertTrue(split.skipped[0].1.contains("asset type"))
        XCTAssertTrue(split.skipped[1].1.contains("not found"))

        XCTAssertThrowsError(try AppleIntelligenceModels.matching(["com.example.unknown"], assetType: { _ in nil }))
    }

    func testLockedDetection() {
        let locked = NSError(domain: "test", code: 1, userInfo: ["currentLockUsage": true])
        XCTAssertTrue(AppleIntelligenceModels.isLocked(locked))
        let message = NSError(domain: "test", code: 2, userInfo: [NSLocalizedDescriptionKey: "asset has current locks"])
        XCTAssertTrue(AppleIntelligenceModels.isLocked(message))
        let other = NSError(domain: "test", code: 3, userInfo: [NSLocalizedDescriptionKey: "something else"])
        XCTAssertFalse(AppleIntelligenceModels.isLocked(other))
    }

    func testRetryingRepeatsOnlyWhenLocked() {
        var attempts = 0
        var slept: [TimeInterval] = []
        let done = AppleIntelligenceModels.retrying({
            attempts += 1
            return attempts < 3 ? .locked : .done
        }, delays: [1, 2, 4], sleep: { slept.append($0) })
        XCTAssertEqual(done, .done)
        XCTAssertEqual(attempts, 3)
        XCTAssertEqual(slept, [1, 2])

        var failedAttempts = 0
        let failed = AppleIntelligenceModels.retrying({
            failedAttempts += 1
            return .failed("nope")
        }, delays: [1, 2], sleep: { _ in })
        XCTAssertEqual(failed, .failed("nope"))
        XCTAssertEqual(failedAttempts, 1)
    }

    func testModelStateAndFeatureState() {
        let on = AppleIntelligenceSettings.modelState(["a", "b"], read: { $0 == "a" ? 10 : 0 })
        XCTAssertEqual(on, .on)
        let off = AppleIntelligenceSettings.modelState(["a", "b"], read: { _ in 0 })
        XCTAssertEqual(off, .off)
        let unknown = AppleIntelligenceSettings.modelState(["a", "b"], read: { _ in nil })
        XCTAssertEqual(unknown, .unknown)
        XCTAssertTrue(AppleIntelligenceFeatureState.lockedOff.isOff)
        XCTAssertTrue(AppleIntelligenceFeatureState.off.isOff)
        XCTAssertFalse(AppleIntelligenceFeatureState.on.isOff)
        XCTAssertFalse(AppleIntelligenceFeatureState.unknown.isOff)
    }

    // MARK: Removal verification logic

    func testRemovalLogicEmptyOrZeroBefore() {
        var removeCalled = false
        let empty = AppleIntelligenceRemovalLogic.removeModels(
            [], before: 100, remove: { _ in removeCalled = true; return [] },
            total: { _ in nil }, wait: { _ in true }
        )
        XCTAssertTrue(empty.complete)
        XCTAssertEqual(empty.after, 0)
        XCTAssertFalse(removeCalled)

        let zero = AppleIntelligenceRemovalLogic.removeModels(
            ["a"], before: 0, remove: { _ in removeCalled = true; return [] },
            total: { _ in nil }, wait: { _ in true }
        )
        XCTAssertTrue(zero.complete)
        XCTAssertFalse(removeCalled)
    }

    func testRemovalLogicSuccessAndPartialResults() {
        let success = AppleIntelligenceRemovalLogic.removeModels(
            ["a", "b"], before: 1_000,
            remove: { _ in [] },
            total: { _ in 0 },
            wait: { condition in condition() }
        )
        XCTAssertTrue(success.complete)
        XCTAssertTrue(success.verified)
        XCTAssertEqual(success.after, 0)
        XCTAssertEqual(success.deletedBytes, 1_000)
        XCTAssertTrue(success.failures.isEmpty)

        let locked = AppleIntelligenceRemovalLogic.removeModels(
            ["a"], before: 500,
            remove: { _ in [("a", "still locked")] },
            total: { _ in 500 },
            wait: { condition in condition() }
        )
        XCTAssertFalse(locked.complete)
        XCTAssertFalse(locked.verified)
        XCTAssertEqual(locked.after, 500)
        XCTAssertEqual(locked.failures, ["a: still locked"])
        XCTAssertEqual(locked.deletedBytes, 0)

        let unknownAfter = AppleIntelligenceRemovalLogic.removeModels(
            ["a"], before: 500,
            remove: { _ in [] },
            total: { _ in nil },
            wait: { condition in condition() }
        )
        XCTAssertFalse(unknownAfter.complete)
        XCTAssertFalse(unknownAfter.verified)
        XCTAssertNil(unknownAfter.after)
        XCTAssertNil(unknownAfter.deletedBytes)
    }

    func testRemovalLogicPropagatesThrownError() {
        struct Boom: Error {}
        XCTAssertThrowsError(try AppleIntelligenceRemovalLogic.removeModels(
            ["a"], before: 100,
            remove: { _ in throw Boom() },
            total: { _ in 0 },
            wait: { _ in true }
        ))
    }

    // MARK: Service

    @MainActor
    func testServiceInitialStateReflectsOSSupport() {
        let service = AppleIntelligenceService()
        let version = ProcessInfo.processInfo.operatingSystemVersion
        if version.majorVersion < 15 || (version.majorVersion == 15 && version.minorVersion < 1) {
            XCTAssertFalse(service.isSupported)
            XCTAssertTrue(service.features.isEmpty)
            XCTAssertTrue(service.modelSets.isEmpty)
            XCTAssertTrue(service.overviewSummary.contains("supported Macs"))
            XCTAssertTrue(service.statusDetail.contains("macOS 15.1"))
            XCTAssertFalse(service.isBusy)
            service.refresh()
            XCTAssertFalse(service.loadingModels)
            service.turnOff() // no-op on unsupported systems
            XCTAssertEqual(service.phase, .idle)
        } else {
            XCTAssertTrue(service.isSupported)
            XCTAssertFalse(service.features.isEmpty)
        }
    }

    @MainActor
    func testServiceKeepSelectionAndButtonTitleHelpers() {
        let service = AppleIntelligenceService()
        guard service.isSupported else { return }
        let first = service.features[0]
        service.keepFeatures = []
        service.setKeep(first, keep: true)
        XCTAssertTrue(service.keepFeatures.contains(first.id))
        XCTAssertEqual(service.keptCount, 1)
        XCTAssertFalse(service.setsToRemoveForSelection.isEmpty)
        service.setKeep(first, keep: false)
        XCTAssertFalse(service.keepFeatures.contains(first.id))
        XCTAssertEqual(service.keptCount, 0)
    }
}
