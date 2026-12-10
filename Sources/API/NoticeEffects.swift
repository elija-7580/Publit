// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// A stop a notice changes, from the map's notice layer (`notices/effects`, a `Point` feature; UI rework step 9, as the map
/// page's `notice-effects-pin`). The notice's words stay its own: the header (else the effect in words), the quoted text, the
/// AI badge and "may be wrong" when read by AI, and the https link to the notice. Nothing is guessed: a value the notice does
/// not give is left out.
struct NoticeEffect: Hashable, Sendable, Identifiable {
    let id: String
    let coordinate: LatLon
    /// The map's station number (what a board is read by); nil when the pin names no station.
    let stationId: Int?
    /// The stop's name as the map gives it; empty when it gives none.
    let stopName: String
    /// `skipped-stop`, `closed-stop`, `added-stop` or `affected-stop`, as the map sends it.
    let kind: String
    /// The reading as a note, shown with `RideNoteRow`.
    let note: RideNote
}

/// The notice layer for one view of the map. `truncated` is the map's own cap (500 features): the map then says not all are
/// shown, never that there are none.
struct NoticeEffects: Sendable {
    var pins: [NoticeEffect] = []
    var truncated = false
}

extension TransitGraphMapping {
    /// `notices/effects`: a GeoJSON-like collection. A field of an unexpected type is read as missing, never as a failed answer.
    struct NoticeEffectsWire: Decodable {
        let features: [NoticeEffectFeatureWire]
        let truncated: Bool

        private enum CodingKeys: String, CodingKey { case features, truncated }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            features = try c.decodeIfPresent([NoticeEffectFeatureWire].self, forKey: .features) ?? []
            truncated = (try? c.decodeIfPresent(Bool.self, forKey: .truncated)) ?? false
        }
    }

    struct NoticeEffectFeatureWire: Decodable {
        /// `[lon, lat]` of a `Point`; nil for a `LineString` (a trip the notice adds), which this layer does not draw.
        let point: [Double]?
        let properties: NoticeEffectPropertiesWire?

        private enum CodingKeys: String, CodingKey { case geometry, properties }
        private enum GeometryKeys: String, CodingKey { case type, coordinates }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            properties = try? c.decodeIfPresent(NoticeEffectPropertiesWire.self, forKey: .properties)
            if let g = try? c.nestedContainer(keyedBy: GeometryKeys.self, forKey: .geometry),
               (try? g.decodeIfPresent(String.self, forKey: .type)) == "Point" {
                point = try? g.decodeIfPresent([Double].self, forKey: .coordinates)
            } else {
                point = nil
            }
        }
    }

    struct NoticeEffectPropertiesWire: Decodable {
        let kind: String?
        let effect: String?
        let stationId: Int?
        let name: String?
        let operatorName: String?
        let header: String?
        let quote: String?
        let noticeDate: String?
        let url: String?
        let credit: String?
        let timeZone: String?
        let textHidden: Bool?
        let readByAi: Bool?

        private enum CodingKeys: String, CodingKey {
            case kind, effect, stationId, name, operatorName, header, quote, noticeDate, url, credit, timeZone, textHidden, readByAi
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kind = try? c.decodeIfPresent(String.self, forKey: .kind)
            effect = try? c.decodeIfPresent(String.self, forKey: .effect)
            stationId = try? c.decodeIfPresent(Int.self, forKey: .stationId)
            name = try? c.decodeIfPresent(String.self, forKey: .name)
            operatorName = try? c.decodeIfPresent(String.self, forKey: .operatorName)
            header = try? c.decodeIfPresent(String.self, forKey: .header)
            quote = try? c.decodeIfPresent(String.self, forKey: .quote)
            noticeDate = try? c.decodeIfPresent(String.self, forKey: .noticeDate)
            url = try? c.decodeIfPresent(String.self, forKey: .url)
            credit = try? c.decodeIfPresent(String.self, forKey: .credit)
            timeZone = try? c.decodeIfPresent(String.self, forKey: .timeZone)
            textHidden = try? c.decodeIfPresent(Bool.self, forKey: .textHidden)
            readByAi = try? c.decodeIfPresent(Bool.self, forKey: .readByAi)
        }
    }

    /// The pins of the layer: one per stop a notice changes. A pin with no position, or a trip's line, is left out. With the
    /// source's text off (`textHidden`) the header and quote are null, and the note says the effect in words only.
    static func noticeEffects(_ w: NoticeEffectsWire) -> NoticeEffects {
        var seen = Set<String>()
        let pins: [NoticeEffect] = w.features.compactMap { f in
            guard let point = f.point, point.count >= 2, let p = f.properties else { return nil }
            let at = LatLon(lat: point[1], lon: point[0])
            guard at.isValidCoordinate else { return nil }
            let hidden = p.textHidden ?? false
            let header = hidden ? nil : effectText(p.header)
            let quote = hidden ? nil : effectText(p.quote)
            let note = RideNote(kind: RideNote.reading, title: header ?? RideWords.noticeEffect(p.effect),
                                text: quote.map { "\u{201C}\($0)\u{201D}" } ?? "",
                                // The map marks every reading on this layer as the AI's (`readByAi` is always true); an answer
                                // that says nothing is still shown as the AI's, never as the agency's own words.
                                ai: p.readByAi ?? true,
                                url: RideWords.safeLink(p.url)?.absoluteString,
                                source: effectText(p.operatorName), date: effectText(p.noticeDate),
                                timeZone: effectText(p.timeZone))
            let name = effectText(p.name) ?? ""
            let id = [p.stationId.map(String.init) ?? LatLon.format(at.lat, 5) + "," + LatLon.format(at.lon, 5),
                      p.kind ?? "", note.title, note.text].joined(separator: "|")
            guard seen.insert(id).inserted else { return nil }
            return NoticeEffect(id: id, coordinate: at, stationId: p.stationId, stopName: name, kind: p.kind ?? "", note: note)
        }
        return NoticeEffects(pins: pins, truncated: w.truncated)
    }

    private static func effectText(_ text: String?) -> String? {
        guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }
}
