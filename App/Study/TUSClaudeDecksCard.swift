import Foundation
import SwiftUI
#if canImport(StudyDomain)
import StudyDomain
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif







@MainActor
struct TUSClaudeDecksCard: View {
    let decks: [ClaudeDeliveries.Item]


    @Binding var previewing: ClaudeDeckInput?

    let finish: (String) -> Bool

    @State private var rejecting: ClaudeDeliveries.Item?
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Claude'dan gelen kartlar", systemImage: "tray.and.arrow.down")
                .font(.headline)
            ForEach(decks) { item in
                row(item)
            }
            if let message {
                Text(verbatim: message).font(.caption).foregroundStyle(Theme.warning)
            }
            Text("Önizle'de ne ekleneceğini görürsün. \"Ekle\"ye basmadan hiçbir kart eklenmez.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .confirmationDialog("Bu kart destesi reddedilsin mi?",
                            isPresented: Binding(get: { rejecting != nil }, set: { if !$0 { rejecting = nil } }),
                            titleVisibility: .visible, presenting: rejecting) { item in
            Button("Reddet", role: .destructive) { reject(item) }
            Button("Vazgeç", role: .cancel) { rejecting = nil }
        } message: { _ in
            Text("Gelen kutusundan silinir, hiçbir kart eklenmez. İstersen Claude'dan yeniden göndermesini iste.")
        }
    }

    private func row(_ item: ClaudeDeliveries.Item) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: StudyCardImportSelection.displayText(item.title))
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button("Önizle") { open(item) }
                    .buttonStyle(ThemePrimaryButtonStyle())
                Button("Reddet", role: .destructive) { rejecting = item }
                    .buttonStyle(.bordered)
            }
        }
    }


    private func open(_ item: ClaudeDeliveries.Item) {
        message = nil
        let cards = (item.cards ?? []).map {
            SentCardDeck.Card(front: $0.front, back: $0.back, tags: $0.tags ?? [], guid: $0.guid)
        }
        previewing = ClaudeDeckInput(id: item.id, name: item.book, count: cards.count,
                                     data: SentCardDeck.ankiText(name: item.book, cards: cards))
    }

    private func reject(_ item: ClaudeDeliveries.Item) {
        rejecting = nil
        message = finish(item.id) ? nil : "Gelen kutusu yazılamadı; yer açıp tekrar dene."
    }
}
