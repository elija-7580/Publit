import SwiftUI

/// After every update: the interactive story (`ReleaseStory`) when one covers the new builds,
/// otherwise a short "What's new" (WhatsNew.entries) with the way to the wish list (on publit.eu, in the browser)
/// right below, because Publit is a community project and what comes next is voted on there.
/// Not on a fresh install (the onboarding introduces the app) and never over the onboarding.
private struct ShownNote: Identifiable {
    let id = UUID()
    let items: [WhatsNewItem]
}

struct WhatsNewSheet: ViewModifier {
    @Environment(AppState.self) private var app
    @Environment(\.openURL) private var openURL
    /// Old one-time hint about the wish list; still set so it never comes back.
    static let wishesHintKey = "wishesHintShown"
    /// Captured at launch: true when this start shows the onboarding (fresh install).
    let freshInstall: Bool
    let ready: Bool
    /// The note's items, handed to the sheet as its item: a sheet shown with `isPresented` could
    /// render before the items arrived and show only the community card (seen on build 115).
    @State private var shown: ShownNote?
    @State private var story: ReleaseStory?
    private var presented: Binding<Bool> {
        Binding(get: { shown != nil }, set: { if !$0 { shown = nil } })
    }
    @State private var openSupport = false

    func body(content: Content) -> some View {
        content
            .task(id: ready) {
                guard ready else { return }
                let defaults = UserDefaults.standard
                let current = Int(AppInfo.build) ?? 0
                if freshInstall {
                    defaults.set(current, forKey: WhatsNew.seenKey)
                    return
                }
                let seen = defaults.integer(forKey: WhatsNew.seenKey)
                if let found = ReleaseStory.story(seen: seen, current: current) {
                    try? await Task.sleep(for: .seconds(1.2))
                    guard !Task.isCancelled else { return }
                    story = found
                    return
                }
                let new = WhatsNew.items(seen: seen, current: current)
                guard !new.isEmpty else {
                    if current > seen { defaults.set(current, forKey: WhatsNew.seenKey) }
                    return
                }
                try? await Task.sleep(for: .seconds(1.2))
                guard !Task.isCancelled else { return }
                shown = ShownNote(items: new)
            }
            .sheet(item: $shown, onDismiss: markSeen) { shown in
                NavigationStack {
                    if openSupport {
                        SupportView()
                            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { presented.wrappedValue = false } } }
                    } else {
                        note(shown.items)
                    }
                }
                .presentationDetents(openSupport ? [.large] : [.medium, .large])
            }
            .fullScreenCover(item: $story, onDismiss: markSeen) { story in
                ReleaseStoryView(story: story, onTry: { target in
                    markSeen()
                    self.story = nil
                    if target == .plan { app.openPlanner() } else { app.tab = .home }
                }, onClose: { self.story = nil })
            }
    }

    private func note(_ items: [WhatsNewItem]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("What's new in Publit").font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                ForEach(items, id: \.self) { item in
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: item.symbol)
                            .font(.title3).foregroundStyle(Color.inkAction)
                            .frame(width: 30)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: item.title).font(.headline)
                            Text(verbatim: item.text).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
                CommunityCard(open: { markSeen(); openURL(AppInfo.wishesURL) }, support: { markSeen(); openSupport = true })
                Button { presented.wrappedValue = false } label: { Text("Continue").frame(maxWidth: .infinity) }
                    .buttonStyle(.soft)
                    .accessibilityIdentifier("whatsNewContinue")
            }
            .padding(24)
        }
        .accessibilityIdentifier("whatsNew")
    }

    private func markSeen() {
        UserDefaults.standard.set(Int(AppInfo.build) ?? 0, forKey: WhatsNew.seenKey)
        UserDefaults.standard.set(true, forKey: Self.wishesHintKey)
    }
}

/// "Publit is a community project": the way to the wish list (publit.eu/wuensche, opened in the browser), used at
/// the top of Settings and in the What's new note.
struct CommunityCard: View {
    let open: () -> Void
    /// Support Publit (monthly or one-time); nil hides the button.
    var support: (() -> Void)? = nil
    /// Its own rounded box; off inside a List row, which already draws one (in Settings the box
    /// sat apart from the "What's new" row below it).
    var boxed = true

    var body: some View {
        // Redone 2026-11-17 (feedback: the stacked full-width buttons looked clumsy, "Support" was
        // nearly invisible): a header with the yellow community tile, then the two actions as
        // equal tiles side by side, voting in ink as the main one.
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "person.3.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.black)
                    .frame(width: 40, height: 40)
                    .background(Color.signature, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Publit is a community project")
                        .font(.headline)
                    Text("Vote for what comes next, or suggest your own idea. No account needed.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 10) {
                CommunityTile(title: "Suggest features and vote", symbol: "lightbulb.fill", primary: true, action: open)
                    .accessibilityIdentifier("wishesOpen")
                if let support {
                    CommunityTile(title: "Support Publit", symbol: "heart.fill", primary: false, action: support)
                        .accessibilityIdentifier("supportOpen")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(boxed ? 16 : 0)
        .background(boxed ? Color.inkFill : .clear, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        // In a List the separator under it runs the full width (not from the icon column).
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    }
}

/// One action of the community card: a tile with its symbol on top and the title under it.
private struct CommunityTile: View {
    let title: LocalizedStringKey
    let symbol: String
    let primary: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(primary ? Color.signature : Color.danger)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(primary ? Color.onInk : Color.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
            .padding(14)
            .background(primary ? Color.ink : Color.inkFill,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                if !primary {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(TilePress())
    }
}

private struct TilePress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

extension View {
    /// The note after an update, once `ready` (onboarding done, splash gone).
    func whatsNew(freshInstall: Bool, ready: Bool) -> some View {
        modifier(WhatsNewSheet(freshInstall: freshInstall, ready: ready))
    }
}
