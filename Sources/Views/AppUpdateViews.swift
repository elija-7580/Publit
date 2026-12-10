// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The update check at launch (`GET app/version`, `AppUpdateRules`): at most once a day, or at every launch while the last
/// answer said this build is no longer supported. A build below the minimum gets the blocking "Update needed" screen, a
/// build below the newest one gentle note once per version. A failed check shows nothing and blocks nothing. The other
/// launch prompts (crash report, "What's new") wait until this is `settled`, so they never show at the same time.
@MainActor
@Observable
final class AppUpdateCheck {
    static let shared = AppUpdateCheck()

    enum Phase: Equatable {
        case checking
        case settled
        case required(AppVersionInfo)
        case offer(AppVersionInfo)
    }

    private(set) var phase: Phase = .checking
    /// Nothing of the update check is on screen or still to come: the other launch prompts may show.
    var settled: Bool { phase == .settled }

    static let lastCheckKey = "appUpdate.lastCheck"
    static let lastWasRequiredKey = "appUpdate.lastWasRequired"
    static let offeredBuildKey = "appUpdate.offeredBuild"

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var started = false

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// Once per process, at launch. UI test and screenshot runs (`PUBLIT_…` in the environment) are not checked.
    func start() async {
        guard !started else { return }
        started = true
        if ProcessInfo.processInfo.environment.keys.contains(where: { $0.hasPrefix("PUBLIT_") }) { phase = .settled; return }
        let lastCheck = defaults.object(forKey: Self.lastCheckKey) as? Date
        guard AppUpdateRules.isDue(lastCheck: lastCheck, now: .now, lastWasRequired: defaults.bool(forKey: Self.lastWasRequiredKey)) else {
            phase = .settled
            return
        }
        let info: AppVersionInfo?
        do {
            info = try await AppVersionService.fetch()
        } catch {
            // Shown nowhere, never blocking: the next launch asks again.
            HangLog.shared.note("app version not checked: \(ApiMessages.code(of: error) ?? "error")")
            info = nil
        }
        let offered = defaults.object(forKey: Self.offeredBuildKey) as? Int
        let verdict = AppUpdateRules.verdict(currentBuild: Int(AppInfo.build) ?? 0, info: info, offeredBuild: offered)
        if info != nil {
            defaults.set(Date(), forKey: Self.lastCheckKey)
            defaults.set(verdict == .required, forKey: Self.lastWasRequiredKey)
        }
        switch (verdict, info) {
        case (.required, let info?): phase = .required(info)
        case (.offer(let build), let info?):
            // Once per version: the note is not offered again for this build, whatever the rider does with it.
            defaults.set(build, forKey: Self.offeredBuildKey)
            phase = .offer(info)
        default: phase = .settled
        }
    }

    func dismissOffer() {
        if case .offer = phase { phase = .settled }
    }

    var language: String { Bundle.main.preferredLocalizations.first ?? "en" }
}

/// The update check's two faces, before every other launch prompt.
struct AppUpdatePrompt: ViewModifier {
    @State private var check = AppUpdateCheck.shared
    @Environment(\.openURL) private var openURL

    private var required: AppVersionInfo? {
        if case .required(let info) = check.phase { return info }
        return nil
    }

    private var offer: AppVersionInfo? {
        if case .offer(let info) = check.phase { return info }
        return nil
    }

    func body(content: Content) -> some View {
        content
            .task { await check.start() }
            .fullScreenCover(isPresented: .constant(required != nil)) {
                if let info = required {
                    UpdateNeededView(info: info, language: check.language) { openURL(AppUpdateRules.storeURL(info)) }
                        .interactiveDismissDisabled()
                }
            }
            .alert(L10n.t("Update available"), isPresented: Binding(get: { offer != nil }, set: { if !$0 { check.dismissOffer() } })) {
                Button(L10n.t("Update")) {
                    let url = AppUpdateRules.storeURL(offer)
                    check.dismissOffer()
                    openURL(url)
                }
                Button(L10n.t("Not now"), role: .cancel) { check.dismissOffer() }
            } message: {
                Text(verbatim: offerText)
            }
    }

    private var offerText: String {
        let line = offer?.latestVersion.flatMap { $0.isEmpty ? nil : $0 }.map { L10n.f("Publit %@ is ready to install.", $0) }
            ?? L10n.t("A new version of Publit is ready to install.")
        guard let extra = offer?.message(for: check.language) else { return line }
        return line + "\n\n" + extra
    }
}

/// "Update needed": this build is below the server's minimum. It stays until Publit is updated (or the minimum is lowered:
/// the next launch asks again); the only way on is the store.
struct UpdateNeededView: View {
    let info: AppVersionInfo
    let language: String
    let onUpdate: () -> Void

    var body: some View {
        ScrollView {
            EmptyState(title: L10n.t("Update needed"), systemImage: "arrow.down.app",
                       message: message) {
                Button(L10n.t("Update"), action: onUpdate)
                    .buttonStyle(.ink)
                    .accessibilityIdentifier("updateNeeded")
            }
            .padding(.top, 80)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.ground)
    }

    private var message: String {
        let line = L10n.t("This version of Publit no longer works with our servers. Please update it to go on.")
        guard let extra = info.message(for: language) else { return line }
        return line + "\n\n" + extra
    }
}

extension View {
    /// The update check at launch; put it before `crashReportPrompt()`, which waits for it.
    func appUpdatePrompt() -> some View { modifier(AppUpdatePrompt()) }
}
