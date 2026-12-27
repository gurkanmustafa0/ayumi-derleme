import Foundation
import SwiftUI
import Charts
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif


enum TUSGoal {
    static let key = "tus.dailyGoalMinutes"
    static let choices = Array(stride(from: 60, through: 720, by: 30))


    static var minutes: Int { UserDefaults.standard.integer(forKey: key) }







    static func today(planned: Int?) -> Int? {
        shownToday(planned: planned).sizingMinutes
    }


    static let notSetText = "Bugün için süre belirlenmedi — sabah planında süre seç."




    static func shownToday(planned: Int?) -> DailyStudyGoal {
        DailyStudyGoal.resolve(planned: planned)
    }
}




struct PlannedStudyKey: EnvironmentKey { static let defaultValue: Int? = nil }

struct UnplacedStudyKey: EnvironmentKey { static let defaultValue = 0 }

struct StudyGoalsKey: EnvironmentKey { static let defaultValue: [String: Int] = [:] }
extension EnvironmentValues {
    var plannedStudyMinutes: Int? {
        get { self[PlannedStudyKey.self] }
        set { self[PlannedStudyKey.self] = newValue }
    }
    var unplacedStudyMinutes: Int {
        get { self[UnplacedStudyKey.self] }
        set { self[UnplacedStudyKey.self] = newValue }
    }
    var studyGoalsByDay: [String: Int] {
        get { self[StudyGoalsKey.self] }
        set { self[StudyGoalsKey.self] = newValue }
    }
}


enum TUSCourses {
    static let basic: [String] = ["Anatomi", "Fizyoloji", "Histoloji ve Embriyoloji", "Biyokimya",
                        "Mikrobiyoloji", "Patoloji", "Farmakoloji"]
    static let clinical: [String] = ["Dahiliye", "Pediatri", "Genel Cerrahi", "Kadın Hastalıkları ve Doğum", "Küçük Stajlar"]
    static let kinds: [String] = ["Ders notu", "Soru bankası", "Ders kitabı", "Video", "Deneme"]

    static func group(of course: String) -> StudyCourseGroup {
        basic.contains(course) ? .basic : .clinical
    }
}


struct StudyProgressCard: View {
    let workspace: PilotStudyWorkspace
    @AppStorage(TUSGoal.key) private var goal = 0
    @AppStorage(TUSExam.key) private var examStored = TUSExam.defaultDay
    @AppStorage(TUSExam.exactKey) private var examExact = false
    @State private var showExam = false
    @Environment(\.plannedStudyMinutes) private var planned
    @Environment(\.unplacedStudyMinutes) private var unplaced
    @Environment(\.studyGoalsByDay) private var dayGoals

    private func examText(_ today: LocalDay?) -> String {
        let left = today.flatMap { TUSExam.daysLeft(from: $0) } ?? 0
        let label = "Sınav: " + TUSExam.label
        guard left > 0 else { return label }
        let prefix = examExact ? "" : "~"
        return label + " · " + prefix + String(left) + " gün"
    }

    private struct Bar: Identifiable {
        let id: String
        let date: Date
        let hours: Double
        let isToday: Bool
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let today = try? LocalDay(planningDayContaining: context.date, in: .current)
            let reading = today.map { StudyTimeReading.read(from: workspace, on: $0) } ?? .unavailable



            let gate: StudyTimeToday = today.map { StudyTimeToday.read(from: workspace, on: $0) } ?? .unknown
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("TUS ilerleme", systemImage: "chart.bar.fill").font(.headline).foregroundStyle(Theme.accent)
                    Spacer()
                    Menu {
                        Picker("Genel hedef", selection: $goal) {
                            Text("Hedef yok").tag(0)
                            ForEach(TUSGoal.choices, id: \.self) { Text(Self.hours($0)).tag($0) }
                        }
                    } label: {
                        Label(goal > 0 ? "Genel hedef \(Self.hours(goal))" : "Genel hedef koy", systemImage: "target").font(.subheadline)
                    }
                }
                Button { showExam = true } label: {
                    Label(examText(today), systemImage: "flag.checkered").font(.subheadline)
                }
                .buttonStyle(.borderless)


                let shownGoal = TUSGoal.shownToday(planned: planned)
                let dayGoal = shownGoal.minutes ?? 0
                if reading.minutes != nil, let todayMinutes = gate.leastMinutes {
                    let shown: String = (gate.isLowerBound ? "en az " : "") + Self.hours(todayMinutes)
                    if dayGoal > 0 {
                        let share: Double? = gate.goalShare(goal: dayGoal)
                        HStack(alignment: .firstTextBaseline) {
                            Text(shown).font(.title.weight(.bold)).monospacedDigit()
                            Text("/ \(Self.hours(dayGoal)) bugün").foregroundStyle(Theme.muted)
                            Spacer()
                            if let share {
                                Text("%\(Int(share * 100))").font(.headline).monospacedDigit()
                            }
                        }
                        if let share {
                            ProgressView(value: share)
                                .tint(todayMinutes >= dayGoal ? Theme.completed : Theme.accent)
                        } else {
                            Text("Süresi girilmemiş bir kayıt var: bugünkü süre en az bu kadar, yüzde hesaplanmadı.")
                                .font(.caption).foregroundStyle(Theme.muted)
                        }
                        Text("Hedef bugünkü plandan.").font(.caption).foregroundStyle(Theme.muted)
                        if unplaced > 0 {
                            Label("Bugünkü planına \(Self.hours(unplaced)) ders sığmadı. Bugün ekranından planı güncelleyebilir ya da bir işi yarına alabilirsin.",
                                  systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(Theme.warning)
                        }
                    } else {
                        Text("Bugün \(shown)").font(.title2.weight(.semibold)).monospacedDigit()
                        if let line = shownGoal.noGoalText {
                            Text(line).font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                } else {
                    Text(MyappPilotApp.studyTimeText(reading)).font(.subheadline).foregroundStyle(Theme.muted)
                }
                if let today {


                    let marks = (0..<14).reversed().compactMap { back -> Bar? in
                        guard let d = try? today.adding(days: -back), let date = try? d.start(in: .current) else { return nil }
                        let minutes = back == 0 ? dayGoal : (dayGoals[d.description] ?? 0)
                        return minutes > 0 ? Bar(id: d.description, date: date, hours: Double(minutes) / 60, isToday: back == 0) : nil
                    }
                    let bars = (0..<14).reversed().compactMap { back -> Bar? in
                        guard let d = try? today.adding(days: -back), let date = try? d.start(in: .current) else { return nil }
                        let reading = StudyTimeReading.read(from: workspace, on: d)
                        guard let seconds = reading.seconds else { return nil }
                        return Bar(id: d.description, date: date, hours: seconds / 3600, isToday: back == 0)
                    }
                    Chart {
                        ForEach(bars) { bar in
                            BarMark(x: .value("Gün", bar.date, unit: .day), y: .value("Saat", bar.hours))
                                .foregroundStyle(bar.isToday ? Theme.accent : Theme.accent.opacity(0.45))
                                .cornerRadius(4)
                        }
                        ForEach(marks) { mark in
                            RectangleMark(x: .value("Gün", mark.date, unit: .day),
                                          y: .value("Hedef", mark.hours), height: .fixed(2))
                                .foregroundStyle(Theme.completed)
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day, count: 2)) { _ in
                            AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                        }
                    }
                    .frame(height: 170)
                    .accessibilityLabel("Son 14 günün kaydedilmiş TUS saatleri")
                    if bars.count < 14 {
                        Text("Boş gün: ölçülen süre yok veya süre doğrulanamadı; sıfır sayılmadı.")
                            .font(.caption).foregroundStyle(Theme.muted)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        }
        .environment(\.locale, Locale(identifier: "tr_TR"))
        .sheet(isPresented: $showExam) { TUSExamSettings(workspace: workspace) }
    }

    static func hours(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        switch (h, m) {
        case (0, _): return "\(m) dk"
        case (_, 0): return "\(h) sa"
        default: return "\(h) sa \(m) dk"
        }
    }
}








enum TUSExam {
    static let key = "tus.examDay"
    static let exactKey = "tus.examDayIsExact"
    static let defaultDay = "2028-08-01"

    static var stored: String { UserDefaults.standard.string(forKey: key) ?? defaultDay }
    static var isExact: Bool { UserDefaults.standard.bool(forKey: exactKey) }

    static func parse(_ text: String) -> LocalDay? {
        let p = text.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return try? LocalDay(year: p[0], month: p[1], day: p[2])
    }

    static var day: LocalDay? { parse(stored) ?? parse(defaultDay) }


    static var date: ReviewSchedule.ExamDate? {
        guard let day else { return nil }
        return isExact ? .exact(day) : .estimatedMonth(first: day)
    }

    static func daysLeft(from today: LocalDay) -> Int? { day.map { $0.days(since: today) } }


    static var label: String {
        guard let day else { return "Tarih yok" }
        let months: [String] = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos",
                      "Eylül", "Ekim", "Kasım", "Aralık"]
        let p = day.description.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return day.description }
        return isExact ? "\(p[2]) \(months[p[1] - 1]) \(p[0])" : "\(months[p[1] - 1]) \(p[0]) (tahmini)"
    }
}



enum TUSReview {
    static let autoKey = "tus.autoReview"
    static var automatic: Bool { UserDefaults.standard.object(forKey: autoKey) as? Bool ?? true }

    static let presetKey = "tus.reviewPreset"
    static var schedule: ReviewSchedule {
        let name = UserDefaults.standard.string(forKey: presetKey) ?? "Standart"
        let intervals = ReviewProgress.presets.first { $0.name == name }?.intervals ?? ReviewSchedule.standard.intervals
        var s = ReviewSchedule.standard
        s.intervals = intervals
        return s
    }




    static func next(for subject: PilotReviewSubject, notebook: PilotNotebookProjection,
                     from day: LocalDay, exam: ReviewSchedule.ExamDate? = TUSExam.date,
                     progress: ReviewProgress = .standard) -> PilotReviewApproval? {
        guard automatic, !notebook.scheduled.contains(where: { $0.subject == subject }) else { return nil }
        let history: [(day: LocalDay, recall: Int?)] = notebook.completed
            .filter { $0.approval.subject == subject }
            .compactMap { c in (try? c.evidence.day.value()).map { (day: $0, recall: c.evidence.recall) } }

        var limit: Int?
        switch exam {
        case .exact(let e)?: if e.days(since: day) <= schedule.finalStretch { limit = schedule.finalGap }
        case .estimatedMonth(let first)?: if first.days(since: day) <= schedule.finalStretch { limit = schedule.finalGap }
        case nil: break
        }
        let decision = progress.decision(after: history, onOrBefore: day, intervals: schedule.intervals,
                                         plannedLimit: limit)
        guard var gap = schedule.gap(completed: decision.step, from: day, examDate: exam) else { return nil }
        if let cap = decision.maxGap { gap = min(gap, cap) }
        guard let due = try? day.adding(days: gap) else { return nil }
        return PilotReviewApproval(id: UUID(), subject: subject, due: PilotStudyDay(due))
    }
}

extension TUSReview {
    struct QueueItem: Identifiable {
        let id: UUID
        let title: String
        let due: LocalDay


        var sortName: String = ""
        var firstPage: Int = 0
        var lastPage: Int = 0
    }


    static func pagesTitle(_ source: String, _ first: Int, _ last: Int) -> String {
        source + " · s. " + String(first) + "–" + String(last)
    }



    static func queue(_ workspace: PilotStudyWorkspace?, exam: LocalDay?) -> (items: [QueueItem], afterExam: Int)? {
        guard let workspace, let notebook = try? workspace.notebook() else { return nil }
        let catalog = workspace.journal.catalog
        let items: [QueueItem] = notebook.scheduled.compactMap { a in
            guard let due = try? a.due.value() else { return nil }
            let title: String
            var sortName = ""
            var firstPage = 0
            var lastPage = 0
            switch a.subject {
            case .topic(let id): title = catalog.topics.first { $0.id == id }?.title ?? "Konu"
            case .source(let id): title = catalog.sources.first { $0.id == id }?.title ?? "Kaynak"
            case .wrong: title = "Yanlış soru"
            case let .pages(id, first, last):
                let name = catalog.sources.first { $0.id == id }?.title ?? "Kaynak"
                title = pagesTitle(name, first, last)
                sortName = name
                firstPage = first
                lastPage = last
            }
            if sortName.isEmpty { sortName = title }
            return QueueItem(id: a.id, title: title, due: due, sortName: sortName, firstPage: firstPage, lastPage: lastPage)
        }.sorted { a, b in
            if a.due != b.due { return a.due < b.due }
            if a.sortName != b.sortName { return a.sortName < b.sortName }
            if a.firstPage != b.firstPage { return a.firstPage < b.firstPage }
            if a.lastPage != b.lastPage { return a.lastPage < b.lastPage }
            return a.title < b.title
        }
        let after = exam.map { e in items.filter { $0.due >= e }.count } ?? 0
        return (items, after)
    }
}



enum TUSAgenda {
    static let reviewMinutesKey = "tus.agenda.reviewMinutes"
    static let blockPagesKey = "tus.agenda.blockPages"
    static let blockMinutesKey = "tus.agenda.blockMinutes"
    static let reviewChoices: [Int] = [10, 15, 20, 30, 45]
    static let pageChoices: [Int] = [10, 15, 20, 30, 40, 50]
    static let blockMinuteChoices: [Int] = [30, 45, 60, 90, 120]


    static func setting(_ key: String, _ fallback: Int, _ allowed: [Int]) -> Int {
        let v = UserDefaults.standard.integer(forKey: key)
        return allowed.contains(v) ? v : fallback
    }

    struct Plan {
        let agenda: StudyAgenda

        let goalMinutes: Int?


        let studiedMinutes: Int?
        let bookTitle: String?

        let needsBookChoice: Bool
    }





    static func plan(_ workspace: PilotStudyWorkspace, on day: LocalDay, goalMinutes: Int?,
                     selectedSource: UUID? = nil) -> Plan? {
        guard let projection = try? workspace.journal.projection(),
              let notebook = try? workspace.notebook(),
              let queue = try? notebook.queue(on: day) else { return nil }
        let reading = StudyTimeReading.read(from: workspace, on: day)
        guard reading != .unavailable else { return nil }


        let studied: Int? = StudyTimeToday.read(from: workspace, on: day).exactMinutes
        let paged = projection.records.filter { $0.pages != nil && $0.day <= day }
        let sources = workspace.journal.catalog.sources
        var chosen: UUID?
        var needsChoice = false
        switch StudyAgenda.book(records: paged, on: day, selected: selectedSource.map { RecordID($0) },
                                known: Set(sources.map { RecordID($0.id) })) {
        case .book(let id): chosen = id.rawValue
        case .ambiguous: needsChoice = true
        case .none: break
        }
        let source = chosen.flatMap { id in sources.first { $0.id == id } }
        let next = source.flatMap { s in
            StudyAgenda.nextBlock(after: projection.records.filter { $0.day <= day }, source: RecordID(s.id),
                                  pageCount: s.pageCount, size: setting(blockPagesKey, 20, pageChoices))
        }


        let capacity: Int = StudyDayPlan.todayCapacity(dayMinutes: goalMinutes, studied: studied) ?? Int.max / 4
        let agenda = StudyAgenda.make(queue: queue, on: day, nextBlock: next, capacityMinutes: capacity,
                                      reviewMinutes: setting(reviewMinutesKey, 20, reviewChoices),
                                      newBlockMinutes: setting(blockMinutesKey, 60, blockMinuteChoices))
        return Plan(agenda: agenda, goalMinutes: goalMinutes, studiedMinutes: studied, bookTitle: source?.title,
                    needsBookChoice: needsChoice)
    }

    static func title(_ item: StudyAgenda.Item, _ workspace: PilotStudyWorkspace, book: String?) -> String {
        let catalog = workspace.journal.catalog
        if case let .newBlock(span) = item.kind {
            return TUSReview.pagesTitle(book ?? "Kitap", span.first, span.last)
        }
        guard let entry = item.entry else { return "Tekrar" }
        switch entry.subject {
        case .topic(let id): return catalog.topics.first { $0.id == id.rawValue }?.title ?? "Konu"
        case .source(let id): return catalog.sources.first { $0.id == id.rawValue }?.title ?? "Kaynak"
        case .wrongQuestion: return "Yanlış soru"
        case let .pages(id, span):
            return TUSReview.pagesTitle(catalog.sources.first { $0.id == id.rawValue }?.title ?? "Kaynak", span.first, span.last)
        }
    }

    static func label(_ kind: StudyAgenda.Kind) -> String {
        switch kind {
        case .overdue(let days): return "Gecikmiş tekrar · " + String(days) + " gün"
        case .dueToday: return "Bugünkü tekrar"
        case .newBlock: return "Sıradaki yeni bölüm"
        }
    }

    static func summary(_ plan: Plan) -> String {
        let a = plan.agenda
        guard let goal = plan.goalMinutes else {
            return TUSGoal.notSetText + " Sıra süre sınırı olmadan gösteriliyor."
        }
        if goal <= 0 {
            return "Bugünün planında TUS süresi yok; tekrarlar silinmez, sonraki günlere kalır."
        }
        guard let studied = plan.studiedMinutes else {
            return "Bugünkü kayıtların bazısının süresi yok; hedefe kalan hesaplanmadı, sıra süre sınırı olmadan gösteriliyor."
        }
        let left = max(0, goal - studied)
        if a.later.isEmpty { return "Hedefe kalan " + String(left) + " dk; hepsi sığıyor." }
        return "Hedefe kalan " + String(left) + " dk; sıradakilerin hepsi için ~" + String(a.neededMinutes) +
            " dk gerekir. Sığmayan " + String(a.later.count) + " iş kendiliğinden yarına taşınmaz; tarihlerini sen değiştirirsen değişir."
    }
}


struct TUSExamSettings: View {

    var workspace: PilotStudyWorkspace? = nil
    @AppStorage(TUSExam.key) private var stored = TUSExam.defaultDay
    @AppStorage(TUSExam.exactKey) private var exact = false
    @AppStorage(TUSReview.autoKey) private var automatic = true
    @AppStorage(TUSReview.presetKey) private var preset = "Standart"
    @AppStorage(TUSAgenda.reviewMinutesKey) private var reviewMinutes = 20
    @AppStorage(TUSAgenda.blockPagesKey) private var blockPages = 20
    @AppStorage(TUSAgenda.blockMinutesKey) private var blockMinutes = 60
    @Environment(\.dismiss) private var dismiss

    private var date: Binding<Date> {
        Binding(get: {
            (TUSExam.parse(stored) ?? TUSExam.parse(TUSExam.defaultDay)).flatMap { try? $0.start(in: .current) } ?? Date()
        }, set: { new in
            if let d = try? LocalDay(containing: new, in: .current) { stored = d.description }
        })
    }

    private static func presetLabel(_ name: String, _ intervals: [Int]) -> String {
        name + " · " + intervals.map(String.init).joined(separator: "-") + " gün"
    }

    @ViewBuilder
    private var reviewQueue: some View {
        if workspace != nil {
            Section {
                if let queue = TUSReview.queue(workspace, exam: TUSExam.isExact ? TUSExam.parse(stored) : nil) {
                    reviewQueueRows(queue)
                } else {
                    Label("Tekrarlar doğrulanamadı.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Theme.warning)
                }
            } header: { Text("Açık tekrarlar") }
        }
    }

    @ViewBuilder
    private func reviewQueueRows(_ queue: (items: [TUSReview.QueueItem], afterExam: Int)) -> some View {
                if queue.items.isEmpty {
                    Text("Açık tekrar yok.").foregroundStyle(Theme.muted)
                }
                ForEach(queue.items.prefix(8)) { item in
                    LabeledContent(item.title, value: StudyTurkish.date(item.due))
                }
                if queue.items.count > 8 {
                    NavigationLink {
                        List(queue.items) { item in
                            LabeledContent(item.title, value: StudyTurkish.date(item.due))
                        }
                        .navigationTitle("Bütün tekrarlar")
                    } label: {
                        Text("Bütün \(queue.items.count) tekrarı gör")
                    }
                }
                if queue.afterExam > 0 {
                    Label("\(queue.afterExam) tekrar sınav gününe ya da sonrasına düşüyor. Onlar kendiliğinden değişmez; tamamlayınca sıradaki sınavdan önceye planlanır.",
                          systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(Theme.warning)
                }
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    DatePicker("Sınav günü", selection: date, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                    Toggle("Bu kesin tarih (ÖSYM açıkladı)", isOn: $exact)
                } footer: {
                    Text("Kesin gün açıklanana kadar ayın 1'i kullanılır; tekrarlar geç değil erken biter. Tarihi değiştirmek açık tekrarları değiştirmez, sonrakiler yeni tarihe göre planlanır.")
                }
                reviewQueue
                Section {
                    Picker("Sayfası belli olmayan tekrar", selection: $reviewMinutes) {
                        ForEach(TUSAgenda.reviewChoices, id: \.self) { Text(String($0) + " dk").tag($0) }
                    }
                    Picker("Yeni bölüm", selection: $blockPages) {
                        ForEach(TUSAgenda.pageChoices, id: \.self) { Text(String($0) + " sayfa").tag($0) }
                    }
                    Picker("Yeni bölümün süresi", selection: $blockMinutes) {
                        ForEach(TUSAgenda.blockMinuteChoices, id: \.self) { Text(String($0) + " dk").tag($0) }
                    }
                } header: { Text("Bugünün sırası") } footer: {
                    Text("Sıra: önce gecikmiş ve bugünkü tekrarlar, sonra ana kitabın yeni sayfaları, en son yanlış soruların. Hedefe sığmayan tekrarlar silinmez, sonraki günlere kalır. Süreler tahmindir. Sayfaları belli bir tekrar sayfa başına yaklaşık 2,5 dakika sayılır (10–30 dakika).")
                }
                Section {
                    Toggle("Tekrarları otomatik planla", isOn: $automatic)
                    Picker("Aralıklar", selection: $preset) {
                        ForEach(ReviewProgress.presets) { p in
                            Text(Self.presetLabel(p.name, p.intervals)).tag(p.name)
                        }
                    }
                } footer: {
                    Text("Açıkken, bir konuyu kaydettiğinde ya da tekrarı bitirdiğinde sıradaki tekrar, çalıştığın günden sayılarak eklenir. İyi hatırladıkça (“İyi”, “Çok iyi”) aralık bir sonrakine uzar; “Orta” ya da seçilmemiş tekrarda aynı kalır; “Zayıf” ve “Hiç” hatırlamada ilk aralığa döner. Sınava son 60 günde en fazla 14 gün arayla. Bu aralıklar kanıtlanmış en iyi değer değil, başlangıç varsayımıdır; değiştirmek yalnız bundan sonraki tekrarları etkiler.")
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("TUS sınavı")
            .environment(\.locale, Locale(identifier: "tr_TR"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
        }
    }
}


struct TUSAgendaCard: View {
    let workspace: PilotStudyWorkspace
    var selectedSource: UUID? = nil
    @Environment(\.plannedStudyMinutes) private var planned

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 10) {
                Label("Bugünün TUS sırası", systemImage: "list.number").font(.headline)
                if let day = try? LocalDay(planningDayContaining: context.date, in: .current),
                   let plan = TUSAgenda.plan(workspace, on: day, goalMinutes: TUSGoal.today(planned: planned),
                                             selectedSource: selectedSource) {
                    rows(plan)
                } else {
                    Label("Kayıtlar doğrulanamadı.", systemImage: "exclamationmark.triangle")
                        .font(.subheadline).foregroundStyle(Theme.warning)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
        }
    }

    @ViewBuilder
    private func rows(_ plan: TUSAgenda.Plan) -> some View {
        let fits = Array(plan.agenda.fits.enumerated())
        let later = Array(plan.agenda.later.enumerated())
        if fits.isEmpty && later.isEmpty {
            Text("Bugün tekrar yok. Sayfa aralığıyla bir çalışma kaydedince sıradaki bölüm burada görünür.")
                .font(.subheadline).foregroundStyle(Theme.muted)
        }
        ForEach(fits, id: \.offset) { pair in
            row(pair.element, number: pair.offset + 1, plan: plan, dim: false)
        }
        if !later.isEmpty {
            Text("Bugüne sığmayanlar").font(.subheadline.weight(.semibold)).padding(.top, 4)
            ForEach(later.prefix(5), id: \.offset) { pair in
                row(pair.element, number: fits.count + pair.offset + 1, plan: plan, dim: true)
            }
            if later.count > 5 {
                DisclosureGroup("Diğer " + String(later.count - 5) + " işi göster") {
                    ForEach(later.dropFirst(5), id: \.offset) { pair in
                        row(pair.element, number: fits.count + pair.offset + 1, plan: plan, dim: true)
                    }
                }
                .font(.caption)
            }
        }
        if plan.needsBookChoice {
            Label("Son çalışma gününde birden fazla kitap var; yeni bölüm için yukarıdan kitap seç.", systemImage: "books.vertical")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        Text(TUSAgenda.summary(plan)).font(.caption).foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ item: StudyAgenda.Item, number: Int, plan: TUSAgenda.Plan, dim: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(String(number) + ".").font(.subheadline.monospacedDigit()).foregroundStyle(Theme.muted)
            VStack(alignment: .leading, spacing: 2) {
                Text(TUSAgenda.title(item, workspace, book: plan.bookTitle)).font(.subheadline.weight(.medium))
                Text(TUSAgenda.label(item.kind) + " · ~" + String(item.minutes) + " dk")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .opacity(dim ? 0.55 : 1)
        .accessibilityElement(children: .combine)
    }
}



struct TUSBooksCard: View {
    let workspace: PilotStudyWorkspace

    private struct Row: Identifiable {
        let id: UUID
        let title: String
        let estimate: StudyFinishEstimate
    }

    private func rows(_ day: LocalDay) -> [Row]? {
        guard let projection = try? workspace.journal.projection() else { return nil }
        return workspace.journal.catalog.sources.compactMap { s -> Row? in
            guard let count = s.pageCount,
                  let e = StudyFinishEstimate.make(records: projection.records, source: RecordID(s.id),
                                                   pageCount: count, today: day),
                  e.pagesRead > 0 else { return nil }
            return Row(id: s.id, title: s.title, estimate: e)
        }
        .sorted { $0.title < $1.title }
    }

    static func detail(_ e: StudyFinishEstimate, today: LocalDay) -> String {
        if e.isDone { return "Bitti" }
        let left: String = "Kalan " + String(e.pagesLeft) + " sayfa"
        guard let pace = e.pagesPerDay else {
            return left + " · son 14 günde sayfa kaydı yok, tahmin yok"
        }

        let paceText: String
        if pace >= 1 {
            paceText = "günde ~" + String(format: "%.0f", pace.rounded()) + " sayfa"
        } else {
            paceText = "son 14 günde " + String(Int((pace * 14).rounded())) + " sayfa"
        }
        guard let finish = e.finishDay else {
            return left + " · " + paceText + " · bu hızla bitiş tahmini yapılamıyor"
        }
        var text: String = left + " · " + paceText + " · tahmini bitiş " + StudyTurkish.date(finish)
        if let exam = TUSExam.day {
            let margin = exam.days(since: finish)
            if margin > 0 {
                text += " (sınavdan " + String(margin) + " gün önce)"
            } else if margin == 0 {
                text += " (sınav günü)"
            } else {
                text += " (sınavdan " + String(-margin) + " gün sonra)"
            }
        }
        return text
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            if let day = try? LocalDay(planningDayContaining: context.date, in: .current), let rows = rows(day), !rows.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Kitaplar", systemImage: "book").font(.headline)
                    ForEach(rows) { row in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(row.title).font(.subheadline.weight(.medium))
                                Spacer()
                                Text("%" + String(row.estimate.percent)).font(.subheadline.monospacedDigit())
                            }
                            ProgressView(value: Double(row.estimate.percent), total: 100)
                            Text(Self.detail(row.estimate, today: day))
                                .font(.caption).foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Text("Tahmin, son 14 günde ilk kez okunan sayfalara göre; tekrar okumalar iki kez sayılmaz.")
                        .font(.caption2).foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
            }
        }
    }
}

