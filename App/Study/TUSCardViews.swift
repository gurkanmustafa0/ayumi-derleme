import Foundation
import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif






enum TUSCards {

    static func today(_ date: Date = Date()) -> LocalDay? {
        try? CardSchedule.planningDay(at: date)
    }


    static func todayText(_ summary: CardDaySummary) -> String {
        "bugün " + String(summary.total) + " kart (~" + String(summary.estimatedMinutes) + " dk)"
    }


    static func tomorrowText(_ workspace: PilotStudyWorkspace, today: LocalDay) -> String {
        guard let tomorrow = try? today.adding(days: 1),
              let count = workspace.cardDaySummary(on: tomorrow)?.total else { return "" }
        return count == 0 ? "Yarın kart yok." : "Yarın " + String(count) + " kart seni bekliyor."
    }


    static func counts(_ deck: CardDeck, store: StudyCardStore, schedule: CardSchedule?) -> (due: Int, new: Int, total: Int) {
        var due = 0, new = 0, total = 0
        for card in store.cards where card.deckID == deck.id && card.status == .active {
            total += 1
            switch schedule?.states[card.id] {
            case .due?: due += 1
            case .new?: new += 1
            default: break
            }
        }
        return (due, new, total)
    }

    static func countsText(_ c: (due: Int, new: Int, total: Int)) -> String {
        "Bugün " + String(c.due) + " · Yeni " + String(c.new) + " · Toplam " + String(c.total)
    }


    static func stateText(_ state: CardSchedule.State?, today: LocalDay) -> String {
        switch state {
        case .new?: return "Yeni kart"
        case .due(let late)?: return late > 0 ? "Bugün · " + String(late) + " gün gecikti" : "Bugün"
        case .notDue(let next)?: return "Sonraki: " + TUSBooks.day(next, today: today)
        case nil: return "Arşivde"
        }
    }

    static func kilobytes(_ bytes: Int) -> String {
        String((bytes + 999) / 1000) + " KB"
    }



    static func tooLargeText(_ size: CardImportSize) -> String {
        if size.overLocalLimit {
            return "Bu deste eklenemez: TUS verisi yaklaşık " + megabytes(size.projectedPayloadBytes)
                + " olur, bu cihazda en çok " + megabytes(CardImportSize.localLimitBytes)
                + " olabilir (her cevapta dosyanın tamamı yazılır). Desteyi Anki'de alt destelere bölüp parça parça yükle."
        }
        return "Bu deste eklenemez: TUS verisi yaklaşık " + kilobytes(size.projectedSyncBytes)
            + " olur, iPhone–iPad eşitlemesi için en çok " + kilobytes(CardImportSize.budgetBytes)
            + " olabilir. Desteyi Anki'de alt destelere bölüp parça parça yükle."
    }


    static let bigDeckNote = "Bu deste büyük; iPhone–iPad eşitlemesi açılırsa TUS bölümü eşitlenemez."

    static func megabytes(_ bytes: Int) -> String {
        let tenths = (bytes + 99_999) / 100_000
        return String(tenths / 10) + "," + String(tenths % 10) + " MB"
    }


    @MainActor static var syncEnabled: Bool { UserDefaults.standard.bool(forKey: DeviceSync.enabledKey) }


    static func problemText(_ error: Error) -> String {
        if let e = error as? CardStoreError {
            switch e {
            case .invalidText: return "Ön ve arka yüz boş olamaz; her biri en çok 8 KB (yaklaşık 4000 Türkçe harf) olabilir."
            case .staleCard, .archivedCard: return "Kart bu arada değişti. Ekranı kapatıp yeniden aç."
            default: return "Kart kaydedilemedi. Hiçbir şey değişmedi."
            }
        }
        if let e = error as? PilotCardError {
            switch e {
            case .inactiveCard: return "Bu kart arşivde. Önce arşivden çıkar."
            case .staleCard: return "Kart bu arada değişti; cevap kaydedilmedi."
            case .tooLargeForSync(let size), .tooLargeForDevice(let size): return tooLargeText(size)
            default: return "Kart kaydedilemedi. Hiçbir şey değişmedi."
            }
        }
        return "Kart kaydedilemedi. Hiçbir şey değişmedi."
    }
}


@MainActor
struct TUSCardsCard: View {
    let workspace: PilotStudyWorkspace

    var body: some View {
        NavigationLink(value: StudyPilotPage.cards) {
            HStack(spacing: 12) {
                Image(systemName: "rectangle.on.rectangle.angled").font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 44, height: 44)
                    .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 13))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(line).font(.headline).foregroundStyle(Theme.text)
                    if let detail {
                        Text(detail).font(.caption).foregroundStyle(Theme.muted)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var summary: CardDaySummary? {
        TUSCards.today().flatMap { workspace.cardDaySummary(on: $0) }
    }

    private var line: String {
        guard let summary else { return "Kartlar" }
        if workspace.cardStore.cards.isEmpty { return "Kartlar" }
        return summary.total == 0 ? "Kartlar · bugün kart yok" : "Kartlar · " + TUSCards.todayText(summary)
    }

    private var detail: String? {
        if workspace.cardStore.cards.isEmpty { return "Hazır deste ekle ya da Anki'den kart yükle" }
        guard let summary else { return "Kartlar okunamadı" }
        guard summary.total > 0 else { return nil }
        return String(summary.due) + " tekrar · " + String(summary.new) + " yeni"
    }
}


@MainActor
struct TUSCardsScreen: View {
    let workspace: PilotStudyWorkspace
    let commit: @MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool

    @State private var importing = false
    @State private var confirmStarter = false
    @State private var message: String?
    @Environment(\.scenePhase) private var scenePhase
    @State private var clockTick = 0

    var body: some View {

        let _ = clockTick
        if let today = TUSCards.today(), let schedule = try? workspace.cardSchedule(on: today) {
            sections(today: today, schedule: schedule)
        } else {
            Section {
                Label("Kartlar okunamadı. Hiçbir şey değiştirilmedi.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Theme.warning)
            }
        }
    }

    @ViewBuilder
    private func sections(today: LocalDay, schedule: CardSchedule) -> some View {
        let store = workspace.cardStore
        let summary = schedule.summary
        Section {
            if store.cards.isEmpty {
                Text("Henüz kart yok. Aşağıdan hazır desteyi ekle ya da bir dosya yükle.")
                    .foregroundStyle(Theme.muted)
            } else if summary.total == 0 {
                Text("Bugünkü kartlar bitti. " + TUSCards.tomorrowText(workspace, today: today))
                    .foregroundStyle(Theme.muted)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Bugün " + String(summary.total) + " kart · yaklaşık " + String(summary.estimatedMinutes) + " dk")
                        .font(.headline)
                    Text(String(summary.due) + " tekrar · " + String(summary.new) + " yeni")
                        .font(.subheadline).foregroundStyle(Theme.muted)
                }
                NavigationLink(value: StudyPilotPage.cardStudy) {
                    Label("Bugünkü kartlara başla", systemImage: "play.fill").font(.headline)
                }
            }
            if !schedule.free(store.cards.map(\.id)).isEmpty {
                NavigationLink(value: StudyPilotPage.cardFree(deck: nil, topic: nil)) {
                    Label("İstediğim kadar çalış", systemImage: "infinity")
                }
            }
        } header: { Text("Bugün") } footer: {
            if schedule.newStartedToday >= CardSchedule.newCardsPerDay {
                Text("Bugünün listesi günde 20 yeni kart getirir. Sınır yalnız bu listede: istediğin desteyi ya da konuyu istediğin an çalışabilirsin.")
            } else {
                Text("Bilmediğin kart ertesi gün, bildiğin kart 1, 3, 7 ve 21 gün sonra yeniden gelir. Bu liste günde 20 yeni kart getirir; istediğin desteyi istediğin an ayrıca çalışabilirsin.")
            }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { clockTick += 1 } }
        .alert("Kartlar", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("Tamam", role: .cancel) { message = nil }
        } message: { Text(message ?? "") }

        let open = store.decks.filter { !$0.isArchived }
        Section("Desteler") {
            if open.isEmpty {
                Text("Deste yok.").foregroundStyle(Theme.muted)
            }
            ForEach(open, id: \.id) { deck in
                NavigationLink(value: StudyPilotPage.cardDeck(deck.id)) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: deck.title).font(.subheadline.weight(.semibold))
                        Text(TUSCards.countsText(TUSCards.counts(deck, store: store, schedule: schedule)))
                            .font(.caption).foregroundStyle(Theme.muted).monospacedDigit()
                    }
                }
            }
        }

        Section {
            Button { importing = true } label: {
                Label("Dosyadan kart yükle", systemImage: "square.and.arrow.down")
            }
            ForEach(StarterCardDecks.all, id: \.fileName) { starter in
                if !hasStarter(starter, store: store) {
                    Button { confirmStarter = true } label: {
                        Label("Hazır deste ekle: " + starter.title + " (" + String(starter.cardCount) + " kart)",
                              systemImage: "sparkles")
                    }
                    .confirmationDialog(starter.title + " destesi eklensin mi?", isPresented: $confirmStarter,
                                        titleVisibility: .visible) {
                        Button(String(starter.cardCount) + " kartı ekle") { addStarter(starter) }
                        Button("Vazgeç", role: .cancel) {}
                    } message: {
                        Text("Kartlar günde en çok 20 yeni kart olarak gelir. Sonra arşivleyebilir ya da silebilirsin.")
                    }
                }
            }
        } header: { Text("Kart ekle") } footer: {
            Text("Anki'den: Dosya › Dışa aktar › \"Düz metin notlar (.txt)\". JSON ve CSV de olur. Ses ve resimler alınmaz.")
        }
        .sheet(isPresented: $importing) {
            CardImportView(workspace: workspace, commit: commit)
        }

        let archived = store.decks.filter(\.isArchived)
        if !archived.isEmpty {
            Section {
                ForEach(archived, id: \.id) { deck in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: deck.title)
                            Text(String(store.cards.filter { $0.deckID == deck.id }.count) + " kart")
                                .font(.caption).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Button("Arşivden çıkar") { run { try $0.setDeckArchived(deck.id, false) } }
                            .buttonStyle(.bordered).controlSize(.small)
                    }
                }
            } header: { Text("Arşiv") } footer: {
                Text("Arşivdeki desteler çalışmaya gelmez; kartları ve geçmişi saklanır.")
            }
        }
    }

    private func hasStarter(_ starter: StarterCardDecks.Deck, store: StudyCardStore) -> Bool {

        guard let ext = starterID(starter) else { return true }
        return store.decks.contains { $0.externalID == ext }
    }

    private func starterID(_ starter: StarterCardDecks.Deck) -> String? {
        struct Head: Decodable { let deckId: String }
        return (try? JSONDecoder().decode(Head.self, from: starter.data))?.deckId
    }

    private func addStarter(_ starter: StarterCardDecks.Deck) {
        do {
            var preview: StudyCardImport.Preview
            do {
                preview = try workspace.previewCardImport(starter.data, format: .json, title: starter.title)
            } catch StudyCardImport.Failure.deletedDeck(_) {

                preview = try workspace.previewCardImport(starter.data, format: .json, title: starter.title,
                                                          allowDeletedDeck: true)
            }
            let chosen = preview
            let sync = TUSCards.syncEnabled
            if run({ _ = try $0.importCards(chosen, syncEnabled: sync) }) {
                message = String(chosen.newCards.count) + " kart eklendi. Bugün ilk 20'si seni bekliyor."
            }
        } catch {
            message = "Hazır deste eklenemedi. Hiçbir şey değişmedi."
        }
    }

    @discardableResult
    private func run(_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool {
        var copy = workspace
        do { try change(&copy) } catch {
            message = TUSCards.problemText(error)
            return false
        }
        return commit(change)
    }
}



@MainActor
struct TUSCardDeckScreen: View {
    let workspace: PilotStudyWorkspace
    let deck: UUID
    let commit: @MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool

    @State private var editing: StudyCard?
    @State private var deletingCard: StudyCard?
    @State private var confirmArchive = false
    @State private var confirmDelete = false
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let today = TUSCards.today(), let schedule = try? workspace.cardSchedule(on: today),
           let found = workspace.cardStore.decks.first(where: { $0.id == deck }) {
            sections(found, today: today, schedule: schedule)
        } else {
            Section { Text("Deste bulunamadı.").foregroundStyle(Theme.muted) }
        }
    }

    @ViewBuilder
    private func sections(_ found: CardDeck, today: LocalDay, schedule: CardSchedule) -> some View {
        let store = workspace.cardStore
        let cards = store.cards.filter { $0.deckID == deck }
        let counts = TUSCards.counts(found, store: store, schedule: schedule)
        Section {
            LabeledContent("Bugün", value: String(counts.due))
            LabeledContent("Yeni", value: String(counts.new))
            LabeledContent("Toplam", value: String(counts.total))
            let archivedCount = cards.filter { $0.status == .archived }.count
            if archivedCount > 0 { LabeledContent("Arşivde", value: String(archivedCount)) }
            if found.isArchived {
                Text("Bu deste arşivde; kartları çalışmaya gelmez.").font(.caption).foregroundStyle(Theme.warning)
            }
        } header: { Text(verbatim: found.title) }
        .alert("Kartlar", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("Tamam", role: .cancel) { message = nil }
        } message: { Text(message ?? "") }
        .sheet(item: Binding(get: { editing.map { CardEditTarget(card: $0) } }, set: { editing = $0?.card })) { target in
            CardEditSheet(card: target.card) { front, back in
                run { try $0.editCard(target.card.id, expectedRevision: target.card.revision, front: front, back: back) }
            }
        }

        let free = Set(schedule.free(cards.map(\.id)))
        if !free.isEmpty {
            Section {
                NavigationLink(value: StudyPilotPage.cardFree(deck: deck, topic: nil)) {
                    Label("Şimdi çalış (" + String(free.count) + " kart)", systemImage: "play.fill").font(.headline)
                }

                let topics = workspace.cardTopics(in: deck)
                if topics.count > 1 {
                    ForEach(topics, id: \.id) { t in
                        NavigationLink(value: StudyPilotPage.cardFree(deck: deck, topic: t.id)) {
                            LabeledContent(t.title, value: String(t.count) + " kart")
                        }
                    }
                }
            } footer: {
                Text("Günlük sınır yok; dilediğin kadar tekrar çalışabilirsin. Erken “Bildim” kartın tarihini değiştirmez, “Bilmedim” kartı yarına getirir.")
            }
        }

        Section("Kartlar") {
            ForEach(cards, id: \.id) { card in
                row(card, state: card.status == .active && !found.isArchived ? schedule.states[card.id] : nil, today: today)
            }
        }
        .confirmationDialog("Kart silinsin mi?", isPresented: Binding(get: { deletingCard != nil }, set: { if !$0 { deletingCard = nil } }),
                            titleVisibility: .visible, presenting: deletingCard) { card in
            Button("Kartı sil", role: .destructive) { run { try $0.deleteCard(card.id) } }
            Button("Vazgeç", role: .cancel) {}
        } message: { _ in
            Text("Kart ve cevap geçmişi silinir. Aynı dosyayı yeniden yüklesen de geri gelmez.")
        }

        Section {
            if found.isArchived {
                Button { run { try $0.setDeckArchived(deck, false) } } label: {
                    Label("Arşivden çıkar", systemImage: "tray.and.arrow.up")
                }
            } else {
                Button { confirmArchive = true } label: { Label("Desteyi arşivle", systemImage: "archivebox") }
            }
            Button(role: .destructive) { confirmDelete = true } label: { Label("Desteyi sil", systemImage: "trash") }
        } footer: {
            Text("Arşivlenen deste saklanır, geri alınabilir. Silinen deste ve geçmişi tamamen gider.")
        }
        .confirmationDialog("Deste arşivlensin mi?", isPresented: $confirmArchive, titleVisibility: .visible) {
            Button("Arşivle") { run { try $0.setDeckArchived(deck, true) } }
            Button("Vazgeç", role: .cancel) {}
        } message: { Text("Kartlar çalışmaya gelmez; geçmiş saklanır. Kartlar ekranındaki Arşiv bölümünden geri alabilirsin.") }
        .confirmationDialog("Deste silinsin mi?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(String(cards.count) + " kartı sil", role: .destructive) {
                if run({ try $0.deleteDeck(deck) }) { dismiss() }
            }
            Button("Vazgeç", role: .cancel) {}
        } message: { Text("Deste, kartları ve cevap geçmişi silinir. Bu geri alınamaz.") }
    }

    private func row(_ card: StudyCard, state: CardSchedule.State?, today: LocalDay) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: card.front).font(.subheadline.weight(.medium)).lineLimit(3)
                Text(verbatim: card.back).font(.caption).foregroundStyle(Theme.muted).lineLimit(2)
                Text(card.status == .archived ? "Arşivde" : TUSCards.stateText(state, today: today))
                    .font(.caption2)
                    .foregroundStyle(card.status == .archived ? Theme.warning : Color.secondary)
            }
            Spacer(minLength: 4)
            Menu {
                if card.status == .active {
                    Button { editing = card } label: { Label("Düzenle", systemImage: "pencil") }
                    Button { run { try $0.setCardArchived(card.id, true) } } label: {
                        Label("Arşivle", systemImage: "archivebox")
                    }
                } else {
                    Button { run { try $0.setCardArchived(card.id, false) } } label: {
                        Label("Arşivden çıkar", systemImage: "tray.and.arrow.up")
                    }
                }
                Button(role: .destructive) { deletingCard = card } label: { Label("Sil", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3)
                    .accessibilityLabel("Kart işlemleri")
            }
            .buttonStyle(.borderless)
        }
    }

    @discardableResult
    private func run(_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool {
        var copy = workspace
        do { try change(&copy) } catch {
            message = TUSCards.problemText(error)
            return false
        }
        return commit(change)
    }
}

private struct CardEditTarget: Identifiable {
    let card: StudyCard
    var id: UUID { card.id }
}


@MainActor
private struct CardEditSheet: View {
    let card: StudyCard
    let save: @MainActor (_ front: String, _ back: String) -> Bool
    @State private var front: String
    @State private var back: String
    @Environment(\.dismiss) private var dismiss

    init(card: StudyCard, save: @escaping @MainActor (_ front: String, _ back: String) -> Bool) {
        self.card = card
        self.save = save
        _front = State(initialValue: card.front)
        _back = State(initialValue: card.back)
    }

    private var cleanFront: String { front.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var cleanBack: String { back.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form { Group {
                Section("Ön yüz") {
                    TextField("Soru", text: $front, axis: .vertical).lineLimit(2...10)
                }
                Section("Arka yüz") {
                    TextField("Cevap", text: $back, axis: .vertical).lineLimit(2...12)
                }
                Section {
                    Text("Kartın tekrar tarihi ve geçmişi değişmez.").font(.caption).foregroundStyle(Theme.muted)
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Kartı düzenle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        if save(cleanFront, cleanBack) { dismiss() }
                    }
                    .disabled(cleanFront.isEmpty || cleanBack.isEmpty)
                }
            }
        }
    }
}
