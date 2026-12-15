// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// A small drawing of a paper ticket (main part, perforation, stub with a code) at the top of
/// "Add ticket". Decoration only, hidden from VoiceOver. Android: `TicketArt`.
struct TicketArt: View {
    var width: CGFloat = 220
    private var height: CGFloat { (width * 0.42).rounded() }
    private static let stubShare: CGFloat = 0.3

    var body: some View {
        let split = (width * (1 - Self.stubShare)).rounded()
        ZStack(alignment: .topLeading) {
            TicketStubShape(stubShare: Self.stubShare)
                .fill(Color.surface)
                .overlay(TicketStubShape(stubShare: Self.stubShare).stroke(Color.primary.opacity(0.06), lineWidth: 1))
                .shadow(color: .black.opacity(0.08), radius: 10, y: 4)

            // Main part: operator with the yellow dot, the route, a detail line.
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    SignatureDot(size: 9)
                    Capsule().fill(Color.inkFill).frame(width: split * 0.34, height: 7)
                }
                Capsule().fill(Color.ink).frame(width: split * 0.62, height: 9)
                Capsule().fill(Color.inkFill).frame(width: split * 0.44, height: 7)
            }
            .padding(.leading, 18)
            .frame(width: split, height: height, alignment: .leading)

            // Perforation between main part and stub.
            Path { p in
                p.move(to: CGPoint(x: split, y: 12))
                p.addLine(to: CGPoint(x: split, y: height - 12))
            }
            .stroke(Color.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 5]))

            Image(systemName: "qrcode")
                .font(.system(size: height * 0.42, weight: .regular))
                .foregroundStyle(Color.ink)
                .frame(width: width - split, height: height)
                .offset(x: split)
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
    }
}

/// Rounded ticket with semicircle notches top and bottom where the stub is torn off.
struct TicketStubShape: Shape {
    /// The stub's share of the width, from the right.
    var stubShare: CGFloat = 0.3
    var cornerRadius: CGFloat = 16
    var notchRadius: CGFloat = 9

    func path(in rect: CGRect) -> Path {
        let x = rect.minX + rect.width * (1 - stubShare)
        let d = notchRadius * 2
        return Path(roundedRect: rect, cornerRadius: cornerRadius, style: .continuous)
            .subtracting(Path(ellipseIn: CGRect(x: x - notchRadius, y: rect.minY - notchRadius, width: d, height: d)))
            .subtracting(Path(ellipseIn: CGRect(x: x - notchRadius, y: rect.maxY - notchRadius, width: d, height: d)))
    }
}

#Preview {
    TicketArt().padding(40).background(Color.ground)
}
