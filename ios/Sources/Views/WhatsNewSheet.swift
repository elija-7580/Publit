import SwiftUI

private struct ShownNote: Identifiable {
    let id = UUID()
    let items: [WhatsNewItem]
}

/// The "What's new" note after an update, and the release story it opens first.
struct WhatsNewSheet: ViewModifier {
    @Environment(AppState.self) private var app
    /// Captured at launch: true when this start shows the onboarding (fresh install).
    let freshInstall: Bool
    let ready: Bool
    /// The note's items, handed to the sheet as its item: a sheet shown with `isPresented` could
    /// render before the items arrived and show an empty note (seen on build 115).
    @State private var shown: ShownNote?
    @State private var story: ReleaseStory?
    private var presented: Binding<Bool> {
        Binding(get: { shown != nil }, set: { if !$0 { shown = nil } })
    }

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
                    note(shown.items)
                }
                .presentationDetents([.medium, .large])
            }
            .fullScreenCover(item: $story, onDismiss: markSeen) { story in
                ReleaseStoryView(story: story, onTry: { target in
                    markSeen()
                    self.story = nil
                    app.tab = target == .plan ? .plan : .nearby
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
    }
}

extension View {
    /// The note after an update, once `ready` (onboarding done, splash gone).
    func whatsNew(freshInstall: Bool, ready: Bool) -> some View {
        modifier(WhatsNewSheet(freshInstall: freshInstall, ready: ready))
    }
}
