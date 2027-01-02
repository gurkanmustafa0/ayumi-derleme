import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif

typealias StudyCommit = @MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool


enum TUSNames {
    static func book(_ id: UUID, _ catalog: StudyCatalog) -> String {
        UnassignedStudy.isUnassigned(id) ? UnassignedStudy.title
            : catalog.sources.first { $0.id == id }?.title ?? "Kitap bulunamadı"
    }


    static func review(_ subject: PilotReviewSubject, _ ws: PilotStudyWorkspace) -> (title: String, detail: String) {
        let catalog = ws.journal.catalog
        switch subject {
        case .source(let id): return (book(id, catalog), "Kitabın tamamı")
        case .topic(let id):
            let owner = catalog.topics.first { $0.id == id }?.sourceID
            return (owner.map { book($0, catalog) } ?? "Konu", catalog.topicPath(id)?.joined(separator: " › ") ?? "Konu bulunamadı")
        case let .pages(source, first, last): return (book(source, catalog), "Sayfa \(first)–\(last)")
        case .wrong(let id):
            let note = (try? ws.notebook())?.wrongNotes.first { $0.id == id }
            return (note.map { TUSWrongs.book($0.sourceID, catalog) } ?? "Yanlış soru", note?.note ?? "Yanlış soru")
        }
    }

    static func reason(_ reason: PilotWrongReason) -> String {
        switch reason {
        case .knowledgeGap: return "Bilgi eksiği"
        case .confusion: return "Karıştırma"
        case .attention: return "Dikkat"
        case .time: return "Süre"
        case .other: return "Diğer"
        }
    }


    static func fullDay(_ day: LocalDay, today: LocalDay?) -> String {
        guard let date = try? day.start(in: .current) else { return day.description }
        var style = Date.FormatStyle.dateTime.day().month(.wide).weekday(.wide).locale(Locale(identifier: "tr_TR"))
        if day.year != today?.year { style = style.year() }
        return date.formatted(style)
    }
}


struct TUSReviewsLine: View {
    let workspace: PilotStudyWorkspace

    static func due(_ workspace: PilotStudyWorkspace) -> StudyDueReviews? {
        guard let today = try? LocalDay(planningDayContaining: Date(), in: .current) else { return nil }
        return try? StudyDueReviews.read(workspace, on: today)
    }

    var body: some View {
        if let due = Self.due(workspace), due.actionableCount > 0 {
            NavigationLink(value: StudyPilotPage.reviews) {
                HStack(spacing: 10) {
                    Image(systemName: "calendar.badge.clock").foregroundStyle(due.overdue.isEmpty ? Theme.accent : Theme.warning).accessibilityHidden(true)
                    Text([due.today.isEmpty ? nil : "Bugün \(due.today.count) tekrar",
                          due.overdue.isEmpty ? nil : "\(due.overdue.count) gecikmiş tekrar"].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted).accessibilityHidden(true)
                }
                .padding(.horizontal).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}



struct TUSReviewsPage: View {
    enum Tab: String, CaseIterable { case today = "Bugün", late = "Geciken", next = "Yaklaşan" }

    let workspace: PilotStudyWorkspace
    let commit: StudyCommit
    let start: (PilotReviewApproval) -> Void
    @State private var tab: Tab = .today
    @State private var completing: PilotReviewApproval?
    @State private var postponing: PilotReviewApproval?
    @State private var note: String?
    @State private var opened = false

    var body: some View {
        let today = try? LocalDay(planningDayContaining: Date(), in: .current)
        List { Group {
            Section {
                Picker("Liste", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            if let note { Section { Text(note).foregroundStyle(Theme.completed) } }
            if let today, let notebook = try? workspace.notebook(), let queue = try? notebook.queue(on: today),
               let due = try? StudyDueReviews.read(workspace, on: today, queue: queue) {
                lists(due: due, queue: queue, scheduled: notebook.scheduled, today: today)
            } else {
                Section { Label("Tekrar listesi doğrulanamadı.", systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning) }
            }
        }.listRowBackground(Theme.card) }
        .themedList()

        .onAppear {
            guard !opened else { return }
            opened = true
            if let due = TUSReviewsLine.due(workspace), due.today.isEmpty, !due.overdue.isEmpty { tab = .late }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: StudyPilotPage.reviewAdd) { Image(systemName: "plus") }.accessibilityLabel("Tekrar ekle")
            }
        }
        .confirmationDialog("Nasıldı? (kapalı kitap)", isPresented: Binding(get: { completing != nil }, set: { if !$0 { completing = nil } }),
                            titleVisibility: .visible, presenting: completing) { approval in
            ForEach(1...5, id: \.self) { value in Button(RecallWords.short(value)) { complete(approval, recall: value) } }
        } message: { _ in Text("İyi ya da Çok iyi dersen sonraki tekrar daha ileri bir güne konur.") }
        .sheet(isPresented: Binding(get: { postponing != nil }, set: { if !$0 { postponing = nil } })) {
            if let approval = postponing, let today { TUSPostponeSheet(first: workspace.originalDue(approval.id), today: today) { postpone(approval, to: $0) } }
        }
    }

    @ViewBuilder private func lists(due: StudyDueReviews, queue: ReviewQueueSnapshot, scheduled: [PilotReviewApproval], today: LocalDay) -> some View {
        switch tab {
        case .today: section(due.today, scheduled, today, empty: "Bugün tekrar yok.")
        case .late: section(due.overdue, scheduled, today, empty: "Geciken tekrar yok.")
        case .next: section(queue.upcoming, scheduled, today, empty: "Yaklaşan tekrar yok.")
        }
        if tab != .next, !due.held.isEmpty {
            Section {
                ForEach(due.held, id: \.id) { entry in row(entry, scheduled, today, held: true) }
            } header: { Text("Doldurma bitince") } footer: { Text("Kitaplar dolunca tarihleriyle plana girer; gecikmiş sayılmaz.") }
        }
        if !queue.conflicts.isEmpty || !queue.futureEvidence.isEmpty {
            Section { Text("Bazı tekrarlar inceleme bekliyor; otomatik değiştirilmedi.").foregroundStyle(Theme.warning) }
        }
    }

    private func section(_ entries: [StudyReviewEntry], _ scheduled: [PilotReviewApproval], _ today: LocalDay, empty: String) -> some View {
        Section {
            if entries.isEmpty { Text(empty).foregroundStyle(Theme.muted) }
            ForEach(entries, id: \.id) { row($0, scheduled, today, held: false) }
        }
    }

    @ViewBuilder private func row(_ entry: StudyReviewEntry, _ scheduled: [PilotReviewApproval], _ today: LocalDay, held: Bool) -> some View {
        if let approval = scheduled.first(where: { $0.id == entry.id.rawValue }) {
            let name = TUSNames.review(approval.subject, workspace)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name.title).font(.body.weight(.medium)).foregroundStyle(Theme.text)
                    Text(name.detail).font(.subheadline).foregroundStyle(Theme.text).lineLimit(3)
                    Text(when(entry.dueDay, approval, today)).font(.subheadline)
                        .foregroundStyle(entry.dueDay < today && !held ? Theme.warning : Theme.muted)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 4)
                if !held {
                    Menu {
                        if case .wrong = approval.subject {} else { Button("Başlat", systemImage: "play") { start(approval) } }
                        Button("Tamamladım", systemImage: "checkmark") { completing = approval }
                        Button("Ertele", systemImage: "calendar") { postponing = approval }
                    } label: { Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44) }
                    .accessibilityLabel("\(name.title) seçenekleri")
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if !held {
                    Button("Tamamladım") { completing = approval }.tint(Theme.completed)
                    Button("Ertele") { postponing = approval }.tint(Theme.muted)
                }
            }
        }
    }


    private func when(_ due: LocalDay, _ approval: PilotReviewApproval, _ today: LocalDay) -> String {
        let first = workspace.originalDue(approval.id) ?? due
        let moved = first != due ? " · ilk tarihi " + TUSNames.fullDay(first, today: today) : ""
        if due > today || due == today { return (due == today ? "Bugün" : TUSNames.fullDay(due, today: today)) + moved }
        return TUSNames.fullDay(first, today: today) + " · \(today.days(since: first)) gün gecikti"
    }

    private func complete(_ approval: PilotReviewApproval, recall: Int) {
        guard let today = try? LocalDay(planningDayContaining: Date(), in: .current) else { return }
        let evidence = PilotRecallEvidence(day: PilotStudyDay(today), recall: recall)
        var next: PilotReviewApproval?
        let done = UUID(), planned = UUID()
        let saved = commit { ws in
            try ws.appendNotebook(.init(operation: done, mutation: .complete(expected: approval, evidence: evidence)))
            next = TUSReview.next(for: approval.subject, notebook: try ws.notebook(), from: today, workspace: ws, initialRecall: recall)
            if let next { try ws.appendNotebook(.init(operation: planned, mutation: .approve(next))) }
        }
        guard saved else { return }
        let due = next.flatMap { try? $0.due.value() }
        note = "Tamamlandı." + (due.map { " Sonraki: " + TUSNames.fullDay($0, today: today) } ?? "")
    }

    private func postpone(_ approval: PilotReviewApproval, to day: LocalDay) {
        let operation = UUID()
        if commit({ try $0.postponeReview(approval.id, to: day, operation: operation) }) { note = nil }
        postponing = nil
    }
}

private struct TUSPostponeSheet: View {
    let first: LocalDay?
    let today: LocalDay
    let save: (LocalDay) -> Void
    @State private var date = Date().addingTimeInterval(86_400)
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    DatePicker("Yeni gün", selection: $date, in: Date()..., displayedComponents: .date).datePickerStyle(.graphical)
                } footer: { if let first { Text("İlk tarihi (" + TUSNames.fullDay(first, today: today) + ") saklanır.") } }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Ertele").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { if let day = try? LocalDay(containing: date, in: .current) { save(day) } }
                }
            }
        }
    }
}


struct TUSReviewAddForm: View {
    let workspace: PilotStudyWorkspace
    let commit: StudyCommit
    @Environment(\.dismiss) private var dismiss
    @State private var source: UUID?
    @State private var topic: UUID?
    @State private var first = ""
    @State private var last = ""
    @State private var date = StudyPilotView.planningNoon(Date())
    @State private var problem: String?

    var body: some View {
        Form { Group {
            Section {
                StudyBookPicker(catalog: workspace.journal.catalog, source: $source, topic: $topic)
                HStack {
                    Text("Sayfa"); Spacer()
                    TextField("İlk", text: $first).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 70)
                    Text("–")
                    TextField("Son", text: $last).keyboardType(.numberPad).frame(width: 70)
                }
                DatePicker("Gün", selection: $date, displayedComponents: .date)
            } footer: { Text(problem ?? "Sayfa yazarsan yalnız o aralık tekrar edilir.").foregroundStyle(problem == nil ? Theme.muted : Theme.warning) }
        }.listRowBackground(Theme.card) }
        .themedList()
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Kaydet", action: save).disabled(source == nil) } }
    }

    private func save() {
        guard let source, let day = try? LocalDay(containing: date, in: .current) else { return }
        let count = workspace.journal.catalog.sources.first { $0.id == source }?.pageCount
        let subject: PilotReviewSubject
        switch StudyPageEditPreview.candidate(first: first, last: last, pageCount: count) {
        case .cleared: subject = topic.map(PilotReviewSubject.topic) ?? .source(source)
        case .span(let span): subject = .pages(source: source, first: span.first, last: span.last)
        case .invalid: problem = "İlk ve son sayfayı kontrol et."; return
        case .outsideSource(let n): problem = "Bu kitap \(n) sayfa."; return
        }
        if (try? workspace.notebook())?.scheduled.contains(where: { $0.subject == subject }) == true {
            problem = "Bunun zaten açık bir tekrarı var."; return
        }
        let value = PilotReviewApproval(id: UUID(), subject: subject, due: PilotStudyDay(day))
        if commit({ try $0.appendNotebook(.init(operation: UUID(), mutation: .approve(value))) }) { dismiss() }
    }
}
