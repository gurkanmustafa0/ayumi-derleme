import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif



struct TUSRecordsPage: View {
    let workspace: PilotStudyWorkspace
    let edit: (StudyWorkRecord) -> Void
    let assign: (StudyWorkRecord) -> Void
    @State private var shown = 30
    @State private var kind = Kind.all

    private enum Kind: String, CaseIterable { case all = "Tümü", questions = "Soru", unassigned = "Atanmamış" }

    var body: some View {
        let today = try? LocalDay(planningDayContaining: Date(), in: .current)
        List { Group {

            if TUSMockExamSection(workspace: workspace).entries?.isEmpty == false {
                Section {
                    NavigationLink(value: StudyPilotPage.mockExams) { MenuRow(title: "Denemeler", symbol: "checklist", slot: .tus) }
                }
            }
            Section {
                Picker("Göster", selection: $kind) { ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            if let records = (try? workspace.journal.projection())?.records {
                let list = sorted(records)
                Section {
                    if list.isEmpty { Text("Kayıt yok.").foregroundStyle(Theme.muted) }
                    ForEach(list.prefix(shown), id: \.id) { row($0, today: today) }
                    if list.count > shown { Button("Daha eski kayıtlar") { shown += 50 } }
                }
            } else {
                Section { Label("Kayıtlar doğrulanamadı.", systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning) }
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: StudyPilotPage.record) { Image(systemName: "plus") }.accessibilityLabel("Çalışma kaydı ekle")
            }
        }
    }

    private func sorted(_ records: [StudyWorkRecord]) -> [StudyWorkRecord] {
        records.filter { r in
            switch kind {
            case .all: return true
            case .questions: return r.questions != nil
            case .unassigned: return UnassignedStudy.isUnassigned(r.sourceID.rawValue) && !MockExams.isBookless(r)
            }
        }
        .sorted { a, b in a.day != b.day ? a.day > b.day : a.id.rawValue.uuidString < b.id.rawValue.uuidString }
    }

    private func row(_ r: StudyWorkRecord, today: LocalDay?) -> some View {
        let exam = MockExams.isBookless(r)
        let free = UnassignedStudy.isUnassigned(r.sourceID.rawValue) && !exam
        return Button { free ? assign(r) : edit(r) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(exam ? MockExams.noteMark : TUSNames.book(r.sourceID.rawValue, workspace.journal.catalog)).foregroundStyle(free ? Theme.accent : Theme.text)
                    Text(detail(r, today: today)).font(.subheadline).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 4)
                Text(r.totalSeconds.map { TodayText.duration(Int($0 / 60)) } ?? "—").monospacedDigit().foregroundStyle(Theme.text)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(free ? "Kitap atamak için dokun" : "Düzenlemek için dokun")
        .contextMenu {
            Button("Kitabını değiştir", systemImage: "book") { assign(r) }
            Button("Düzenle", systemImage: "pencil") { edit(r) }
        }
    }

    private func detail(_ r: StudyWorkRecord, today: LocalDay?) -> String {
        var parts = [TUSBooks.day(r.day, today: today)]
        if let topic = r.topicID, let name = workspace.journal.catalog.topics.first(where: { $0.id == topic.rawValue })?.title { parts.append(name) }
        if let p = r.pages { parts.append("s. \(p.first)–\(p.last)") }
        if let q = r.questions { parts.append("D \(q.correct) Y \(q.incorrect) B \(q.blank)") }

        if UnassignedStudy.isUnassigned(r.sourceID.rawValue), !r.note.isEmpty, r.note != MockExams.noteMark { parts.append(r.note) }
        return parts.joined(separator: " · ")
    }
}



struct TUSManualRecordForm: View {
    let workspace: PilotStudyWorkspace
    let commit: StudyCommit
    let onDraft: (Bool) -> Void
    let saved: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var source: UUID?
    @State private var topic: UUID?
    @State private var date = StudyPilotView.planningNoon(Date())
    @State private var dated = false
    @Environment(\.browsedDay) private var browsedDay
    @State private var minutes = 0
    @State private var phase = PilotStudyPhase.bookFilling
    @State private var first = ""
    @State private var last = ""
    @State private var correct = ""
    @State private var incorrect = ""
    @State private var blank = ""
    @State private var recall = 0
    @State private var isExam = false
    @State private var note = ""
    @State private var problem: String?

    @State private var recordID = UUID()
    @State private var operation = UUID()

    private var typed: Bool { minutes > 0 || ![first, last, correct, incorrect, blank, note].allSatisfy(\.isEmpty) }

    var body: some View {
        Form { Group {
            Section {
                StudyBookPicker(catalog: workspace.journal.catalog, source: $source, topic: $topic, exam: $isExam)
                DatePicker("Gün", selection: $date, displayedComponents: .date)
                DurationField(title: "Süre", minutes: $minutes, range: 0...1439, step: 1)
                if minutes > 0, source != nil {
                    Picker("Ne yaptın", selection: $phase) {
                        ForEach(PilotStudyPhase.allCases, id: \.self) { Text(StudyPhaseText.name($0)).tag($0) }
                    }
                    .pickerStyle(.menu)
                }
            } footer: { if let problem { Text(problem).foregroundStyle(Theme.warning) } }
            if source != nil {
                Section("Ayrıntı") {
                    fields("Sayfa", [("İlk", $first), ("Son", $last)])
                    counts
                    Picker("Nasıldı?", selection: $recall) {
                        Text("Seçilmedi").tag(0)
                        ForEach(1...5, id: \.self) { Text(RecallWords.short($0)).tag($0) }
                    }
                    .pickerStyle(.menu)
                }
            } else if isExam {
                Section { counts }
            }
            Section { TextField("Not", text: $note, axis: .vertical) }
        }.listRowBackground(Theme.card) }
        .themedList()
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Kaydet", action: save).disabled(!typed) } }
        .onChange(of: typed) { _, now in onDraft(now) }
        .onAppear {
            if !dated, let start = try? browsedDay?.start(in: .current) { date = start.addingTimeInterval(12 * 3600) }
            dated = true
        }
        .onDisappear { onDraft(false) }
        .onChange(of: source) { _, next in

            guard let next, let day = try? LocalDay(planningDayContaining: Date(), in: .current) else { return }
            phase = workspace.fillingPhase(for: RecordID(next), on: day) ?? .bookFilling
        }
    }

    private var counts: some View { fields("Soru", [("Doğru", $correct), ("Yanlış", $incorrect), ("Boş", $blank)]) }

    private func fields(_ title: String, _ list: [(String, Binding<String>)]) -> some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer(minLength: 4)
            ForEach(list.indices, id: \.self) { i in
                TextField(list[i].0, text: list[i].1).keyboardType(.numberPad).multilineTextAlignment(.center)
                    .frame(width: 68, height: 40)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityLabel(list[i].0)
            }
        }
    }

    private func save() {
        func number(_ t: String) -> Int? { Int(t.trimmingCharacters(in: .whitespaces)) }
        guard let day = try? LocalDay(containing: date, in: .current) else { return }
        let count = workspace.journal.catalog.sources.first { $0.id == source }?.pageCount
        var pages: PageSpan?
        var questions: QuestionResult?
        if source != nil || isExam {
            if source != nil { switch StudyPageEditPreview.candidate(first: first, last: last, pageCount: count) {
            case .cleared: break
            case .span(let span): pages = span
            case .invalid: problem = "İlk ve son sayfayı kontrol et."; return
            case .outsideSource(let n): problem = "Bu kitap \(n) sayfa."; return
            } }
            let filled = [correct, incorrect, blank].filter { !$0.isEmpty }
            if !filled.isEmpty {
                guard filled.allSatisfy({ number($0) != nil }),
                      let q = try? QuestionResult(correct: number(correct) ?? 0, incorrect: number(incorrect) ?? 0, blank: number(blank) ?? 0) else {
                    problem = "Doğru, yanlış ve boş sayılarını kontrol et."; return
                }
                questions = q
            }
        }
        let rating = source == nil ? nil : RecallRating(rawValue: recall)
        let book = source ?? (isExam ? MockExams.sourceID : UnassignedStudy.sourceID)
        let work: PilotStudyPhase = source != nil ? phase : isExam ? .questions : UnassignedStudy.phase
        guard let record = try? StudyWorkRecord(id: RecordID(recordID), day: day, sourceID: RecordID(book), topicID: topic.map { RecordID($0) },
                                                pages: pages, secondsByPhase: minutes > 0 ? [work.domain: TimeInterval(minutes * 60)] : [:],
                                                questions: questions, recall: rating, note: note) else {
            problem = "Kayıt eksik; alanları kontrol et."; return
        }
        let event = PilotStudyEvent(operation: operation, mutation: .save(record: PilotStudyRecord(record), fromTimer: false))
        let detailed = pages != nil || questions != nil || rating != nil
        var outcome = StudyReviewOutcome()
        let strategyWorkspace = workspace
        let done = commit { ws in
            try ws.appendStudy(event)
            guard let source, detailed, TUSReview.automatic, SessionReviewPolicy.plansReview(record) else { return }
            let evidence = PilotRecallEvidence(day: PilotStudyDay(day), recall: rating?.rawValue, correct: questions?.correct,
                                               incorrect: questions?.incorrect, blank: questions?.blank)
            outcome = try ws.settleReviews(source: source, topic: topic, pages: pages, studied: day, evidence: evidence, plan: nil,
                                           planReview: { TUSReview.next(for: $0, notebook: $1, from: $2, workspace: strategyWorkspace, initialRecall: rating?.rawValue) })
        }
        guard done else { return }
        let next = outcome.next.flatMap { try? $0.due.value() }.map { " Sonraki tekrar: " + TUSNames.fullDay($0, today: nil) + "." } ?? ""
        saved("Kaydedildi." + (outcome.completed ? " Tekrar tamamlandı." : "") + next)
        dismiss()
    }
}



struct TUSLibraryPage: View {
    let workspace: PilotStudyWorkspace
    let action: @MainActor (UUID) -> TUSBookAction
    let go: (StudyPilotPage) -> Void

    var body: some View {
        ScrollView {
            Group {
                if workspace.journal.catalog.sources.isEmpty {
                    ContentUnavailableView {
                        Label("Henüz kitap yok", systemImage: "books.vertical")
                    } actions: {
                        Button("İlk kitabını ekle") { go(.addBook) }.buttonStyle(ThemePrimaryButtonStyle())
                    }
                    .padding(.top, 60)
                } else {
                    TUSShelfCard(workspace: workspace, action: action)
                }
            }
            .padding(16)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Kitap ekle", systemImage: "book") { go(.addBook) }
                    Button("İçindekileri toplu ekle", systemImage: "list.bullet.indent") { go(.bulk) }
                    Button("Kaynaklar ve konular", systemImage: "folder") { go(.catalog) }
                    Button("Kitap sırası", systemImage: "arrow.up.arrow.down") { go(.bookOrder) }
                    Button("TUS yol haritası", systemImage: "map") { go(.roadmap) }
                    Button("İçerik hedefi", systemImage: "flag") { go(.contentGoal) }
                    Button("Sınav ve süre hedefi", systemImage: "flag.checkered") { go(.progress) }
                } label: {
                    Image(systemName: "ellipsis").font(.title3.weight(.semibold)).foregroundStyle(Theme.text)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Kitaplarım menüsü")
            }
        }
    }
}


struct TUSCatalogPage: View {
    let workspace: PilotStudyWorkspace
    let go: (StudyPilotPage) -> Void
    @State private var open: Set<UUID> = []
    @State private var search = ""

    var body: some View {
        let catalog = workspace.journal.catalog
        let words = TaskShapingSearch.key(search)
        List { Group {
            if catalog.sources.isEmpty {
                Section { NavigationLink("İlk kitabını ekle", value: StudyPilotPage.addBook) }
            }
            ForEach(catalog.sources, id: \.id) { book in
                let rows = catalog.outline(sourceID: book.id)
                let hits = words.isEmpty ? rows : rows.filter { TaskShapingSearch.key($0.topic.title).contains(words) }
                if words.isEmpty || !hits.isEmpty || TaskShapingSearch.key(book.title).contains(words) {
                    Section {
                        NavigationLink(value: StudyPilotPage.book(book.id)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(TUSBooks.name(book)).font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                                Text([book.course, rows.isEmpty ? nil : "\(rows.count) konu", book.pageCount.map { "\($0) sayfa" }]
                                    .compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(Theme.muted)
                            }
                        }
                        if !rows.isEmpty {
                            DisclosureGroup("Konular", isExpanded: Binding(
                                get: { open.contains(book.id) || !words.isEmpty },
                                set: { if $0 { open.insert(book.id) } else { open.remove(book.id) } })) {
                                ForEach(hits, id: \.topic.id) { row in
                                    HStack {
                                        Text(row.topic.title).font(row.depth == 0 ? .body : .subheadline)
                                        Spacer(minLength: 4)
                                        if let f = row.topic.firstPage, let l = row.topic.lastPage {
                                            Text("\(f)–\(l)").font(.subheadline).monospacedDigit().foregroundStyle(Theme.muted)
                                        }
                                    }
                                    .padding(.leading, CGFloat(row.depth) * 16)
                                }
                            }
                        }
                    }
                }
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .searchable(text: $search, prompt: "Kitap ya da konu")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Kitap ekle", systemImage: "book") { go(.addBook) }
                    Button("Konu ekle", systemImage: "text.badge.plus") { go(.addTopic) }
                    Button("İçindekileri toplu ekle", systemImage: "list.bullet.indent") { go(.bulk) }
                } label: { Image(systemName: "plus") }
                .accessibilityLabel("Ekle")
            }
        }
    }
}
