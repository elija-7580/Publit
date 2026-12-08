import SwiftUI

/// The Tickets tab: the wallet of tickets, and the Shop beside it when the server has the Shop on
/// (`SherlaneShop.isShown`, the server's switch; a failed check hides the Shop).
struct TicketsTabView: View {
    enum Part: Hashable {
        case tickets, shop
    }

    @State private var part: Part = .tickets
    @State private var shopShown = false

    var body: some View {
        Group {
            if shopShown, part == .shop {
                SherlaneShopView()
            } else {
                PassWalletView()
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if shopShown {
                Picker(L10n.t("Tickets or Shop"), selection: $part) {
                    Text("Tickets").tag(Part.tickets)
                    Text("Shop").tag(Part.shop)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color.ground)
                .accessibilityIdentifier("ticketsShopSwitch")
            }
        }
        .task { shopShown = await SherlaneShop.isShown() }
    }
}
