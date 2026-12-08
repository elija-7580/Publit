import SwiftUI

/// Settings' About page: the app, its source and privacy links, the version and the licence line. Settings shows it as
/// its About category, and Profile opens it with the data sources below.
struct AboutSections: View {
    var body: some View {
        Section {
            HStack(spacing: 14) {
                PublitAppIcon(size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Publit").font(.title2.bold())
                    Text("Public transport, without the noise.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
        Section {
            Link("Source code and feedback", destination: AppInfo.repositoryURL)
            Link("Privacy policy", destination: AppInfo.privacyURL)
            LabeledContent("Version", value: "\(AppInfo.version) (\(AppInfo.build))").accessibilityIdentifier("installedBuild")
        } header: {
            Text("About")
        } footer: {
            // Licence changed from MIT to AGPL-3.0 (see LICENSING.md). The catalog key keeps the
            // old wording so all translations stay; only the licence name is swapped at runtime.
            if Features.tickets {
                Text(verbatim: L10n.t("Publit is open source (MIT). No account, no ads, no tracking. Saved places, trips and tickets stay on this device.").replacingOccurrences(of: "MIT", with: "AGPL-3.0"))
            } else {
                Text(verbatim: L10n.t("Publit is open source (MIT). No account, no ads, no tracking. Saved places and trips stay on this device.").replacingOccurrences(of: "MIT", with: "AGPL-3.0"))
            }
        }
    }
}

/// "About and data sources" from Profile: the About page and the credits of the data sources (the map's page).
struct AboutPublitView: View {
    var body: some View {
        List {
            AboutSections()
            Section {
                Link("Data sources", destination: AppConfig.mapBaseURL.appendingPathComponent("map/data-sources.html"))
            } header: {
                Text("Data sources")
            }
        }
        .readableWidth()
        .inkList()
        .navigationTitle(L10n.t("About and data sources"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
