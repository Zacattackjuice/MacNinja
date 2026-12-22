import SwiftUI

/// Premium Full Disk Access prompt that replaces the bare permission-denied
/// alert. MacNinja design: a neutral, light, see-through glass sheet that
/// adopts the colours of whichever page it was opened over. Auto-polls FDA
/// state, auto-retries the failed operation on grant, and keeps the
/// "not in the list" troubleshooting help available without a tutorial.
struct PermissionSheet: View {
    @ObservedObject private var coordinator = PermissionCoordinator.shared
    @State private var appeared = false
    @State private var pulse = false
    @State private var showAdvanced = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            header
            hairline
            body_
            hairline
            footer
        }
        .frame(width: 560)
        .background {
            ZStack {
                // Behind-window glass: samples the page underneath so the
                // neutral white veil takes on that page's palette.
                NinjaGlassBackground(material: .popover)
                LinearGradient(
                    colors: [Color.white.opacity(0.18), Color.white.opacity(0.06)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Color.white.opacity(0.03)
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color.white.opacity(0.20), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .background(NinjaSheetChrome())
        .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.8),
                   value: coordinator.hasFullDiskAccess)
        .onAppear {
            if reduceMotion {
                appeared = true
                return
            }
            withAnimation(.easeOut(duration: 0.4)) { appeared = true }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }

    private var hairline: some View {
        Rectangle()
            .fill(Color.white.opacity(0.14))
            .frame(height: 1)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                    )
                headerIcon
                    .foregroundStyle(Color.white.opacity(0.94))
            }
            .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 4) {
                NinjaPageTitle(LocalizedStringKey(coordinator.context.headline))
                Text(LocalizedStringKey(
                    coordinator.hasFullDiskAccess
                        ? "Access granted. Retrying…"
                        : "1-tap setup. We'll detect the change automatically."
                ))
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.62))
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : -6)
    }

    @ViewBuilder
    private var headerIcon: some View {
        let name = coordinator.hasFullDiskAccess ? "checkmark.shield.fill" : "lock.shield.fill"
        let base = Image(systemName: name)
            .font(.system(size: 19, weight: .semibold))
        if #available(macOS 14.0, *) {
            base.contentTransition(.symbolEffect(.replace))
        } else {
            base
        }
    }

    // MARK: - Body

    @ViewBuilder
    private var body_: some View {
        if coordinator.hasFullDiskAccess {
            grantedBody
                .transition(
                    reduceMotion
                        ? .opacity
                        : .scale(scale: 0.9).combined(with: .opacity)
                )
        } else {
            requestBody
                .transition(.opacity)
        }
    }

    private var requestBody: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 7) {
                Text("MacNinja needs Full Disk Access to scan protected caches and app containers.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(.white.opacity(0.86))
                    .fixedSize(horizontal: false, vertical: true)
                Text("Open Settings, turn on MacNinja under Full Disk Access, then come back here.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.56))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )

            // One clear action: open System Settings and reveal the app.
            Button {
                Haptics.tap()
                coordinator.openSettingsAndReveal()
            } label: {
                Label("Open Settings & reveal PureMac", systemImage: "gearshape.fill")
                    .font(.system(size: 13, weight: .semibold))
            }
            .buttonStyle(NinjaButtonStyle(kind: .primary, fullWidth: true))
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("permission.openSettings")

            // Listening indicator + optional troubleshooting link.
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.28), lineWidth: 1.5)
                        .frame(width: 10, height: 10)
                    Circle()
                        .fill(Color.white.opacity(0.86))
                        .frame(width: 6, height: 6)
                        .scaleEffect(pulse ? 1.4 : 0.8)
                        .opacity(pulse ? 0.35 : 1)
                }
                Text("Watching for permission change…")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.60))
                Spacer(minLength: 8)
                Button(LocalizedStringKey(showAdvanced ? "Hide help" : "PureMac not in the list?")) {
                    withAnimation(.easeInOut(duration: 0.25)) { showAdvanced.toggle() }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.86))
                .underline()
            }

            if showAdvanced {
                advancedPanel
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if !coordinator.failedItemPaths.isEmpty {
                blockedList
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .opacity(appeared ? 1 : 0)
    }

    private var advancedPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Try this if MacNinja doesn't appear:")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.62))

            HStack(spacing: 10) {
                advancedButton(
                    icon: "folder.fill",
                    title: "Reveal app",
                    subtitle: "Show MacNinja in Finder"
                ) {
                    FullDiskAccessManager.shared.revealAppInFinder()
                }
                advancedButton(
                    icon: "arrow.clockwise.circle.fill",
                    title: "Reset + reprompt",
                    subtitle: "Clear stale permission entry"
                ) {
                    coordinator.resetAndReprime()
                }
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        )
    }

    private func advancedButton(icon: String, title: LocalizedStringKey,
                                subtitle: LocalizedStringKey,
                                action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 30, height: 30)
                    .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.94))
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.56))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var blockedList: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(coordinator.failedItemPaths.prefix(6), id: \.self) { path in
                    Text(path)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if coordinator.failedItemPaths.count > 6 {
                    Text(remainingText(coordinator.failedItemPaths.count - 6))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .padding(.top, 4)
        } label: {
            Text(blockedHeaderText(coordinator.failedItemPaths.count))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
        }
    }

    private func remainingText(_ count: Int) -> String {
        String(format: String(localized: "+ %lld more"), Int64(count))
    }

    private func blockedHeaderText(_ count: Int) -> String {
        String(
            format: String(localized: "%lld blocked path(s)"),
            Int64(count)
        )
    }

    private var grantedBody: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.12))
                Circle()
                    .strokeBorder(Color.white.opacity(0.30), lineWidth: 1)
                Image(systemName: "checkmark")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 72, height: 72)
            .scaleEffect(appeared ? 1 : 0.9)
            .opacity(appeared ? 1 : 0)
            .animation(reduceMotion ? nil : MotionTokens.gentle, value: appeared)

            Text("Access granted")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
            Text("Retrying the operation now.")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.62))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 12) {
            Button("Skip for now") {
                coordinator.dismiss(callRetry: false)
            }
            .buttonStyle(NinjaButtonStyle(kind: .ghost, fullWidth: true))
            .frame(width: 128)
            .foregroundStyle(.white.opacity(0.8))

            Spacer(minLength: 0)

            if !coordinator.hasFullDiskAccess {
                Button("I granted it — retry") {
                    coordinator.refreshStatus()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        if coordinator.hasFullDiskAccess {
                            coordinator.dismiss(callRetry: true)
                        }
                    }
                }
                .buttonStyle(NinjaButtonStyle(kind: .secondary, fullWidth: true))
                .frame(width: 184)
                .accessibilityIdentifier("permission.retry")
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }
}
