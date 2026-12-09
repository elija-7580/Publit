import SwiftUI
import WidgetKit

/// The one line badge (`docs/design/README.md`, "One building block per job"). Its colours are the line's
/// `RouteStyled.lineColors`: the kind of transport's colour on the map (`MapPalette`, 09.12.2026), the same as the map's
/// vehicle dots, never the feed's or the operator's own line colour. `symbolOnly`: just the mode symbol on that colour,
/// for a short ride when names don't fit (the route list's chips).
struct LineBadge: View {
    let name: String
    let mode: String
    let color: Color
    let textColor: Color
    let compact: Bool
    let symbolOnly: Bool
    /// Raw background, for the edge check in dark and light mode.
    let hex: String
    @Environment(\.colorScheme) private var scheme
    /// Home Screen widgets in tinted or clear mode (iOS 18/26) draw everything in one tint, alpha only:
    /// a filled badge and its text would both turn into one solid blob (wish #56). There the badge is
    /// the line name on a faint plate with an edge. In the app this is always `.fullColor`.
    @Environment(\.widgetRenderingMode) private var renderingMode

    init(_ route: some RouteStyled, compact: Bool = false, detailed: Bool = false, symbolOnly: Bool = false) {
        self.compact = compact
        self.symbolOnly = symbolOnly
        name = detailed ? (route.serviceDetail ?? route.lineName) : route.lineName
        mode = route.mode
        let colors = route.lineColors
        color = Color(hex: colors.background) ?? .gray
        textColor = Color(hex: colors.text) ?? .white
        hex = colors.background
    }

    var body: some View {
        Group {
            if symbolOnly {
                Image(systemName: ModeStyle.symbol(mode))
                    .font(.caption.weight(.bold))
                    .frame(width: 26, height: 20)
            } else {
                HStack(spacing: 4) {
                    Image(systemName: ModeStyle.symbol(mode))
                        .font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                    Text(verbatim: name)
                        .font(compact ? .caption.weight(.bold) : .subheadline.weight(.bold))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, compact ? 6 : 8)
                .padding(.vertical, compact ? 2 : 4)
                .frame(minWidth: 44)
            }
        }
        .modifier(BadgeFill(color: color, textColor: textColor, hex: hex, dark: scheme == .dark,
                            fullColor: renderingMode == .fullColor))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(ModeStyle.label(mode)) \(name)")
    }
}

/// The badge's plate: the line's colours (`MapPalette`, by kind) in full colour; in a tinted or clear widget a faint plate
/// with an edge and the name in the (accented) tint, so it stays readable.
private struct BadgeFill: ViewModifier {
    let color: Color
    let textColor: Color
    let hex: String
    let dark: Bool
    let fullColor: Bool

    func body(content: Content) -> some View {
        if fullColor {
            content
                .foregroundStyle(textColor)
                .background(color, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                // Near-black badges on dark backgrounds (and white ones on light) get a visible edge;
                // the others the usual hairline.
                .overlay {
                    if LineColors.blendsIn(hex, dark: dark) {
                        RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.45), lineWidth: 1)
                    } else {
                        RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
                    }
                }
        } else {
            content
                .foregroundStyle(.primary)
                .background(Color.primary.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.5), lineWidth: 1) }
                .widgetAccentable()
        }
    }
}

/// Clock time is primary; countdown, delay and provenance are always secondary.
struct AttributionFooter: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Routing, timetables and live times come from the map's API (TransitGraph), which lists its sources and licences.
            Link("Data sources", destination: AppConfig.dataSourcesURL)
            Link("Map data © OpenStreetMap contributors", destination: AppInfo.osmCopyrightURL)
        }
        .font(.footnote)
    }
}
