import SwiftUI

/// The Tickets tab: the wallet of tickets ("My tickets"), and the Shop beside it when the server has the Shop on
/// (`SherlaneShop.isShown`, the server's switch; a failed check hides the Shop). The tab's own bar is hidden: the
/// title is the segment, and the add key floats. The wallet's search and filter are held here for the session.
struct TicketsTabView: View {
    enum Part: Hashable {
        case tickets, shop
    }

    @State private var part: Part = .tickets
    @State private var shopShown = false
    @State private var filter = WalletFilter()

    var body: some View {
        Group {
            if shopShown, part == .shop {
                SherlaneShopView()
            } else {
                PassWalletView(filter: $filter)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if shopShown {
                Picker(L10n.t("Tickets or Shop"), selection: $part) {
                    Text("My tickets").tag(Part.tickets)
                    Text("Shop").tag(Part.shop)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color.ground)
                .accessibilityIdentifier("ticketsShopSwitch")
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { shopShown = await SherlaneShop.isShown() }
    }
}
