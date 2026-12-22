import SwiftUI

// MARK: - Apple Intelligence page (MacNinja My Tools)
//
// Reskinned front end for the Apple Intelligence removal engine adapted from
// RemoveMacAI (MIT). Only the Apple Intelligence part is exposed here: choose
// which features (if any) to keep, install the locked configuration profile,
// delete the downloaded models through Apple's asset service, and remove the
// profile again to turn everything back on.

struct NinjaAppleIntelligenceView: View {
    @StateObject private var service = AppleIntelligenceService()
    @Environment(\.ninjaBackAction) private var backAction
    @Environment(\.interfaceMotionEnabled) private var motionEnabled

    private var tint: Color { AppSection.appleIntelligence.ninjaTint }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                statusCard
                if let error = service.errorMessage {
                    messageBanner(error, systemImage: "exclamationmark.triangle.fill", tone: Color(ninjaHex: 0xFF6B6B))
                }
                if case .finished(let outcome) = service.phase {
                    outcomeCard(outcome)
                }
                if service.isSupported {
                    if service.isAwaitingApproval || service.isAwaitingRemoval {
                        waitingCard
                    }
                    if service.isProfileInstalled && service.isAwaitingRemoval == false {
                        profileInfoCard
                    }
                    featuresCard
                    modelsCard
                } else {
                    previewCard
                }
                attribution
            }
            .frame(maxWidth: 1040, alignment: .leading)
            .padding(.horizontal, 30)
            .padding(.top, 16)
            .padding(.bottom, 34)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .tint(tint)
        .accessibilityIdentifier("appleIntelligence")
        .task { service.refresh() }
        .onAppear { service.refresh() }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            if let backAction {
                NinjaBackButton(action: backAction)
            }
            VStack(alignment: .leading, spacing: 5) {
                NinjaPageTitle("Apple Intelligence")
                Text("Turn off Apple Intelligence, delete its on-device models and stop macOS downloading them again.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            statusPill
        }
    }

    private var statusPill: some View {
        let (label, tone): (String, Color) = {
            guard service.isSupported else { return ("Not supported", Color.white.opacity(0.55)) }
            if service.isProfileInstalled {
                return service.keepFeatures.isEmpty ? ("Off", Color(ninjaHex: 0x34D399)) : ("Partly off", Color(ninjaHex: 0xFBBF24))
            }
            return ("On", Color(ninjaHex: 0xF472B6))
        }()
        return HStack(spacing: 7) {
            Circle()
                .fill(tone)
                .frame(width: 7, height: 7)
                .shadow(color: tone.opacity(0.75), radius: 3)
                .accessibilityHidden(true)
            Text(verbatim: label)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .ninjaGlass(in: Capsule(), tier: .pill, tint: tone)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("appleIntelligence.statusPill")
    }

    // MARK: Status hero

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [tint, Color(ninjaHex: 0xA855F7)],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: "sparkles")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 48, height: 48)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: service.statusHeadline)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .accessibilityIdentifier("appleIntelligence.headline")
                    Text(verbatim: service.statusDetail)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.white.opacity(0.66))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if service.isBusy {
                    ProgressView().controlSize(.small)
                }
            }

            if service.isSupported {
                HStack(spacing: 12) {
                    statTile(
                        title: "Models on disk",
                        value: service.loadingModels ? "…" : (service.modelsAvailable ? service.formatBytes(service.modelTotal) : "Unknown"),
                        tint: tint,
                        identifier: "appleIntelligence.modelsTotal"
                    )
                    statTile(
                        title: service.isProfileInstalled ? "Leftover models" : "Can be freed",
                        value: service.isProfileInstalled
                            ? service.formatBytes(service.leftoverBytes)
                            : service.formatBytes(service.potentialFreedBytes),
                        tint: Color(ninjaHex: 0x34D399),
                        identifier: "appleIntelligence.freeable"
                    )
                    statTile(
                        title: "Features on",
                        value: "\(service.enabledFeatureCount) of \(service.features.count)",
                        tint: Color(ninjaHex: 0x67E8F9),
                        identifier: "appleIntelligence.featureCount"
                    )
                }
                actionRow
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(ninjaHex: 0xFBBF24))
                    Text(verbatim: "Apple Intelligence starts with macOS 15.1. On this Mac, the removal controls are disabled.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.7))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(18)
        .ninjaGlass(cornerRadius: 20, tier: .card, tint: tint)
        .accessibilityIdentifier("appleIntelligence.statusCard")
    }

    private func statTile(title: LocalizedStringKey, value: String, tint: Color, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.58))
                .lineLimit(1)
            Text(verbatim: value)
                .font(.system(size: 18, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder
    private var actionRow: some View {
        if service.isAwaitingApproval || service.isAwaitingRemoval {
            EmptyView()
        } else if service.isProfileInstalled {
            HStack(spacing: 10) {
                if service.pendingProfileChange {
                    Button {
                        service.turnOff()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text("Apply Changes")
                        }
                    }
                    .buttonStyle(NinjaButtonStyle(kind: .primary, fixedHeight: 38))
                    .disabled(service.isBusy)
                    .accessibilityIdentifier("appleIntelligence.applyChanges")
                }
                if service.leftoverBytes > 0 && !service.pendingProfileChange {
                    Button {
                        service.deleteLeftoverModels()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "trash")
                                .font(.system(size: 11, weight: .semibold))
                            Text("Delete Leftover Models")
                        }
                    }
                    .buttonStyle(NinjaButtonStyle(kind: .primary, fixedHeight: 38))
                    .disabled(service.isBusy)
                    .accessibilityIdentifier("appleIntelligence.deleteLeftover")
                }
                Button {
                    service.turnBackOn()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Turn Apple Intelligence Back On")
                    }
                }
                .buttonStyle(NinjaButtonStyle(kind: .secondary, fixedHeight: 38))
                .disabled(service.isBusy)
                .accessibilityIdentifier("appleIntelligence.turnBackOn")
                Spacer(minLength: 0)
            }
        } else {
            HStack(spacing: 10) {
                Button {
                    service.turnOff()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "power")
                            .font(.system(size: 11, weight: .semibold))
                        Text(verbatim: turnOffButtonTitle)
                    }
                }
                .buttonStyle(NinjaButtonStyle(kind: .primary, fixedHeight: 38))
                .disabled(service.isBusy)
                .accessibilityIdentifier("appleIntelligence.turnOff")
                Spacer(minLength: 0)
            }
        }
    }

    private var turnOffButtonTitle: String {
        if service.keepFeatures.isEmpty { return "Turn Off Apple Intelligence" }
        return "Turn Off & Keep \(service.keepFeatures.count) Feature\(service.keepFeatures.count == 1 ? "" : "s")"
    }

    // MARK: Waiting / instructions

    private var waitingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                ProgressView().controlSize(.small)
                Text(service.isAwaitingApproval ? "Waiting for profile approval…" : "Waiting for profile removal…")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }
            Text(service.isAwaitingApproval
                 ? "System Settings is open. In General → Device Management, double-click “MacNinja Apple Intelligence”, review it and click Install. MacNinja continues automatically once the profile is approved."
                 : "In System Settings → General → Device Management, select “MacNinja Apple Intelligence” and click Remove. Once it's gone, your Apple Intelligence features are back on.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.72))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button {
                    service.openProfilesSettings()
                } label: {
                    Label("Open System Settings", systemImage: "gearshape.fill")
                }
                .buttonStyle(NinjaButtonStyle(kind: .secondary, fixedHeight: 34))
                Button("Cancel") { service.cancel() }
                    .buttonStyle(NinjaButtonStyle(kind: .secondary, fixedHeight: 34))
            }
            if service.isAwaitingRemoval {
                Text("From Terminal you can also run: sudo profiles remove -identifier \(AppleIntelligenceProfile.identifier)")
                    .font(.system(size: 10.5).monospaced())
                    .foregroundStyle(.white.opacity(0.45))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .ninjaGlass(cornerRadius: 18, tier: .card, tint: service.isAwaitingApproval ? tint : Color(ninjaHex: 0xFBBF24))
        .accessibilityIdentifier("appleIntelligence.waiting")
    }

    private var profileInfoCard: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(ninjaHex: 0x34D399))
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text("Locked by the MacNinja Apple Intelligence profile")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                Text(verbatim: profileSummary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.62))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .ninjaGlass(cornerRadius: 16, tier: .card, tint: Color(ninjaHex: 0x34D399))
        .accessibilityIdentifier("appleIntelligence.profileInfo")
    }

    private var profileSummary: String {
        let kept = service.keepFeatures.sorted()
        let keptText = kept.isEmpty
            ? "No features are kept on."
            : "Kept on: \(kept.joined(separator: ", "))."
        return "\(keptText) macOS only lets these restrictions stay locked through a configuration profile. Removing it in System Settings turns everything back on."
    }

    // MARK: Features

    private var featuresCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Keep anything you use")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Switch on a feature to keep it. Anything left off is disabled by the profile; unneeded models are deleted.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.58))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Text("Switch on to keep")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
            }

            VStack(spacing: 0) {
                ForEach(Array(service.features.enumerated()), id: \.element.id) { index, feature in
                    featureRow(feature)
                    if index < service.features.count - 1 {
                        Rectangle().fill(NinjaTheme.hairline).frame(height: 1).padding(.leading, 16)
                    }
                }
            }
            .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
            )

            Text("A kept feature keeps the models it needs, so less space comes back. macOS asks you to install one configuration profile; Remove it any time to undo.")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.48))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .ninjaGlass(cornerRadius: 18, tier: .card, tint: tint)
        .accessibilityIdentifier("appleIntelligence.featuresCard")
    }

    private func featureRow(_ feature: AppleIntelligenceFeature) -> some View {
        let state = service.featureState(for: feature)
        let stateText: String = {
            switch state {
            case .lockedOff: return "Off, locked by profile"
            case .off: return "Off"
            case .on: return "On"
            case .unknown: return "Checking…"
            }
        }()
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(verbatim: feature.title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.94))
                    Text(verbatim: stateText)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(state.isOff ? Color(ninjaHex: 0x34D399).opacity(0.9) : Color.white.opacity(0.42))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.06), in: Capsule())
                }
                Text(verbatim: feature.blurb)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Toggle("", isOn: Binding(
                get: { service.keepFeatures.contains(feature.id) },
                set: { service.setKeep(feature, keep: $0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(tint)
            .disabled(service.isBusy)
            .accessibilityLabel(Text(verbatim: feature.title))
            .accessibilityIdentifier("appleIntelligence.keep.\(feature.id)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: Models

    private var modelsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Models on disk")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                if service.loadingModels { ProgressView().controlSize(.mini) }
                Spacer(minLength: 8)
                Text(verbatim: service.modelsAvailable && !service.loadingModels ? service.formatBytes(service.modelTotal) : "—")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.86))
            }

            if service.loadingModels {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Asking Apple's asset service…")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.58))
                }
                .padding(.vertical, 4)
            } else if !service.modelsAvailable {
                Text("Apple's asset service didn't answer, so the sizes are unknown. Model removal still requests the catalog sets when available.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.58))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(service.modelSets.enumerated()), id: \.element.id) { index, set in
                        let bytes = service.modelBytes[set.name] ?? 0
                        HStack(spacing: 10) {
                            Image(systemName: "externaldrive.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(tint.opacity(bytes > 0 ? 0.9 : 0.45))
                                .frame(width: 18)
                                .accessibilityHidden(true)
                            Text(verbatim: set.title)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.white.opacity(bytes > 0 ? 0.92 : 0.58))
                            Spacer(minLength: 8)
                            Text(verbatim: bytes > 0 ? service.formatBytes(bytes) : "None")
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(bytes > 0 ? Color.white.opacity(0.9) : Color.white.opacity(0.4))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        if index < service.modelSets.count - 1 {
                            Rectangle().fill(NinjaTheme.hairline).frame(height: 1).padding(.leading, 42)
                        }
                    }
                    Rectangle().fill(NinjaTheme.hairline).frame(height: 1)
                    HStack {
                        Text("Total")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                        Spacer()
                        Text(verbatim: service.formatBytes(service.modelTotal))
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .accessibilityIdentifier("appleIntelligence.modelsTotalValue")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                )
            }

            Text("macOS deletes the files on its own schedule, so System Settings > Storage can count them under Apple Intelligence for a while after removal.")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.48))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .ninjaGlass(cornerRadius: 18, tier: .card, tint: tint)
        .accessibilityIdentifier("appleIntelligence.modelsCard")
    }

    // MARK: Unsupported preview

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("What Apple Intelligence removal does")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Text("On macOS 15.1 and later, MacNinja turns off the features you choose and deletes their downloaded models through Apple's asset service.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.58))
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                ForEach(Array(AppleIntelligenceCatalog.features.enumerated()), id: \.element.id) { index, feature in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "sparkle")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(tint.opacity(0.75))
                            .frame(width: 16)
                            .padding(.top, 2)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 7) {
                                Text(verbatim: feature.title)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.86))
                                if feature.sinceMajor > 15 || (feature.sinceMajor == 15 && feature.sinceMinor > 1) {
                                    Text(verbatim: "macOS \(feature.sinceMajor).\(feature.sinceMinor)+")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.45))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.white.opacity(0.06), in: Capsule())
                                }
                            }
                            Text(verbatim: feature.blurb)
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.5))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    if index < AppleIntelligenceCatalog.features.count - 1 {
                        Rectangle().fill(NinjaTheme.hairline).frame(height: 1).padding(.leading, 40)
                    }
                }
            }
            .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
            )
            .accessibilityHidden(true)
        }
        .padding(18)
        .ninjaGlass(cornerRadius: 18, tier: .card, tint: tint)
        .accessibilityIdentifier("appleIntelligence.previewCard")
    }

    // MARK: Outcome

    private func outcomeCard(_ outcome: AppleIntelligenceService.Outcome) -> some View {
        let good = outcome.problems.isEmpty
        let tone = good ? Color(ninjaHex: 0x34D399) : Color(ninjaHex: 0xFBBF24)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: good ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tone)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: outcome.freedBytes.map { "Removed \(service.formatBytes($0)) of Apple Intelligence models" } ?? outcome.message)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.94))
                        .fixedSize(horizontal: false, vertical: true)
                    if outcome.freedBytes != nil {
                        Text(verbatim: outcome.message)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.62))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(outcome.problems, id: \.self) { problem in
                        Text(verbatim: problem)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(ninjaHex: 0xFFC9C9))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                Button("Done") { withAnimation(motionEnabled ? MotionTokens.snappy : nil) { service.dismissOutcome() } }
                    .buttonStyle(NinjaButtonStyle(kind: .secondary, fixedHeight: 30))
                    .accessibilityIdentifier("appleIntelligence.outcomeDone")
            }
        }
        .padding(14)
        .ninjaGlass(cornerRadius: 16, tier: .card, tint: tone)
        .accessibilityIdentifier("appleIntelligence.outcome")
    }

    private func messageBanner(_ text: String, systemImage: String, tone: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tone)
                .padding(.top, 1)
            Text(verbatim: text)
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(tone.opacity(0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(tone.opacity(0.28), lineWidth: 1)
        )
        .accessibilityIdentifier("appleIntelligence.banner")
    }

    private var attribution: some View {
        Text("Apple Intelligence removal builds on RemoveMacAI by omlahore and pared by 4evy (MIT). Nothing leaves your Mac.")
            .font(.system(size: 10.5))
            .foregroundStyle(.white.opacity(0.42))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 2)
            .accessibilityIdentifier("appleIntelligence.attribution")
    }
}
