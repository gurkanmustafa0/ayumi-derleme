import SwiftUI
import UIKit
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif






extension StudyPilotScreenModel {

    var openTimer: StudyTimer? {
        guard let workspace, let projection = try? workspace.journal.projection() else { return nil }
        return StudyOpenSession.timer(in: projection)
    }




    func startFree() {
        guard !stoppedByDraft() else { return }
        let session = UUID(), operation = UUID(), waiting = UUID()
        let clock = PilotStudyClockSource.clock()
        report(clockEdit { try $0.startFreeTimer(session: session, operation: operation, clock: clock, in: .current, savingWaitingAs: waiting) })
    }



    func startBook(source: UUID, phase: PilotStudyPhase?, topic: UUID?, session: UUID = UUID(), fillFirst: Bool = true) -> String? {
        if let timer = openTimer, timer.status == .finished {
            if draft(of: timer)?.hasDetails == true { finishOpen = true; return "Önce bekleyen çalışmayı kaydet." }
            if timer.pendingSegment != nil { finishOpen = true; return "Önce bekleyen çalışmanın süresini onayla." }
        }
        let day = try? LocalDay(planningDayContaining: Date(), in: .current)
        let clock = PilotStudyClockSource.clock(), waiting = UUID()
        return clockEdit { ws in
            let projection = try ws.journal.projection()
            if let timer = StudyOpenSession.timer(in: projection), timer.status == .finished {
                try ws.saveSession(timer.sessionID, in: .current, operation: waiting)
            }
            try ws.startTimer(source: source, topic: topic, phase: phase, clock: clock, day: day, session: session, fillFirst: fillFirst)
        }
    }

    func control(_ action: PilotTimerAction) {
        guard let timer = openTimer else { return }
        let event = PilotStudyEvent(operation: UUID(), mutation: .control(session: timer.sessionID.rawValue, action: action,
                                                                          clock: PilotStudyClockSource.clock()))
        report(clockEdit { try $0.appendStudy(event) })
    }


    func finish() {
        guard let timer = openTimer else { return }
        if timer.status != .finished { control(.finish) }
        guard openTimer?.status == .finished else { return }
        if focusOpen { finishAfterFocus = true; focusOpen = false } else { finishOpen = true }
    }

    func discardSession() {
        guard let timer = openTimer else { return }
        let event = PilotStudyEvent(operation: UUID(), mutation: .discard(session: timer.sessionID.rawValue, clock: PilotStudyClockSource.clock()))
        if report(clockEdit { try $0.appendStudy(event) }) {
            UserDefaults.standard.removeObject(forKey: StudyFinishDraft.key)
            finishOpen = false
        }
    }

    func draft(of timer: StudyTimer) -> StudyFinishDraft? {
        StudyFinishDraft.read(UserDefaults.standard.string(forKey: StudyFinishDraft.key) ?? "", for: timer.sessionID.rawValue)
    }

    private func stoppedByDraft() -> Bool {
        guard let timer = openTimer, timer.status == .finished,
              timer.pendingSegment != nil || draft(of: timer)?.hasDetails == true else { return false }
        finishOpen = true
        return true
    }

    @discardableResult
    private func report(_ problem: String?) -> Bool {
        clockProblem = problem
        return problem == nil
    }


    func sessionTitle(_ timer: StudyTimer) -> String {
        guard let journal = workspace?.journal, let binding = journal.timerBinding(timer.sessionID.rawValue) else { return UnassignedStudy.title }
        let title = journal.sourceTitle(binding.source) ?? "Kitap bulunamadı"
        guard let topic = binding.topic, let name = journal.catalog.topics.first(where: { $0.id == topic })?.title else { return title }
        return title + " · " + name
    }




    func assignOpen(source: UUID, topic: UUID?) -> String? {
        guard let timer = openTimer else { return "Açık çalışma yok." }
        let operation = UUID()
        return clockEdit { try $0.assignSession(timer.sessionID, source: source, topic: topic, operation: operation) }
    }


    var openBinding: (source: UUID, topic: UUID?)? {
        guard let timer = openTimer, let b = workspace?.journal.timerBinding(timer.sessionID.rawValue), b.source != UnassignedStudy.sourceID else { return nil }
        return (b.source, b.topic)
    }


    func liveTime(at date: Date) -> StudyLiveTime? {
        guard let workspace, let projection = try? workspace.journal.projection() else { return nil }
        return StudyLiveTime.read(projection, at: date, evidence: PilotStudyClockSource.evidence(), in: .current)
    }
}

enum StudyClockText {
    static func clock(_ seconds: TimeInterval?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0, let s = Int(exactly: seconds.rounded(.down)) else { return "--:--:--" }
        return String(format: "%02lld:%02lld:%02lld", Int64(s / 3600), Int64((s / 60) % 60), Int64(s % 60))
    }

    static func total(_ live: StudyLiveTime?) -> String {
        guard let live, live.dayTotal != nil else { return "--:--:--" }
        return (live.isLowerBound ? "en az " : "") + clock(live.dayTotal)
    }
}


struct StudySessionTitle: View {
    let study: StudyPilotScreenModel
    let title: String
    @State private var choosing = false

    var body: some View {
        Button { choosing = true } label: {
            HStack(spacing: 6) {
                Text(title)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).opacity(0.8)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Kitap ve konu seç")
        .sheet(isPresented: $choosing) {
            if let catalog = study.workspace?.journal.catalog {
                StudyAssignSheet(catalog: catalog, start: study.openBinding) { study.assignOpen(source: $0, topic: $1) }
            }
        }
    }
}


struct StudyClockCard: View {
    @Bindable var study: StudyPilotScreenModel
    @ScaledMetric(relativeTo: .largeTitle) private var digits: CGFloat = 54

    var body: some View {
        let timer = study.openTimer
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                if let timer { StudySessionTitle(study: study, title: study.sessionTitle(timer)).font(.subheadline.weight(.semibold)).lineLimit(2) }
                else { Text("Kronometre").font(.subheadline.weight(.semibold)) }
                Spacer(minLength: 8)
                if let timer, timer.status != .finished {
                    Button { study.focusOpen = true } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Odak modu")
                }
            }
            .frame(minHeight: 44)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let live = study.liveTime(at: context.date)
                VStack(alignment: .leading, spacing: 4) {
                    Text(StudyClockText.clock(timer == nil ? 0 : live?.session))
                        .font(.system(size: digits, weight: .semibold, design: .rounded))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                        .opacity(timer?.status == .paused ? 0.6 : 1)
                    HStack {
                        Text(Self.state(timer))
                        Spacer(minLength: 8)
                        Text("Bugün " + StudyClockText.total(live)).monospacedDigit()
                    }
                    .font(.subheadline).opacity(0.85)
                }
                .accessibilityElement(children: .combine)
            }
            buttons(timer)
        }
        .foregroundStyle(Theme.onActive)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.active, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .sensoryFeedback(.impact(weight: .light), trigger: timer?.status)
        .alert("Kronometre", isPresented: Binding(get: { study.clockProblem != nil }, set: { if !$0 { study.clockProblem = nil } })) {
            Button("Tamam", role: .cancel) { study.clockProblem = nil }
        } message: { Text(study.clockProblem ?? "") }
    }

    private static func state(_ timer: StudyTimer?) -> String {
        guard let timer else { return "Hazır" }
        switch timer.status {
        case .running: return "Sürüyor"
        case .paused: return "Duraklatıldı"
        case .finished: return "Kaydedilmeyi bekliyor"
        }
    }

    @ViewBuilder private func buttons(_ timer: StudyTimer?) -> some View {
        HStack(spacing: 12) {
            switch timer?.status {
            case nil:
                button("Başlat", "play.fill", strong: true) { study.startFree() }
            case .running?:
                button("Duraklat", "pause.fill", strong: true) { study.control(.pause) }
                button("Bitir", "stop.fill") { study.finish() }
            case .paused?:
                if timer?.pendingSegment == nil { button("Devam et", "play.fill", strong: true) { study.control(.resume) } }
                button("Bitir", "stop.fill") { study.finish() }
            case .finished?:
                button("Kaydet", "checkmark", strong: true) { study.finishOpen = true }
                button("Yeni başlat", "play.fill") { study.startFree() }
            }
        }
    }

    private func button(_ title: String, _ symbol: String, strong: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.body.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(strong ? Theme.active : Theme.onActive)
                .background(strong ? Theme.onActive : Theme.onActive.opacity(0.18), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}



struct StudyFocusView: View {
    @Bindable var study: StudyPilotScreenModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var totalLarge = false
    @State private var idleBefore = false

    var body: some View {
        let timer = study.openTimer
        ZStack {
            Theme.active.ignoresSafeArea()
            VStack(spacing: 24) {
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.title3.weight(.semibold)).frame(width: 52, height: 52)
                            .background(Theme.onActive.opacity(0.15), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Odaktan çık")
                    .accessibilityHint("Oturum sürmeye devam eder")
                }
                Spacer(minLength: 0)
                if let timer {
                    StudySessionTitle(study: study, title: study.sessionTitle(timer)).font(.title3.weight(.medium)).multilineTextAlignment(.center)
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in figures(study.liveTime(at: context.date)) }
                Spacer(minLength: 0)
                controls(timer)
            }
            .foregroundStyle(Theme.onActive)
            .padding(24)
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            idleBefore = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = idleBefore }
        .onChange(of: timer?.status) { _, status in if status == nil || status == .finished { dismiss() } }
    }

    private func figures(_ live: StudyLiveTime?) -> some View {
        let session = StudyClockText.clock(live?.session), total = StudyClockText.total(live)
        return VStack(spacing: 36) {
            VStack(spacing: 6) {
                Text(totalLarge ? total : session)
                    .font(.system(size: 130, weight: .semibold, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.3)
                Text(totalLarge ? "Bugün toplam" : "Bu oturum").font(.subheadline).opacity(0.8)
            }
            .accessibilityElement(children: .combine)
            HStack {
                Spacer()
                Button {
                    withAnimation(reduceMotion ? nil : Theme.spring) { totalLarge.toggle() }
                } label: {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(totalLarge ? "Bu oturum" : "Bugün toplam").font(.caption).opacity(0.8)
                        Text(totalLarge ? session : total).font(.title2.weight(.semibold)).monospacedDigit()
                    }
                    .frame(minHeight: 52).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Büyük süreyle yer değiştirir")
            }
        }
    }

    private func controls(_ timer: StudyTimer?) -> some View {
        HStack(spacing: 16) {
            if timer?.status == .running {
                control("Duraklat", "pause.fill", strong: true) { study.control(.pause) }
            } else if timer?.status == .paused, timer?.pendingSegment == nil {
                control("Devam et", "play.fill", strong: true) { study.control(.resume) }
            }
            control("Bitir", "stop.fill", strong: false) { study.finish() }
        }
    }

    private func control(_ title: String, _ symbol: String, strong: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.headline).padding(.horizontal, 22).frame(minHeight: 56)
                .foregroundStyle(strong ? Theme.active : Theme.onActive)
                .background(strong ? Theme.onActive : Theme.onActive.opacity(0.18), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}


struct StudyBookPicker: View {
    let catalog: StudyCatalog
    @Binding var source: UUID?
    @Binding var topic: UUID?

    var body: some View {
        Picker("Kitap", selection: $source) {
            Text("Atanmamış").tag(UUID?.none)
            ForEach(catalog.sources, id: \.id) { Text(TUSBooks.name($0)).tag(Optional($0.id)) }
        }
        .pickerStyle(.menu)
        .onChange(of: source) { _, next in
            if let t = topic, !catalog.topics.contains(where: { $0.id == t && $0.sourceID == next }) { topic = nil }
        }
        if let source {
            let rows = catalog.outline(sourceID: source)
            if !rows.isEmpty {
                Picker("Konu", selection: $topic) {
                    Text("Seçilmedi").tag(UUID?.none)
                    ForEach(rows, id: \.topic.id) { row in
                        Text(String(repeating: "   ", count: row.depth) + row.topic.title).tag(Optional(row.topic.id))
                    }
                }
                .pickerStyle(.menu)
            }
        }
    }
}



struct StudyFinishSheet: View {
    @Bindable var study: StudyPilotScreenModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft = StudyFinishDraft(session: UUID())
    @State private var loaded = false
    @State private var problem: String?
    @State private var done: String?
    @State private var askFill: TUSFillAsk?
    @State private var askDiscard = false
    @State private var pendingMinutes = 0
    @State private var chooseDay = false
    @State private var dayChoice = Date()

    @State private var operation = UUID()
    @State private var assignOperation = UUID()

    private var catalog: StudyCatalog? { study.workspace?.journal.catalog }

    var body: some View {
        NavigationStack {
            Form { Group {
                if let done { saved(done) } else if let timer = study.openTimer, timer.status == .finished { form(timer) } else {
                    Text("Kaydedilecek oturum yok.").foregroundStyle(Theme.muted)
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Çalışmayı kaydet").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(done == nil ? "Sonra" : "Kapat") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if done == nil, let timer = study.openTimer, timer.pendingSegment == nil {
                        Button("Kaydet") { save(timer) }.fontWeight(.semibold)
                    }
                }
            }
            .onAppear(perform: load)
            .onChange(of: draft.source) { _, next in
                guard loaded, let next, let day = try? LocalDay(planningDayContaining: Date(), in: .current) else { return }

                draft.phase = study.workspace?.fillingPhase(for: RecordID(next), on: day) ?? .bookFilling
            }
            .onChange(of: draft) { _, next in
                if loaded, done == nil { UserDefaults.standard.set(next.text, forKey: StudyFinishDraft.key) }
            }
            .confirmationDialog("Oturum kaydedilmeden kapansın mı?", isPresented: $askDiscard, titleVisibility: .visible) {
                Button("Kaydetmeden kapat", role: .destructive) { study.discardSession(); dismiss() }
            } message: { Text("Süresi hiçbir yere yazılmaz.") }
        }
    }



    @ViewBuilder private func form(_ timer: StudyTimer) -> some View {
        Section {
            Text(StudyClockText.clock((try? timer.snapshot(at: timer.lastTransitionAt))?.totalSeconds))
                .font(.system(.largeTitle, design: .rounded).weight(.semibold)).monospacedDigit()
                .frame(maxWidth: .infinity)
            if let problem { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning) }
        }
        if timer.pendingSegment != nil { pending } else {
            if let catalog {
                Section {
                    StudyBookPicker(catalog: catalog, source: $draft.source, topic: $draft.topic)
                    if draft.source != nil {
                        Picker("Ne yaptın", selection: $draft.phase) {
                            ForEach(PilotStudyPhase.allCases, id: \.self) { Text(StudyPhaseText.name($0)).tag(Optional($0)) }
                        }
                        .pickerStyle(.menu)
                    }
                } footer: {
                    Text(draft.source == nil ? "Kitap seçmeden de kaydedebilirsin; süre günün toplamına yazılır, kitabı sonra seçersin." : "")
                }
            }
            if let plan = plan(timer) { Section { Text(planLine(plan)).foregroundStyle(Theme.muted) } }
            if draft.source != nil { details }
            Section {
                TextField("Not", text: $draft.note, axis: .vertical)
                Toggle("Kayıt gününü ben seçeyim", isOn: $chooseDay)
                if chooseDay { DatePicker("Gün", selection: $dayChoice, displayedComponents: .date) }
            } footer: {
                if chooseDay { Text("Sürenin tamamı seçtiğin güne yazılır.") }
                else if crossesNight(timer) { Text("Çalışma 05.00'i geçti; süre geçtiği günlere bölünür.") }
            }
            Section { Button("Kaydetmeden kapat", role: .destructive) { askDiscard = true } }
        }
    }

    private func crossesNight(_ timer: StudyTimer) -> Bool {
        ((try? StudyDayShare.shares(timer.closedIntervals, in: .current)) ?? [:]).count > 1
    }

    private var details: some View {
        Section("Ayrıntı") {
            pair("Sayfa", ("İlk", $draft.firstPage), ("Son", $draft.lastPage))
            HStack {
                Text("Soru"); Spacer(minLength: 8)
                small("Doğru", $draft.correct); small("Yanlış", $draft.incorrect); small("Boş", $draft.blank)
            }

            if [draft.correct, draft.incorrect, draft.blank].contains(where: { !$0.isEmpty }) {
                Toggle("Deneme sınavı", isOn: $draft.isExam)
            }
            Picker("Nasıldı?", selection: $draft.recall) {
                Text("Seçilmedi").tag(0)
                ForEach(1...5, id: \.self) { Text(RecallWords.short($0)).tag($0) }
            }
            .pickerStyle(.menu)
        }
    }

    private func pair(_ title: String, _ a: (String, Binding<String>), _ b: (String, Binding<String>)) -> some View {
        HStack { Text(title); Spacer(minLength: 8); small(a.0, a.1); Text("–"); small(b.0, b.1) }
    }

    private func small(_ title: String, _ text: Binding<String>) -> some View {
        TextField(title, text: text).keyboardType(.numberPad).multilineTextAlignment(.center)
            .frame(width: 64, height: 40)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityLabel(title)
    }

    private var pending: some View {
        Section {
            DurationField(title: "Ölçülemeyen süre", minutes: $pendingMinutes, range: 0...720, step: 1, startsOpen: true)
            Button("Bu süreyi ekle") { study.control(.confirmSeconds(Double(pendingMinutes) * 60)) }
            Button("Yalnız ölçülen süreyi tut") { study.control(.confirmSeconds(0)) }
        } footer: {
            Text("Cihaz yeniden başladığı için arada geçen süre ölçülemedi. Ne kadar çalıştığını sen söyle.")
        }
    }

    @ViewBuilder private func saved(_ text: String) -> some View {
        Section {
            Label("Kaydedildi", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Theme.completed)
            Text(text).foregroundStyle(Theme.text)
        }
        if let ask = askFill {
            Section {
                Text(ask.title + " için girilen video süresi doldu.")
                Button("Dolduruldu olarak işaretle") {
                    markFilled(ask)
                }
            } footer: { Text("Bitirmediysen dokunma; kalan süreyi kitap sayfasından yazabilirsin.") }
        }
    }



    private func plan(_ timer: StudyTimer) -> TUSPlannedStudy? {
        guard let p = TUSPlannedStudy.read(UserDefaults.standard.string(forKey: TUSPlannedStudy.key) ?? ""),
              p.session == timer.sessionID.rawValue, draft.source == p.source else { return nil }
        return p
    }

    private func planLine(_ p: TUSPlannedStudy) -> String {
        let span = p.first.flatMap { f in p.last.map { "\(f)–\($0)" } }
        if p.isReview { return "Plandaki tekrar" + (span.map { ": " + $0 } ?? "") + ". Tamamlanması için nasıl olduğunu seç." }
        if let w = p.work, w.hasPrefix("soru:") { return "Plandaki soru: " + w.dropFirst(5) }
        if p.work == "video" { return "Plandaki video" }
        return "Plandaki yeni sayfalar" + (span.map { ": " + $0 } ?? "")
    }

    private func load() {
        guard !loaded, let timer = study.openTimer, let journal = study.workspace?.journal else { return }
        if let kept = study.draft(of: timer) {
            draft = kept
        } else {
            var fresh = StudyFinishDraft(session: timer.sessionID.rawValue)
            if let binding = journal.timerBinding(timer.sessionID.rawValue), !UnassignedStudy.isUnassigned(binding.source) {
                fresh.source = binding.source
                fresh.topic = binding.topic
                fresh.phase = binding.phase
            }
            draft = fresh
            if let p = plan(timer) {
                draft.firstPage = p.first.map(String.init) ?? ""
                if p.isReview { draft.lastPage = p.last.map(String.init) ?? "" }
            }
        }
        dayChoice = StudyPilotView.planningNoon(timer.startedAt)
        pendingMinutes = 0
        loaded = true
    }

    private func number(_ text: String) -> Int? { Int(text.trimmingCharacters(in: .whitespaces)) }

    private func save(_ timer: StudyTimer) {
        guard let workspace = study.workspace else { return }
        let fromPlan = plan(timer)
        if fromPlan?.isReview == true, draft.recall == 0 { problem = "Bu bir tekrar: nasıl olduğunu seç."; return }
        var pages: PageSpan?
        if let source = draft.source {
            let count = workspace.journal.catalog.sources.first { $0.id == source }?.pageCount
            switch StudyPageEditPreview.candidate(first: draft.firstPage, last: draft.lastPage, pageCount: count) {
            case .cleared: pages = nil
            case .span(let span): pages = span
            case .invalid: problem = "Sayfa aralığını kontrol et: ilk ve son sayfa birlikte, ilk son'dan büyük olmadan."; return
            case .outsideSource(let n): problem = "Bu kitap \(n) sayfa."; return
            }
        }
        var questions: QuestionResult?
        if draft.source != nil {
            let texts = [draft.correct, draft.incorrect, draft.blank]
            let filled = texts.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            if !filled.isEmpty {
                guard filled.allSatisfy({ number($0) != nil }),
                      let q = try? QuestionResult(correct: number(draft.correct) ?? 0, incorrect: number(draft.incorrect) ?? 0,
                                                  blank: number(draft.blank) ?? 0) else {
                    problem = "Doğru, yanlış ve boş sayılarını kontrol et."; return
                }
                questions = q
            }
        }
        var final = draft
        if final.isExam, questions != nil { final.note = MockExams.markedNote(final.note) }
        final.day = chooseDay ? (try? LocalDay(containing: dayChoice, in: .current)).map { PilotStudyDay($0) } : nil
        let recall = RecallRating(rawValue: draft.recall)
        let link: StudyPlanLink? = fromPlan.map { StudyPlanLink(review: $0.reviewID) }
        var outcome = StudyReviewOutcome()
        var records: [StudyWorkRecord] = []
        let wrong = study.clockEdit { ws in
            let result = try ws.saveFinished(final, pages: pages, questions: questions, recall: recall, plan: link,
                                             automaticReviews: TUSReview.automatic, in: .current,
                                             operation: operation, assignOperation: assignOperation,
                                             planReview: { TUSReview.next(for: $0, notebook: $1, from: $2) })
            records = result.records
            outcome = result.reviews
        }
        if let wrong { problem = wrong; return }
        UserDefaults.standard.removeObject(forKey: StudyFinishDraft.key)
        if fromPlan != nil { UserDefaults.standard.removeObject(forKey: TUSPlannedStudy.key) }
        problem = nil
        askFill = fillAsk(records)
        done = summary(records, outcome, planned: fromPlan)
        if askFill == nil, outcome == StudyReviewOutcome(), fromPlan == nil { dismiss() }
    }

    private func summary(_ records: [StudyWorkRecord], _ outcome: StudyReviewOutcome, planned: TUSPlannedStudy?) -> String {
        var parts: [String] = []
        if records.count > 1 { parts.append("Süre \(records.count) güne bölündü.") }
        if outcome.completed { parts.append("Tekrar tamamlandı.") }
        else if planned?.isReview == true { parts.append("Sayfalar aynı olmadığı için plandaki tekrar açık kaldı.") }
        if outcome.keptOpen { parts.append("Bu sayfaların tekrarı açık kaldı; Tekrarlar'dan tamamlayabilirsin.") }
        if let due = try? outcome.next?.due.value() {
            parts.append("Sonraki tekrar: " + StudyTurkish.shortDate(due, today: try? LocalDay(planningDayContaining: Date(), in: .current)) + ".")
        }
        return parts.isEmpty ? "Süre günün toplamına yazıldı." : parts.joined(separator: " ")
    }



    private func fillAsk(_ records: [StudyWorkRecord]) -> TUSFillAsk? {
        guard let first = records.first, (first.secondsByPhase[.video] ?? 0) > 0, let source = draft.source, let ws = study.workspace,
              let day = try? LocalDay(planningDayContaining: Date(), in: .current),
              let book = (try? ws.fillProgress(on: day))?.book(RecordID(source)) else { return nil }
        if let topic = draft.topic {
            guard let id = StudyDayPlan.chapterOf(topic, in: ws.journal.catalog),
                  let chapter = book.chapters.first(where: { $0.id.rawValue == id }), chapter.looksFinished else { return nil }
            return TUSFillAsk(source: source, chapter: id, title: chapter.title)
        }
        guard book.kind == .subject, book.looksFinished else { return nil }
        return TUSFillAsk(source: source, chapter: nil, title: ws.journal.sourceTitle(source) ?? "Kitap")
    }

    private func markFilled(_ ask: TUSFillAsk) {
        guard let day = try? LocalDay(planningDayContaining: Date(), in: .current) else { return }
        problem = study.clockEdit { ws in
            if let chapter = ask.chapter { try ws.setChapterFilled(true, chapter: chapter, beforeApp: false, on: day) }
            else { try ws.setBookFilled(true, source: ask.source, beforeApp: false, on: day) }
        }
        if problem == nil { askFill = nil; done = "Dolduruldu olarak işaretlendi." }
    }
}

enum StudyPhaseText {
    static func name(_ phase: PilotStudyPhase) -> String {
        switch phase {
        case .bookFilling: return "Yeni sayfa"
        case .video: return "Video / Doldurma"
        case .firstLearning: return "İlk öğrenme"
        case .activeRecall: return "Aktif hatırlama"
        case .questions: return "Soru çözme"
        case .errorAnalysis: return "Yanlış analizi"
        case .review: return "Tekrar"
        }
    }
}


struct StudyAssignSheet: View {
    let catalog: StudyCatalog

    var start: (source: UUID, topic: UUID?)? = nil

    let save: (_ source: UUID, _ topic: UUID?) -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var source: UUID?
    @State private var topic: UUID?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    StudyBookPicker(catalog: catalog, source: $source, topic: $topic)
                } footer: { Text(problem ?? "Süre değişmez ve ikinci kez sayılmaz.") }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Kitap ata").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        guard let source else { return }
                        problem = save(source, topic)
                        if problem == nil { dismiss() }
                    }
                    .disabled(source == nil)
                }
            }
        }

        .environment(\.font, nil).tint(Theme.accent).foregroundStyle(Theme.text)
        .presentationDetents([.medium, .large])
        .onAppear { if source == nil, let start { source = start.source; topic = start.topic } }
    }
}
