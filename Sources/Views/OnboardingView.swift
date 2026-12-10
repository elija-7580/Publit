import SwiftUI

/// First launch: what Publit is, then the offer of a guided tour through the app (`TourGuide`). The
/// tour asks for the location on Nearby, with the reason, and sets Home and Work on Saved. Dark with
/// yellow story bars, like "What's new". Skipping asks for the location straight away; no account.
struct OnboardingView: View {
    static let doneKey = "onboardingDone"

    /// Not for screenshot and demo runs (UI tests pass `-onboardingDone YES`).
    static var needed: Bool {
        let env = ProcessInfo.processInfo.environment
        return !UserDefaults.standard.bool(forKey: doneKey) && env["PUBLIT_UI_SAMPLE"] == nil && env["PUBLIT_DEMO"] == nil
    }

    /// Called before the cover closes when the person wants the tour.
    var onTour: () -> Void = {}

    @Environment(LocationManager.self) private var location
    @AppStorage(OnboardingView.doneKey) private var done = false
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    private let pages = 2

    var body: some View {
        VStack(spacing: 0) {
            header
            TabView(selection: $step) {
                welcome.tag(0)
                tour.tag(1)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.easeInOut(duration: 0.25), value: step)
            footer
        }
        .background(Color.ground.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        VStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(0..<pages, id: \.self) { i in
                    Capsule()
                        .fill(i <= step ? Color.signature : Color.white.opacity(0.18))
                        .frame(height: 3)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(L10n.f("Page %lld of %lld", step + 1, pages))
            HStack {
                Circle().fill(Color.signature).frame(width: 9, height: 9).accessibilityHidden(true)
                Text("Welcome to Publit").font(.subheadline.weight(.semibold))
                Spacer()
                Button("Skip") { finish(tour: false) }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.ink)
                    .accessibilityIdentifier("onboardingSkip")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if step == 0 {
                Button { withAnimation { step = 1 } } label: { Text("Continue").frame(maxWidth: .infinity) }
                    .buttonStyle(OnboardingPrimaryStyle())
                    .accessibilityIdentifier("onboardingNext")
            } else {
                Button { finish(tour: false) } label: { Text("Skip").frame(maxWidth: .infinity) }
                    .buttonStyle(.soft)
                    .accessibilityIdentifier("onboardingNoTour")
                Button { finish(tour: true) } label: { Text("Show me around").frame(maxWidth: .infinity) }
                    .buttonStyle(OnboardingPrimaryStyle())
                    .accessibilityIdentifier("onboardingTour")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }

    private var welcome: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PublitAppIcon(size: 72)
                Text("Public transport, without the noise.")
                    .font(.system(size: 44, weight: .heavy))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("Departures near you, routes wherever you go and a guide until you get off. No ads, no account, no tracking.")
                    .font(.title3).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 10) {
                    promise("nosign", "No ads")
                    promise("person.crop.circle.badge.xmark", "No account")
                    promise("eye.slash", "No tracking")
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func promise(_ symbol: String, _ title: LocalizedStringKey) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.signature)
                .frame(width: 32, height: 32)
                .background(Color.inkFill, in: Circle())
                .accessibilityHidden(true)
            Text(title).font(.headline)
        }
    }

    private var tour: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                StoryChip(text: L10n.t("Tour"), highlighted: true)
                Text("A quick tour")
                    .font(.system(size: 44, weight: .heavy))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("One minute, right in the app: Publit points at the important places and you try them out. Skip it any time.")
                    .font(.title3).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    ForEach(Array(tourStops.enumerated()), id: \.offset) { i, stop in
                        HStack(spacing: 12) {
                            Image(systemName: stop.symbol)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(i == 0 ? Color(white: 0.07) : Color.ink)
                                .frame(width: 32, height: 32)
                                .background(i == 0 ? Color.signature : Color.inkFill, in: Circle())
                                .accessibilityHidden(true)
                            Text(LocalizedStringKey(stop.title)).font(.headline)
                            Spacer()
                        }
                        .padding(.vertical, 8)
                    }
                }
                .padding(14)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var tourStops: [(symbol: String, title: String)] {
        [("location.circle", "Nearby"), ("map", "Map"), ("calendar", "Plan"),
         ("dot.radiowaves.left.and.right", "On the way"), ("ticket", "Tickets"), ("star", "Saved")]
    }

    private func finish(tour: Bool) {
        if tour {
            onTour()
        } else {
            // No tour: the system asks for the location now (the tour asks on Nearby, with the reason).
            location.start()
        }
        done = true
        // Closes the cover itself, not only through `done` (a launch argument can pin that value).
        dismiss()
    }
}

/// Yellow with dark text, the same main key as the tour.
private struct OnboardingPrimaryStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Color(white: 0.07))
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .frame(minHeight: 44)
            .background(Color.signature, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .pressFeel(configuration.isPressed, scale: 0.97)
    }
}
