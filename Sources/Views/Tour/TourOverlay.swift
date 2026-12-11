// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import CoreLocation
import SwiftUI

/// The guided tour over the app: the screen dimmed around the marked element, a yellow ring on it and
/// a dark card with story bars, the same look as "What's new". The marked element stays usable: a tap
/// on it opens it, and the tour shrinks to a small bar until the person comes back.
struct TourOverlay: View {
    @Environment(LocationManager.self) private var location
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var guide: TourGuide { .shared }

    var body: some View {
        if let step = guide.step, let index = guide.index {
            GeometryReader { screen in
                // Only what shows of the element above the tab bar; nothing while it is out of sight.
                let target = TourLayout.spot(step.target.flatMap { guide.spotFrame($0) }, screen: Self.screenRect(screen),
                                             bottom: screen.safeAreaInsets.bottom,
                                             tabBar: TourLayout.tabBar(compact: sizeClass == .compact))
                let compact = guide.exploring && step.target != nil
                ZStack {
                    if !compact {
                        Spotlight(target: target)
                            .transition(.opacity)
                    }
                    VStack(spacing: 0) {
                        // The card goes where it does not cover the element: below it, or above one low on the screen.
                        if let target, !compact, target.midY > screen.frame(in: .global).midY {
                            card(step, index: index, pointing: target != nil)
                            Spacer(minLength: 0)
                        } else if target != nil || compact {
                            Spacer(minLength: 0)
                            if compact { compactBar(step) } else { card(step, index: index, pointing: target != nil) }
                        } else {
                            Spacer(minLength: 0)
                            card(step, index: index, pointing: target != nil)
                            Spacer(minLength: 0)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .frame(maxWidth: 480)
                    .frame(maxWidth: .infinity)
                }
            }
            .environment(\.colorScheme, .dark)
            .transition(.opacity)
            // The permission comes from the system: once answered, on to the next step.
            .onChange(of: location.status) { old, new in
                if step.kind == .location, old == .notDetermined, new != .notDetermined { guide.next() }
            }
        }
    }

    // MARK: Card

    /// The whole screen in global coordinates (the reader's own frame stops at the safe area).
    private static func screenRect(_ screen: GeometryProxy) -> CGRect {
        let frame = screen.frame(in: .global), safe = screen.safeAreaInsets
        return CGRect(x: frame.minX - safe.leading, y: frame.minY - safe.top,
                      width: frame.width + safe.leading + safe.trailing, height: frame.height + safe.top + safe.bottom)
    }

    /// `pointing`: the marked element is in view, so the card says what to try on it.
    private func card(_ step: TourStep, index: Int, pointing: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            bars(index: index)
            HStack(alignment: .center) {
                StoryChip(text: L10n.t(step.chip), highlighted: true)
                Spacer()
                Button { guide.finish() } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Color.ink)
                        .frame(width: 30, height: 30)
                        .background(Color.inkFill, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.t("End tour"))
                .accessibilityIdentifier("tourEnd")
            }
            if case .done = step.kind {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(Color.signature)
                    .accessibilityHidden(true)
            }
            if case .location = step.kind {
                Image(systemName: "location.circle.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(Color.signature)
                    .accessibilityHidden(true)
            }
            Text(L10n.t(step.title))
                .font(.title2.weight(.heavy))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(L10n.t(step.text))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if case .live = step.kind {
                StoryDemo(demo: .getOff, active: true)
                    .padding(12)
                    .background(Color.inkFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            if let hint = step.hint, pointing {
                Label {
                    Text(L10n.t(hint)).font(.footnote.weight(.semibold))
                } icon: {
                    Image(systemName: "hand.tap.fill").foregroundStyle(Color.signature)
                }
                .foregroundStyle(Color.ink)
            }
            buttons(step, index: index)
        }
        .padding(18)
        .background(Color(white: 0.09), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tourCard-\(step.id)")
        .id(step.id)
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
    }

    /// Story bars: one per step, yellow up to this one.
    private func bars(index: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(guide.steps.indices, id: \.self) { i in
                Capsule()
                    .fill(i <= index ? Color.signature : Color.white.opacity(0.18))
                    .frame(height: 3)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(L10n.f("Step %lld of %lld", index + 1, guide.steps.count))
    }

    @ViewBuilder
    private func buttons(_ step: TourStep, index: Int) -> some View {
        HStack(spacing: 10) {
            if index > 0, step.kind != .done {
                Button { guide.back() } label: {
                    Image(systemName: "chevron.left").frame(width: 24)
                }
                .buttonStyle(.soft)
                .accessibilityLabel(L10n.t("Back"))
            }
            switch step.kind {
            case .location where location.status == .notDetermined:
                // Always on to the system request, no "Not now" before it (App Review 5.1.1(iv)).
                Button { location.start() } label: { Text("Continue").frame(maxWidth: .infinity) }
                    .buttonStyle(TourPrimaryStyle())
                    .accessibilityIdentifier("tourAllowLocation")
            case .done:
                Button { guide.finish() } label: { Text("Start exploring").frame(maxWidth: .infinity) }
                    .buttonStyle(TourPrimaryStyle())
                    .accessibilityIdentifier("tourDone")
            default:
                Button { guide.next() } label: { Text("Next").frame(maxWidth: .infinity) }
                    .buttonStyle(TourPrimaryStyle())
                    .accessibilityIdentifier("tourNext")
            }
        }
    }

    /// While the person tries the marked element: a small bar, nothing dimmed.
    private func compactBar(_ step: TourStep) -> some View {
        HStack(spacing: 12) {
            Circle().fill(Color.signature).frame(width: 9, height: 9).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Tour").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                Text(L10n.t(step.title)).font(.subheadline.weight(.semibold)).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button { guide.next() } label: { Text("Next") }
                .buttonStyle(TourPrimaryStyle())
                .accessibilityIdentifier("tourCompactNext")
            Button { guide.finish() } label: {
                Image(systemName: "xmark").font(.footnote.weight(.bold)).frame(width: 30, height: 30)
                    .background(Color.inkFill, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.t("End tour"))
        }
        .foregroundStyle(Color.ink)
        .padding(.leading, 16).padding(.trailing, 10).padding(.vertical, 10)
        .background(Color(white: 0.09), in: Capsule())
        .shadow(color: .black.opacity(0.3), radius: 16, y: 6)
        .padding(.bottom, 64) // Above the tab bar.
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tourCompact")
    }
}

/// The dimmed screen with a hole over the marked element and a yellow ring around it. Taps on the dim
/// are caught; taps in the hole reach the element below.
private struct Spotlight: View {
    let target: CGRect?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            let hole = target.map { $0.offsetBy(dx: -origin.x, dy: -origin.y).insetBy(dx: -8, dy: -8) } ?? .zero
            ZStack {
                SpotlightShape(hole: hole)
                    .fill(Color.black.opacity(0.7), style: FillStyle(eoFill: true))
                    .contentShape(SpotlightShape(hole: hole), eoFill: true)
                    .onTapGesture {}
                if hole != .zero {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.signature, lineWidth: 3)
                        .frame(width: hole.width, height: hole.height)
                        .scaleEffect(pulse ? 1.03 : 1)
                        .opacity(pulse ? 0.75 : 1)
                        .position(x: hole.midX, y: hole.midY)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .ignoresSafeArea()
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

private struct SpotlightShape: Shape {
    var hole: CGRect

    var animatableData: CGRect.AnimatableData {
        get { hole.animatableData }
        set { hole.animatableData = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        if hole.width > 1, hole.height > 1 {
            path.addRoundedRect(in: hole, cornerSize: CGSize(width: 18, height: 18), style: .continuous)
        }
        return path
    }
}

/// The tour's main key: yellow with dark text, like the dot of the logo.
private struct TourPrimaryStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Color(white: 0.07))
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(Color.signature, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
