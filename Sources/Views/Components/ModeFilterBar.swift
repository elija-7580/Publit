import SwiftUI

/// "All · Train · S-Bahn · Tram · Bus" chips. From "All", a tap shows only that mode; more taps add
/// or remove modes. Only modes that actually run here are offered.
struct ModeFilterBar: View {
    let available: [ModeGroup]
    @Binding var filter: ModeFilter
    /// Symbols only, in one fixed row without scrolling (station map). A horizontal scroll view
    /// floating over the map was sometimes not drawn on iOS 26+, while its chips still took taps.
    var iconsOnly = false
    /// Nearby (#430): a last chip "Next departure first", ordering the stops by when something leaves.
    var soonestFirst: Binding<Bool>? = nil
    /// Nearby: after it "Next 30 min" and "Next 60 min", only stops with a departure by then; 0 is off.
    var withinMinutes: Binding<Int>? = nil

    var body: some View {
        if iconsOnly { iconRow } else { scrollingRow }
    }

    private var iconRow: some View {
        HStack(spacing: 6) {
            iconChip(symbol: "square.grid.2x2", title: L10n.t("All"), selected: !filter.isActive) { filter = .all }
                .accessibilityIdentifier("modeChip-all")
            ForEach(available) { group in
                iconChip(symbol: group.symbol, title: group.title,
                         selected: filter.isActive && filter.included.contains(group)) { filter.toggleOnly(group) }
                    .accessibilityIdentifier("modeChip-\(group.rawValue)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.t("Filter by mode"))
    }

    private func iconChip(symbol: String, title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 34)
                .foregroundStyle(selected ? Color.onInk : Color.ink)
                // Over the map: white chips with a hairline, like the other map controls.
                .background(selected ? Color.ink : Color.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.ink.opacity(selected ? 0 : 0.09), lineWidth: 1))
                .mapShadow()
                .contentShape(Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var scrollingRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(title: L10n.t("All"), symbol: nil, selected: !filter.isActive) { filter = .all }
                    .accessibilityIdentifier("modeChip-all")
                ForEach(available) { group in
                    chip(title: group.title, symbol: group.symbol, selected: filter.isActive && filter.included.contains(group)) {
                        filter.toggleOnly(group)
                    }
                    .accessibilityIdentifier("modeChip-\(group.rawValue)")
                }
                if let soonestFirst {
                    // Not a mode: set apart by a hairline, so it does not read as one more kind of transport.
                    Divider().frame(height: 20).padding(.horizontal, 2)
                    chip(title: L10n.t("Next departure first"), symbol: "clock", selected: soonestFirst.wrappedValue) {
                        soonestFirst.wrappedValue.toggle()
                    }
                    .accessibilityIdentifier("nearbySoonestChip")
                }
                if let withinMinutes {
                    ForEach(NearbyPrefs.withinChoices, id: \.self) { minutes in
                        let on = withinMinutes.wrappedValue == minutes
                        chip(title: L10n.f("Next %lld min", minutes), symbol: nil, selected: on) {
                            withinMinutes.wrappedValue = on ? 0 : minutes
                        }
                        .accessibilityIdentifier("nearbyWithinChip-\(minutes)")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        // Lists on wide screens pass their readable-width margins down; the chip row keeps its own.
        .contentMargins(.horizontal, 0, for: .scrollContent)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.t("Filter by mode"))
    }

    private func chip(title: String, symbol: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { action() }
        } label: {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.caption.weight(.semibold)).accessibilityHidden(true) }
                Text(verbatim: title).font(.subheadline.weight(.semibold)).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(selected ? Color.onInk : Color.primary)
            .background(selected ? Color.ink : Color.inkFill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension View {
    /// A full-width list row without background, for the chip bar.
    func chipRow() -> some View {
        listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
    }
}
