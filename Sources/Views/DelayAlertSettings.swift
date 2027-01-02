// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// Settings → Notifications: from how many minutes late a ride of a saved or started trip is told (#509).
/// Shows "Off" while notifications are not allowed; choosing a value then asks for them.
struct DelayAlertSettingsSection: View {
    @Environment(TripStore.self) private var trips
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(DelayWatch.defaultsKey) private var stored = DelayWatch.defaultMinutes
    @State private var allowed = false
    /// Chosen, but iOS does not allow notifications for Publit.
    @State private var denied = false

    var body: some View {
        Section {
            Picker(L10n.t("Delays on your trips"), systemImage: "clock.badge.exclamationmark", selection: choice) {
                ForEach(DelayWatch.choices, id: \.self) { n in
                    Text(verbatim: n == 0 ? L10n.t("Off") : L10n.f("%lld min", n)).tag(n)
                }
            }
            .accessibilityIdentifier("settingDelayAlerts")
            if denied {
                Text(L10n.t("Allow notifications for Publit in Settings."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } footer: {
            Text(L10n.t("One notification per ride of a saved or started trip that runs at least this late, from live times only. While Publit is closed, the system decides how often it may check, so it can come late."))
        }
        .task(id: scenePhase) {
            allowed = await DelayNotifier.isAllowed()
            if allowed { denied = false }
        }
    }

    private var choice: Binding<Int> {
        Binding(get: { allowed ? DelayWatch.threshold(stored: stored) : 0 }, set: { minutes in
            stored = minutes
            denied = false
            // Off: what is shown goes now.
            DelayNotifier.tidy(trips)
            guard minutes > 0, !allowed else { return }
            Task {
                allowed = await LineAlertMonitor.requestPermission()
                denied = !allowed
            }
        })
    }
}
