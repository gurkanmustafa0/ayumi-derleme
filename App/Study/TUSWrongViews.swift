import Foundation
import SwiftUI
import StudyDomain
import SharedKernel


enum TUSWrongs {

    static func book(_ id: UUID, _ catalog: StudyCatalog) -> String {
        if UnassignedStudy.isUnassigned(id) { return "Atanmamış" }
        guard let source = catalog.sources.first(where: { $0.id == id }) else { return "Kitap bulunamadı" }
        return TUSBooks.name(source)
    }

    static func topic(_ id: UUID?, _ catalog: StudyCatalog) -> String {
        guard let id else { return "Konu seçilmemiş" }
        return catalog.topics.first { $0.id == id }?.title ?? "Konu bulunamadı"
    }


    static func mostLine(_ tally: WrongTopicTally, _ catalog: StudyCatalog) -> String {
        book(tally.sourceID, catalog) + " · " + topic(tally.topicID, catalog) + " (" + String(tally.count) + ")"
    }


    static func removeNote(hasCard: Bool, unlinked: Bool = false) -> String {
        if unlinked { return "Bekleyen tekrarı da silinir. Aynı metinli kart yalnız sen seçersen silinir; geçmişi de gider. Geri alınamaz." }
        return hasCard ? "Bekleyen tekrarı ve kartı da silinir. Geri alınamaz." : "Bekleyen tekrarı da silinir. Geri alınamaz."
    }


    static func topicLabel(_ topic: StudyTopicDraft, _ catalog: StudyCatalog) -> String {
        catalog.topicPath(topic.id)?.joined(separator: " › ") ?? topic.title
    }
}



struct TUSWrongPage: View {
    let workspace: PilotStudyWorkspace
    let commit: StudyCommit

    let defaults: (source: UUID?, topic: UUID?)
    let onDraft: (Bool) -> Void
    @State private var search = ""
    @State private var reason: PilotWrongReason?
    @State private var book: UUID?
    @State private var topic: WrongTopicTally?
    @State private var dueOnly = false
    @State private var form: Target?
    @State private var completing: PilotReviewApproval?
    @State private var removing: PilotWrongNote?

    private struct Target: Identifiable { let id = UUID(); let note: PilotWrongNote? }
    private var filtered: Bool { reason != nil || book != nil || topic != nil || dueOnly }

    var body: some View {
        let today = try? LocalDay(planningDayContaining: Date(), in: .current)
        List { Group {
            if let notebook = try? workspace.notebook() {
                let reviews = reviewDays(notebook)
                let notes = shown(notebook.wrongNotes, reviews: reviews, today: today)
                if filtered {
                    Section { Button("Filtreyi kaldır") { reason = nil; book = nil; topic = nil; dueOnly = false } }
                }
                Section {
                    if notes.isEmpty {
                        Text(notebook.wrongNotes.isEmpty ? "Henüz yanlış yok." : "Eşleşen yanlış yok.").foregroundStyle(Theme.muted)
                    }
                    ForEach(notes, id: \.id) { row($0, review: reviews[$0.id], today: today) }
                }
            } else {
                Section { Label("Yanlış defteri doğrulanamadı.", systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning) }
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .searchable(text: $search, prompt: "Not, konu ya da kitap")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                filterMenu
                Button { form = Target(note: nil) } label: { Image(systemName: "plus") }.accessibilityLabel("Yanlış ekle")
            }
        }
        .sheet(item: $form, onDismiss: { onDraft(false) }) { target in
            TUSWrongForm(workspace: workspace, note: target.note, defaults: defaults, commit: commit, onDraft: onDraft)
        }
        .confirmationDialog("Nasıldı?", isPresented: Binding(get: { completing != nil }, set: { if !$0 { completing = nil } }),
                            titleVisibility: .visible, presenting: completing) { approval in
            ForEach(1...5, id: \.self) { value in Button(RecallWords.short(value)) { solve(approval, value) } }
        } message: { _ in Text("Soruyu kendi kaynağından yeniden çöz, sonra seç.") }
        .confirmationDialog("Bu yanlış silinsin mi?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { note in
            Button(workspace.unlinkedWrongCard(note) == nil ? "Sil" : "Sil, kart kalsın", role: .destructive) { remove(note) }
            if let card = workspace.unlinkedWrongCard(note) { Button("Kartıyla birlikte sil", role: .destructive) { remove(note, card: card.id) } }
            Button("Vazgeç", role: .cancel) {}
        } message: { note in
            Text(TUSWrongs.removeNote(hasCard: workspace.wrongQuestionCard(note) != nil, unlinked: workspace.unlinkedWrongCard(note) != nil))
        }
    }

    private var filterMenu: some View {
        Menu {
            Toggle("Bugün çözülecekler", isOn: $dueOnly)
            Picker("Neden", selection: $reason) {
                Text("Bütün nedenler").tag(PilotWrongReason?.none)
                ForEach(PilotWrongReason.allCases, id: \.self) { Text(TUSNames.reason($0)).tag(Optional($0)) }
            }
            .pickerStyle(.menu)
            Picker("Kitap", selection: $book) {
                Text("Bütün kitaplar").tag(UUID?.none)
                Text("Atanmamış").tag(Optional(UnassignedStudy.sourceID))
                ForEach(workspace.journal.catalog.sources, id: \.id) { Text(TUSBooks.name($0)).tag(Optional($0.id)) }
            }
            .pickerStyle(.menu)
            Menu("En çok yanlış yapılan konular") {
                ForEach((try? workspace.wrongTopics()) ?? [], id: \.self) { tally in
                    Button(TUSWrongs.mostLine(tally, workspace.journal.catalog)) { topic = tally }
                }
            }
        } label: { Image(systemName: filtered ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") }
        .accessibilityLabel("Filtrele")
    }

    private func reviewDays(_ notebook: PilotNotebookProjection) -> [UUID: PilotReviewApproval] {
        var result: [UUID: PilotReviewApproval] = [:]
        for a in notebook.scheduled { if case .wrong(let id) = a.subject { result[id] = a } }
        return result
    }

    private func shown(_ notes: [PilotWrongNote], reviews: [UUID: PilotReviewApproval], today: LocalDay?) -> [PilotWrongNote] {
        let words = TaskShapingSearch.key(search)
        return notes.reversed().filter { n in
            if let reason, n.reason != reason { return false }
            if let book, n.sourceID != book { return false }
            if let topic, !topic.matches(n) { return false }
            if dueOnly {
                guard let today, let due = try? reviews[n.id]?.due.value(), due <= today else { return false }
            }
            guard !words.isEmpty else { return true }
            let catalog = workspace.journal.catalog
            return TaskShapingSearch.key([n.note, TUSWrongs.book(n.sourceID, catalog), TUSWrongs.topic(n.topicID, catalog)].joined(separator: " ")).contains(words)
        }
    }

    private func row(_ note: PilotWrongNote, review: PilotReviewApproval?, today: LocalDay?) -> some View {
        let catalog = workspace.journal.catalog
        let due = review.flatMap { try? $0.due.value() }
        let isDue = due.flatMap { d in today.map { d <= $0 } } ?? false
        return Button { form = Target(note: note) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(note.note).foregroundStyle(Theme.text).lineLimit(3)
                Text(TUSWrongs.book(note.sourceID, catalog) + (note.topicID == nil ? "" : " · " + TUSWrongs.topic(note.topicID, catalog)))
                    .font(.subheadline).foregroundStyle(Theme.muted)
                Text(TUSNames.reason(note.reason) + (due.map { " · tekrar " + StudyTurkish.shortDate($0, today: today) } ?? ""))
                    .font(.subheadline).foregroundStyle(isDue ? Theme.warning : Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Düzenlemek için dokun")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if let review { Button("Çözdüm") { completing = review }.tint(Theme.completed) }
            else { Button("Hatırlat") { remind(note) }.tint(Theme.accent) }
            Button("Sil") { removing = note }.tint(Theme.warning)
        }
        .contextMenu {
            if let review { Button("Çözdüm", systemImage: "checkmark") { completing = review } }
            else { Button("Hatırlat", systemImage: "calendar.badge.plus") { remind(note) } }
            Button("Sil", systemImage: "trash", role: .destructive) { removing = note }
        }
    }

    private func solve(_ approval: PilotReviewApproval, _ recall: Int) {
        guard let today = try? LocalDay(planningDayContaining: Date(), in: .current) else { return }
        let done = UUID(), planned = UUID()
        _ = commit { ws in
            try ws.appendNotebook(.init(operation: done, mutation: .complete(expected: approval, evidence: PilotRecallEvidence(day: PilotStudyDay(today), recall: recall))))
            if let next = TUSReview.next(for: approval.subject, notebook: try ws.notebook(), from: today) {
                try ws.appendNotebook(.init(operation: planned, mutation: .approve(next)))
            }
        }
    }

    private func remove(_ note: PilotWrongNote, card: UUID? = nil) {
        let operation = UUID()
        _ = commit { _ = try $0.removeWrongQuestion(note, operation: operation, alsoCard: card) }
    }

    private func remind(_ note: PilotWrongNote) {
        guard let day = try? LocalDay(planningDayContaining: Date(), in: .current) else { return }
        let operation = UUID(), reviewID = UUID()
        _ = commit { ws in
            let notebook = try ws.notebook()


            guard notebook.wrongNotes.contains(where: { $0.id == note.id }) else {
                throw PilotNotebookError.staleValue
            }
            if let value = OwnerReviewPlanning.next(for: .wrong(note.id), notebook: notebook, from: day,
                                                     enabled: true, schedule: .standard, exam: TUSExam.date,
                                                     id: reviewID) {
                try ws.appendNotebook(.init(operation: operation, mutation: .approve(value)))
            }
        }
    }
}


enum TaskShapingSearch {
    static func key(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr_TR"))
            .replacingOccurrences(of: "ı", with: "i").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}



struct TUSWrongForm: View {
    let workspace: PilotStudyWorkspace
    let note: PilotWrongNote?
    let defaults: (source: UUID?, topic: UUID?)
    let commit: StudyCommit
    let onDraft: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var source: UUID?
    @State private var topic: UUID?
    @State private var question = ""
    @State private var answer = ""
    @State private var reason: PilotWrongReason = .other


    @State private var asCard = false
    @State private var loaded = false
    @State private var ids = WrongQuestionIDs()
    @State private var editOperation = UUID()
    @State private var confirmRemove = false


    @State private var ownQuestion = ""

    private var needsOwnQuestion: Bool {
        guard let note, source == nil else { return false }
        return WrongQuestionDraft.needsQuestion(question, editing: note.note, bookless: UnassignedStudy.isUnassigned(note.sourceID))
    }
    private var canSave: Bool {
        if needsOwnQuestion { return WrongQuestionDraft.noteText(question, withQuestion: ownQuestion) != nil }
        return !((source == nil || note != nil) && !hasQuestion)
    }

    private var hasQuestion: Bool { !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            Form { Group {
                Section { StudyBookPicker(catalog: workspace.journal.catalog, source: $source, topic: $topic) }
                if needsOwnQuestion {
                    Section { TextField("Soru", text: $ownQuestion, axis: .vertical).lineLimit(2...8) }
                }
                Section {
                    TextField(note == nil ? "Soru" : "Not", text: $question, axis: .vertical).lineLimit(2...8)
                    if note == nil { TextField("Doğru cevap", text: $answer, axis: .vertical).lineLimit(1...5) }
                }
                Section {
                    Picker("Neden yanlış?", selection: $reason) {
                        ForEach(PilotWrongReason.allCases, id: \.self) { Text(TUSNames.reason($0)).tag($0) }
                    }
                    .pickerStyle(.menu)
                    if note == nil { Toggle("Kart olarak da ekle", isOn: $asCard).disabled(!hasQuestion) }
                }
                if let note {
                    Section { Button("Yanlışı sil", role: .destructive) { confirmRemove = true } }
                        .confirmationDialog("Bu yanlış silinsin mi?", isPresented: $confirmRemove, titleVisibility: .visible) {
                            Button(workspace.unlinkedWrongCard(note) == nil ? "Sil" : "Sil, kart kalsın", role: .destructive) { remove(note) }
                            if let card = workspace.unlinkedWrongCard(note) { Button("Kartıyla birlikte sil", role: .destructive) { remove(note, card: card.id) } }
                            Button("Vazgeç", role: .cancel) {}
                        } message: { Text(TUSWrongs.removeNote(hasCard: workspace.wrongQuestionCard(note) != nil, unlinked: workspace.unlinkedWrongCard(note) != nil)) }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(note == nil ? "Yanlış ekle" : "Yanlışı düzenle").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet", action: save).disabled(!canSave)
                }
            }
            .onAppear(perform: load)
            .onChange(of: question) { _, _ in if loaded { onDraft(true) } }
            .onChange(of: ownQuestion) { _, _ in if loaded { onDraft(true) } }
            .onChange(of: source) { _, _ in if loaded { onDraft(true) } }
            .onChange(of: topic) { _, _ in if loaded { onDraft(true) } }
            .onChange(of: answer) { _, _ in if loaded { onDraft(true) } }
            .onChange(of: reason) { _, _ in if loaded { onDraft(true) } }
            .onChange(of: asCard) { _, _ in if loaded { onDraft(true) } }
        }
    }

    private func load() {
        guard !loaded else { return }
        if let note {
            source = UnassignedStudy.isUnassigned(note.sourceID) ? nil : note.sourceID
            topic = note.topicID; question = note.note; reason = note.reason
        } else {
            source = defaults.source.flatMap { id in workspace.journal.catalog.sources.contains { $0.id == id } ? id : nil }
            topic = defaults.topic.flatMap { t in workspace.journal.catalog.topics.contains { $0.id == t && $0.sourceID == source } ? t : nil }
        }
        loaded = true
    }

    private func remove(_ note: PilotWrongNote, card: UUID? = nil) {
        let operation = editOperation
        if commit({ _ = try $0.removeWrongQuestion(note, operation: operation, alsoCard: card) }) { dismiss() }
    }

    private func save() {
        guard let today = try? LocalDay(planningDayContaining: Date(), in: .current),
              canSave else { return }
        let source = self.source ?? UnassignedStudy.sourceID
        let topic = UnassignedStudy.isUnassigned(source) ? nil : self.topic
        let saved: Bool
        if let note {
            let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
            let updated = PilotWrongNote(id: note.id, sourceID: source, topicID: topic, day: note.day, reason: reason,
                                         note: needsOwnQuestion ? WrongQuestionDraft.noteText(text, withQuestion: ownQuestion) ?? text : text)
            guard updated != note else { dismiss(); return }
            let operation = editOperation
            saved = commit { try $0.appendNotebook(.init(operation: operation, mutation: .editWrong(expected: note, updated: updated))) }
        } else {
            let draft = WrongQuestionDraft(sourceID: source, topicID: topic, day: PilotStudyDay(today), question: question,
                                           answer: answer, reason: reason, asCard: asCard && hasQuestion)
            let entry = ids
            saved = commit { _ = try $0.addWrongQuestion(draft, ids: entry) }
        }
        if saved { dismiss() }
    }
}
