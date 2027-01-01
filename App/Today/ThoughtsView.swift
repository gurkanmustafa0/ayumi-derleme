import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif



struct ThoughtsView: View {
    @Bindable var today: TodayScreenModel
    @Bindable var life: LifePilotScreenModel
    @Bindable var study: StudyPilotScreenModel

    let askCoach: (String) -> Void
    @State private var text = ""

    static let unsavedKey = "thoughts.unsaved"

    static func keepUnsaved(_ text: String, on day: LocalDay?) {
        let d = UserDefaults.standard
        d.set((d.stringArray(forKey: unsavedKey) ?? []) + [(day?.description ?? "") + "|" + text], forKey: unsavedKey)
    }
    private static func parts(_ line: String) -> (day: LocalDay?, text: String) {
        let p = line.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard p.count == 2 else { return (nil, line) }
        return (try? CoachPilotState.day(fromKey: p[0]), p[1])
    }
    @State private var unsaved: [String] = []
    @State private var saved: String?
    @State private var turning: Turning?
    @State private var editing: Thought?
    @State private var editText = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    struct Turning: Identifiable { let thought: Thought; let kind: Thought.Turn; var id: String { thought.id.uuidString + kind.rawValue } }

    var body: some View {
        let open = today.state?.openThoughts ?? [], closed = today.state?.closedThoughts ?? []
        NavigationStack {
            List {
                Section {
                    TextField("Aklına gelen…", text: $text, axis: .vertical).lineLimit(2...6).focused($focused)
                    Button(action: save) { Text("Kaydet").frame(maxWidth: .infinity) }.buttonStyle(ThemePrimaryButtonStyle())
                        .disabled(Thought.clean(text) == nil)
                    if let saved { Text(saved).font(.footnote).foregroundStyle(Theme.muted) }
                } footer: { Text("Konuşmak için klavyedeki mikrofona dokun ya da Siri'ye \"Ayumi'de aklıma geldi\" de.") }
                    .listRowBackground(Theme.card)
                if !unsaved.isEmpty {
                    Section("Henüz kaydedilemeyenler") {
                        ForEach(Array(unsaved.enumerated()), id: \.offset) { Text(Self.parts($0.element).text) }
                        Button("Yeniden dene") { retryUnsaved() }
                    }.listRowBackground(Theme.card)
                }
                ForEach(doubles) { d in double(d) }
                if !open.isEmpty { Section("Bekleyenler") { ForEach(open) { row($0) } }.listRowBackground(Theme.card) }
                if !closed.isEmpty {
                    Section("Bitenler") {
                        ForEach(closed) { t in
                            LabeledContent(t.text, value: t.turn?.title ?? "").foregroundStyle(Theme.muted)
                                .swipeActions {
                                    Button("Sil", role: .destructive) { remove(t.id) }
                                    if t.turn == .done { Button("Geri al") { today.turnThought(t.id, nil) } }
                                }
                        }
                    }.listRowBackground(Theme.card)
                }
            }
            .themedList()
            .navigationTitle("Aklıma geldi").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } } }
            .onAppear { if open.isEmpty { focused = true } }
            .onAppear { retryUnsaved() }
            .alert("Notu düzelt", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }), presenting: editing) { t in
                TextField("Not", text: $editText)
                Button("Kaydet") { today.editThought(t.id, editText) }
                Button("Vazgeç", role: .cancel) {}
            }
            .sheet(item: $turning) { t in ThoughtTurnSheet(today: today, life: life, study: study, thought: t.thought, kind: t.kind) { saved = $0 } }
        }
    }



    static func outputs(_ life: LifePilotScreenModel, _ study: StudyPilotScreenModel) -> ThoughtOutputs {
        .init(reminders: life.state.map { Set($0.openReminders.map(\.id)) }, cards: study.workspace?.notesWithCards)
    }




    static func confirmed(_ today: TodayScreenModel, _ life: LifePilotScreenModel, _ study: StudyPilotScreenModel) -> ThoughtOutputs? {
        let lifeRead = life.confirmed(), studyRead = study.confirmed()
        guard today.confirmed() else { return nil }
        let all = outputs(life, study)
        return .init(reminders: lifeRead ? all.reminders : nil, cards: studyRead ? all.cards : nil)
    }
    static let planUnread = "Plan kayıtları şu an okunamıyor. Hiçbir şey değişmedi. Biraz sonra yeniden dene."

    private var doubles: [CoachPilotState.ThoughtDouble] {
        guard let day = today.day, let state = today.state else { return [] }
        return state.thoughtDoubles(today: day, Self.outputs(life, study))
    }

    private static func name(_ k: Thought.Turn) -> String { k == .task ? "Görev" : k == .reminder ? "Hatırlatıcı" : "Kart" }

    private func double(_ d: CoachPilotState.ThoughtDouble) -> some View {
        Section {
            Text(d.thought.gone == true ? "Silinen not: " + what(d.id) : d.thought.text)
            ForEach(d.kinds, id: \.self) { k in Button(answer(d, k)) { settle(d, keep: k) } }
            Button("Hepsi kalsın") { settle(d, keep: nil) }
        } header: { Text("İki cihazda iki ayrı şeye çevrilmiş") } footer: {
            Text("Bu nottan hem " + d.kinds.map { Self.name($0).lowercased(with: Locale(identifier: "tr_TR")) }.joined(separator: " hem ") + " var. Sen seçmeden hiçbiri değişmez." + (d.kinds.contains(.card) && study.workspace?.noteMadeCard(d.id) == true ? " Arşive giden kart, tekrar geçmişiyle durur." : ""))
        }.listRowBackground(Theme.card)
    }


    private func answer(_ d: CoachPilotState.ThoughtDouble, _ keep: Thought.Turn) -> String {
        let rest = d.kinds.filter { $0 != keep }.map { $0 == .card ? (study.workspace?.noteMadeCard(d.id) == true ? "kart arşive" : "kart da destesinde kalsın ama nottan ayrılsın") : $0 == .task ? "görev silinsin" : "hatırlatıcı silinsin" }
        return Self.name(keep) + " kalsın, " + rest.joined(separator: ", ")
    }


    private func what(_ id: UUID) -> String {
        life.state?.openReminders.first { $0.id == id }?.title ?? study.workspace?.liveCards(ofNote: id).first?.front ?? ""
    }

    private func remove(_ id: UUID) {
        guard let all = Self.confirmed(today, life, study) else { saved = Self.planUnread; return }
        if let unknown = all.unknown { saved = unknown; return }
        today.removeThought(id, all)
        saved = today.message
    }



    private func settle(_ d: CoachPilotState.ThoughtDouble, keep: Thought.Turn?) {

        guard let all = Self.confirmed(today, life, study), let day = today.day, let state = today.state else { saved = Self.planUnread; return }
        if let unknown = all.unknown { saved = unknown; return }
        guard state.thoughtDoubles(today: day, all).contains(where: { $0.id == d.id && $0.kinds == d.kinds }) else { saved = "Bu arada kayıtlar değişti; yeniden bak."; return }
        guard today.settleThought(d.id, keep: keep, words: what(d.id)) else { saved = today.message ?? "Kaydedilemedi; yeniden dene."; return }
        if let keep {
            if keep != .reminder, d.kinds.contains(.reminder) {
                life.removeReminder(d.id)
                guard life.state?.openReminders.contains(where: { $0.id == d.id }) == false else { saved = life.message ?? "Hatırlatıcı silinemedi."; return }
            }
            if keep != .card, d.kinds.contains(.card), let failed = study.applyEdit({ try $0.retireCards(ofNote: d.id) }) { saved = failed; return }
        }
        saved = "Tamam."
    }

    private func save() {
        guard today.addThought(text) else { saved = today.message ?? "Kaydedilemedi; yazdığın duruyor."; return }
        text = ""
        saved = "Kaydedildi."
        retryUnsaved()
    }


    private func retryUnsaved() {
        let d = UserDefaults.standard
        let left = (d.stringArray(forKey: Self.unsavedKey) ?? []).filter { let p = Self.parts($0); return !today.addThought(p.text, on: p.day) }
        if left.isEmpty { d.removeObject(forKey: Self.unsavedKey) } else { d.set(left, forKey: Self.unsavedKey) }
        unsaved = left
    }

    private func row(_ t: Thought) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { editText = t.text; editing = t } label: { Text(t.text).foregroundStyle(Theme.text).multilineTextAlignment(.leading) }
                .buttonStyle(.plain).accessibilityHint("Düzeltmek için dokun")
            HStack(spacing: 16) {
                Menu {
                    Button("Görev yap", systemImage: "checklist") { turning = .init(thought: t, kind: .task) }
                    Button("Hatırlat", systemImage: "bell") { turning = .init(thought: t, kind: .reminder) }
                    Button("Tekrar sorusu yap", systemImage: "rectangle.on.rectangle.angled") { turning = .init(thought: t, kind: .card) }
                    Button("Koç'a sor", systemImage: "bubble.left") { dismiss(); askCoach("Aklıma geldi: \(t.text)\nBunu bana kısaca açıkla.") }
                } label: { Text("Dönüştür").frame(minHeight: 44).contentShape(Rectangle()) }
                Button { today.turnThought(t.id, .done) } label: { Text("Tamam").frame(minHeight: 44).contentShape(Rectangle()) }
                Spacer(minLength: 0)
                Text(TodayText.recordDay(t.day)).font(.caption).foregroundStyle(Theme.muted)
            }
            .font(.subheadline).buttonStyle(.borderless).foregroundStyle(Theme.accent)
        }
        .padding(.vertical, 2)
        .swipeActions { Button("Sil", role: .destructive) { remove(t.id) } }
    }
}



struct ThoughtTurnSheet: View {
    @Bindable var today: TodayScreenModel
    @Bindable var life: LifePilotScreenModel
    @Bindable var study: StudyPilotScreenModel
    let thought: Thought
    let kind: Thought.Turn
    let done: (String) -> Void
    @State private var title = ""
    @State private var minutes = 30
    @State private var tomorrow = false
    @State private var date = Date()
    @State private var course = ""
    @State private var question = ""
    @State private var answer = ""
    @State private var problem: String?

    @State private var reminderReceipt: ThoughtFormReceipt<LifePilotState.ReminderRecord>?
    @State private var cardReceipt: ThoughtFormReceipt<AskedAgainCard>?
    private typealias Base = ThoughtFormBase<LifePilotState.NoteTrace, PilotStudyWorkspace.NoteTrace>


    @State private var base = Base(nil)
    @State private var asking: Base.Trace?
    private var trace: Base.Trace? {
        guard let life = life.state, let workspace = study.workspace else { return nil }
        return .init(life: life.noteTrace(thought.id), cards: workspace.noteTrace)
    }
    @State private var initialized = false
    private static let staleForm = "Bu formun önceki kaydı değişmiş veya sonucu belirsiz. Hiçbir şey yeniden yazılmadı. Önce Yaşam/TUS kaydını kontrol et. Formu kapatıp yeniden açarak kaydetmek yeni bir dönüşüm sayılır. Yazdıklarını kopyalayabilirsin."
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    switch kind {
                    case .card:
                        LifeTextField(title: "Ders", prompt: "Örn. Dahiliye", text: $course)
                        if !courses.isEmpty { ChoiceChips(options: courses.map { QuickOption(title: $0) }, selected: course) { course = $0 } }
                        TextField("Soru", text: $question, axis: .vertical).lineLimit(1...5)
                        TextField("Cevap", text: $answer, axis: .vertical).lineLimit(2...8)
                    case .reminder:
                        LifeTextField(title: "Ne?", prompt: "", text: $title)
                        DatePicker("Ne zaman", selection: $date, in: Date()...)
                    default:
                        LifeTextField(title: "İş", prompt: "", text: $title)
                        DurationField(title: "Süre", minutes: $minutes)
                        Picker("Gün", selection: $tomorrow) { Text("Bugün").tag(false); Text("Yarın").tag(true) }.pickerStyle(.segmented)
                    }
                    if let problem { Text(problem).foregroundStyle(Theme.warning) }
                } footer: { if kind == .card { Text("Kart, tekrar sırasına girer; Tekrarlar'da sorulur.") } }
                    .listRowBackground(Theme.card)
            }
            .themedList()
            .navigationTitle(kind == .card ? "Tekrar sorusu" : kind == .reminder ? "Hatırlat" : "Görev yap").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Kaydet") { save() }.fontWeight(.semibold) }
            }
            .alert("Yeni kayıt oluşturulsun mu?", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { seen in
                Button("Yeni kayıt oluştur") { save(agreed: seen) }
                Button("Vazgeç", role: .cancel) { problem = "Hiçbir şey yazılmadı. Yazdıkların burada." }
            } message: { _ in
                Text("Bu form açıkken kayıtların değişti. Bu nottan öbür cihazında bir şey yapılıp bitirilmiş ya da silinmiş olabilir. Henüz hiçbir şey yazılmadı."
                     + (kind == .reminder ? " Bu notun hatırlatıcısı tamamlandıysa yenisi onun yerine geçer." : ""))
            }
            .onAppear {
                guard !initialized else { return }
                initialized = true
                base = Base(trace)
                title = thought.title(kind == .reminder ? LifePilotState.maximumTextLength : 80)
                question = thought.text
                date = Self.evening()
            }
            #if AYUMI_SHOTS
            .task {


                guard ShotRoute.name == "aklima-eski-form" else { return }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                _ = study.applyEdit {
                    _ = try $0.askAgain(.init(course: "Örnek", question: "Örnek?", answer: "Evet"), ofNote: thought.id, on: today.day, syncEnabled: false)
                    try $0.deleteCard(thought.id)
                }
            }
            #endif
        }
        .presentationDetents([.medium, .large])
    }


    private static func evening() -> Date {
        let now = Date(), eight = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: now) ?? now
        return eight > now.addingTimeInterval(600) ? eight : now.addingTimeInterval(3600)
    }

    private var courses: [String] {
        guard let ws = study.workspace else { return [] }
        let all = ws.cardStore.decks.filter { !$0.isArchived }.map(\.title) + ws.journal.catalog.sources.map(\.course)
        var seen = Set<String>()
        return Array(all.filter { !$0.isEmpty && seen.insert($0.lowercased(with: Locale(identifier: "tr_TR"))).inserted }.prefix(8))
    }


    private func save(agreed: Base.Trace? = nil) {


        guard let all = ThoughtsView.confirmed(today, life, study), let day = today.day, let state = today.state else { problem = ThoughtsView.planUnread; return }
        if let refusal = state.thoughtRefusal(thought.id, kind, today: day, all) {
            problem = refusal + " Yazdıkların burada; kapatmadan kopyalayabilirsin."
            return
        }



        let isOwn = reminderReceipt != nil || cardReceipt != nil
        let isInUse = all.reminders?.contains(thought.id) == true || all.cards?.contains(thought.id) == true
        if !isOwn, !isInUse {
            guard let now = trace else { problem = ThoughtsView.planUnread; return }
            guard base.allows(now, agreed: agreed) else {
                if agreed == nil { problem = nil; asking = now } else { problem = "Sen onaylarken kayıtlar yine değişti. Hiçbir şey yazılmadı; Kaydet'e basınca yeniden sorulur." }
                return
            }
        }
        switch kind {
        case .card:
            func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard !clean(course).isEmpty, !clean(question).isEmpty, !clean(answer).isEmpty else { problem = "Ders, soru ve cevap gerekiyor."; return }
            var outcome: AskedAgainCard.Outcome?
            let card = AskedAgainCard(course: clean(course), topic: nil, question: clean(question), answer: clean(answer), source: nil)
            switch ThoughtFormReceipt.retry(cardReceipt, note: thought.id, input: card) {
            case .closeOnly: finish("Kart için yeni kayıt yazılmadı."); return
            case .refuse: problem = Self.staleForm; return
            case .first: break
            }


            let failed = study.applyEdit { outcome = try $0.askAgain(card, ofNote: thought.id, on: today.day, syncEnabled: TUSCards.syncEnabled) }
            if let failed {
                if let outcome {
                    if case .already(_, true, _) = outcome {} else {
                        cardReceipt = .init(note: thought.id, input: card, confirmed: false)
                    }
                }
                problem = failed; return
            }
            if case let .already(deck, true, _)? = outcome {
                if let own = study.workspace?.liveCards(ofNote: thought.id).first {
                    problem = "Bu nottan zaten bir kart yapılmış: \"\(own.front)\" (\(deck)). Yeni bir şey yazılmadı. Ayrı bir soru istiyorsan yazdıklarını kopyala, bu notu Tamam ile kapat ve yeni bir not aç."
                } else {
                    problem = "Aynı soru \"\(deck)\" destesinde başka cevapla duruyor. Yeni bir şey yazılmadı. Soruyu farklı sorabilir ya da yazdıklarını kopyalayıp o kartı destesinden düzeltebilirsin."
                }
                return
            }
            guard let outcome else { problem = "Kartın sonucu doğrulanamadı."; cardReceipt = .init(note: thought.id, input: card, confirmed: false); return }
            cardReceipt = .init(note: thought.id, input: card, confirmed: true)
            finish(outcome.text)
        case .reminder:
            guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { problem = "Hatırlatıcıya bir ad ver."; return }
            guard let day = try? LocalDay(containing: date, in: .current) else { problem = "Tarih okunamadı."; return }
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            let time = String(format: "%02d:%02d", c.hour ?? 9, c.minute ?? 0)
            let record = LifePilotState.ReminderRecord(id: thought.id, area: .other, title: title, dueDay: day, dueTime: time)
            switch ThoughtFormReceipt.retry(reminderReceipt, note: thought.id, input: record) {
            case .closeOnly: finish("Hatırlatıcı için yeni kayıt yazılmadı."); return
            case .refuse: problem = Self.staleForm; return
            case .first: break
            }
            guard let lifeState = life.state else { problem = ThoughtsView.planUnread; return }
            switch lifeState.noteReminder(record, wrote: nil) {
            case .write:



                var validation = lifeState
                do { _ = try validation.saveReminder(record, again: true, operationID: OperationID(UUID())) }
                catch { problem = "Hatırlatıcı bilgileri geçersiz. Adı ve tarihi kontrol et."; return }
                reminderReceipt = .init(note: thought.id, input: record, confirmed: false)
                guard life.saveReminder(record, again: true) else { problem = life.message; return }
                reminderReceipt = .init(note: thought.id, input: record, confirmed: true)
                finish("Hatırlatıcı kuruldu.")
            case .written(let there):
                reminderReceipt = .init(note: thought.id, input: record, confirmed: true)
                finish("Hatırlatıcı kurulu: \(there.title).")
            case .other(let there):
                problem = "Bu nottan zaten bir hatırlatıcı kurulmuş: \"\(there.title)\", \(there.dueDay ?? "son günü yok") \(there.dueTime ?? ""). Ona dokunulmadı. Bu notu Tamam ile kapat; hatırlatıcıyı Yaşam'dan düzeltebilirsin. Yazdıkların burada; kapatmadan kopyalayabilirsin."
            }
        default:
            let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { problem = "İşe bir ad ver."; return }
            guard today.turnThoughtIntoTask(thought.id, title: name, minutes: minutes, tomorrow: tomorrow) else {
                problem = today.message ?? (tomorrow ? "Yarına eklenemedi; aynı iş orada olabilir." : "Eklenemedi; hiçbir şey değişmedi.")
                return
            }
            done(tomorrow ? "Yarına eklendi." : "Bugünün işlerine eklendi.")
            dismiss()
        }
    }



    private func finish(_ words: String) {
        guard today.turnThought(thought.id, kind) else {
            problem = words + " Ama not kapatılamadı. Aynı formu değiştirmeden yeniden Kaydet'e bas; yalnız not kapatılır."
            return
        }
        done(words)
        dismiss()
    }
}
