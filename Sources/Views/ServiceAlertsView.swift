import SwiftUI

struct ServiceAlertRow: View {
    let alert: Alert
    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                if !alert.descriptionText.isEmpty { Text(verbatim: alert.descriptionText).font(.subheadline) }
                if let url = TicketLinks.webURL(alert.url) { Link("Operator details", destination: url) }
            }
            .padding(.vertical, 6)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Label(alert.kind, systemImage: alert.priority == 0 ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.semibold)).foregroundStyle(alert.priority == 0 ? Color.danger : Color.delay)
                Text(verbatim: alert.headerText).font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The one way to list alerts: the most important first, the rest folded behind one row,
/// like grouped notifications (wish #64).
struct ServiceAlertsView: View {
    let alerts: [Alert]
    @State private var showsAll = false
    var body: some View {
        ForEach(Alert.folded(alerts, showsAll: showsAll), id: \.self) { ServiceAlertRow(alert: $0) }
        if Alert.needsFolding(alerts) {
            Button {
                withAnimation(.snappy) { showsAll.toggle() }
            } label: {
                Label(showsAll ? L10n.t("Show fewer alerts") : L10n.f("Show all alerts (%lld)", alerts.count),
                      systemImage: showsAll ? "chevron.up" : "chevron.down")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("toggleAlerts")
        }
    }
}
