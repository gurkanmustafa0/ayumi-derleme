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






struct GoalsBookChoice: Identifiable, Equatable {

    let id: UUID
    let title: String

    let percent: Int?

    var fillPercent: Int? = nil

    var fills: Bool = true
}


struct GoalsContext {

    var stage: StudyTUSStage?

    var books: [GoalsBookChoice]?

    var data: @MainActor (_ from: LocalDay, _ through: LocalDay) -> PeriodData
}

enum GoalsFormat {
    static let monthNames = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos",
                             "Eylül", "Ekim", "Kasım", "Aralık"]


    static func shortDay(_ stored: String) -> String {
        let p = stored.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]) else { return stored }
        return "\(p[2]) \(monthNames[p[1] - 1].prefix(3))"
    }


    static func span(_ period: CoachPilotState.Period) -> String {
        guard let end = try? period.endDay() else { return shortDay(period.start) }
        return shortDay(period.start) + " – " + shortDay(end.description)
    }


    @MainActor
    static func results(_ period: CoachPilotState.Period, today: LocalDay,
                        context: GoalsContext) -> CoachPilotState.PeriodResults {
        guard let start = try? period.startDay(), let end = try? period.endDay() else { return .init() }
        let through = min(today, end)
        return CoachPilotState.PeriodResults.make(period, through: through, data: context.data(start, through),
                                                  final: period.isOver(on: today))
    }

    static func name(_ measure: CoachPilotState.GoalMeasure?) -> String {
        switch measure {
        case nil: return "Yazıyla"
        case .tusHours?: return "TUS (saat)"
        case .workouts?: return "Spor (antrenman)"
        case .drumsHours?: return "Bateri (saat)"
        case .weightKg?: return "Kilo (kg)"
        case .fatPercent?: return "Yağ (%)"
        case .fatKg?: return "Yağ (kg)"
        case .tusBookPercent?: return "TUS kitabı (%)"
        case .tusBookFillPercent?: return "TUS kitabı doldurma (%)"
        }
    }
}





@MainActor
struct GoalsCard: View {
    @Bindable var model: TodayScreenModel
    let context: GoalsContext
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Hedefler", systemImage: "target").font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Theme.muted)
                }
                GoalsCardLines(model: model, context: context)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Hedefler ekranını açar")
        .sheet(isPresented: $open) { GoalsScreen(model: model, context: context) }
    }
}

@MainActor
private struct GoalsCardLines: View {
    @Bindable var model: TodayScreenModel
    let context: GoalsContext

    var body: some View {
        let book = model.goalBook
        VStack(alignment: .leading, spacing: 8) {
            if let period = book.period, let today = model.day {
                periodLines(period, today: today)
            } else {
                Text("Bir dönem başlat (başını ve sonunu sen seçersin); birkaç hedef koy.").foregroundStyle(Theme.muted)
            }
            if let first = book.longTerm.first {
                let left = model.day.flatMap { day in first.dueDay.map { GoalText.daysLeft($0, today: day) } ?? GoalText.timeLeft(first.month, today: day) }
                Label(GoalText.longTerm(first) + (left.map { " · \($0)" } ?? ""), systemImage: "flag.checkered")
                    .font(.subheadline)
            }
            if let stage = context.stage {
                Label(stage.line + (stage.mainLine.map { " · \($0)" } ?? ""), systemImage: "books.vertical")
                    .font(.subheadline)
            }
        }
    }

    @ViewBuilder private func periodLines(_ period: CoachPilotState.Period, today: LocalDay) -> some View {
        let number = period.dayNumber(on: today) ?? 1
        if period.isOver(on: today) {
            Label("Dönem bitti; sonuçlar hazır", systemImage: "flag.2.crossed")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.warning)
        } else {
            HStack {
                Text("Dönem: gün \(number)/\(period.length) · \(GoalsFormat.span(period))").font(.subheadline.weight(.semibold))
                Spacer()
            }
            ProgressView(value: Double(min(max(number, 0), period.length)),
                         total: Double(period.length))
                .tint(Theme.accent)
        }
        let results = GoalsFormat.results(period, today: today, context: context)
        ForEach(period.goals.prefix(3)) { goal in
            HStack {
                Text(goal.title).lineLimit(1)
                Spacer()
                Text(GoalText.progress(goal, results.result(for: goal.id)) ?? "")
                    .monospacedDigit().foregroundStyle(Theme.muted)
            }
            .font(.subheadline)
        }
    }
}



@MainActor
struct GoalsScreen: View {
    @Bindable var model: TodayScreenModel
    let context: GoalsContext
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var editLongTerm = false
    @State private var editPeriod = false

    var body: some View {
        NavigationStack {
            List { Group {
                if let message = model.message {
                    Section { Text(message).foregroundStyle(Theme.warning) }
                }
                longTermSection
                if let stage = context.stage { TUSStageSection(stage: stage) }
                periodSections
                pastSection
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Hedefler")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Tamam") { dismiss() } }
            }
            .sheet(isPresented: $editLongTerm) { LongTermEditor(model: model, books: context.books ?? []) }
            .sheet(isPresented: $editPeriod) { PeriodGoalsEditor(model: model, books: context.books ?? []) }
            .onAppear { model.message = nil }
        }
    }

    private var longTermSection: some View {
        Section {
            let goals = model.goalBook.longTerm
            if goals.isEmpty {
                Text("Henüz yok. Örn. TUS — Ağustos 2028.").foregroundStyle(Theme.muted)
            }
            ForEach(goals) { g in
                VStack(alignment: .leading, spacing: 2) {
                    Text(GoalText.longTerm(g)).font(.body.weight(.medium))
                    if let day = model.day, let left = g.dueDay.map({ GoalText.daysLeft($0, today: day) }) ?? GoalText.timeLeft(g.month, today: day) {
                        Text(left + (g.wish == true ? " · dilek" : "")).font(.caption).foregroundStyle(Theme.muted)
                    }
                }
            }
            Button { editLongTerm = true } label: { Label("Uzun dönem hedeflerini düzenle", systemImage: "pencil") }
        } header: {
            Text("Uzun dönem (en çok \(CoachPilotState.longTermLimit))")
        }
    }

    @ViewBuilder private var periodSections: some View {
        if let period = model.goalBook.period, let today = model.day {
            let results = GoalsFormat.results(period, today: today, context: context)
            let over = period.isOver(on: today)
            Section {
                if period.goals.isEmpty {
                    Text("Bu dönemin hedefi yok.").foregroundStyle(Theme.muted)
                }
                ForEach(period.goals) { goal in
                    GoalResultRow(goal: goal, result: results.result(for: goal.id), final: over)
                }
                Button { editPeriod = true } label: { Label("Dönem hedeflerini düzenle", systemImage: "pencil") }
            } header: {
                Text(over ? "Biten dönem · \(GoalsFormat.span(period))"
                          : "Bu dönem · gün \(period.dayNumber(on: today) ?? 1)/\(period.length) · \(GoalsFormat.span(period))")
            }
            Section(over ? "Dönem sonucu" : "Şu ana kadar") {
                ForEach(GoalText.lines(results), id: \.self) { Text($0) }
            }
            if over { closeSection(results) }
        } else {
            Section {
                Button { editPeriod = true } label: { Label("Dönemi başlat", systemImage: "play.circle") }
            } footer: {
                Text("Başlangıç ve bitişi sen seçersin (varsayılan 4 hafta). Bitince TUS saati, spor, bateri, kilo ve yağ sonuçları kendiliğinden gelir.")
            }
        }
    }

    private func closeSection(_ results: CoachPilotState.PeriodResults) -> some View {
        Section {
            TextField("Kısa not", text: $note, prompt: Text("Örn. TUS iyi gitti, spor eksik kaldı."), axis: .vertical)
                .lineLimit(2...5)
            let length = CoachPilotState.periodNoteLength(note)
            let tooLong = length > CoachPilotState.periodNoteLimit
            Text(tooLong ? "\(length)/\(CoachPilotState.periodNoteLimit) · not en çok \(CoachPilotState.periodNoteLimit) harf olabilir"
                         : "\(length)/\(CoachPilotState.periodNoteLimit)")
                .font(.caption).monospacedDigit()
                .foregroundStyle(tooLong ? Theme.warning : Color.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
            Button {
                if model.closePeriod(note: note, results: results) { note = "" }
            } label: {
                Label("Notu kaydet, yeni dönemi başlat", systemImage: "arrow.forward.circle.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(ThemePrimaryButtonStyle())
            .disabled(tooLong)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        } header: {
            Text("Yeni dönem")
        } footer: {
            Text("Sonuçlar ve notun saklanır. Yeni dönem bugün, aynı hedeflerle başlar; istersen değiştirirsin.")
        }
    }

    @ViewBuilder private var pastSection: some View {
        let past = model.goalBook.past
        if !past.isEmpty {
            Section("Geçmiş dönemler") {
                ForEach(Array(past.reversed())) { closed in
                    NavigationLink {
                        PastPeriodView(closed: closed)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(GoalsFormat.span(closed.period))
                            Text(PastPeriodView.summary(closed)).font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
        }
    }
}

private struct GoalResultRow: View {
    let goal: CoachPilotState.PeriodGoal
    let result: CoachPilotState.PeriodResults.Goal?
    let final: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(goal.title)
                if let progress = GoalText.progress(goal, result) {
                    Text(progress).font(.caption).monospacedDigit().foregroundStyle(Theme.muted)
                }
            }
            Spacer()
            Text(GoalText.verdict(goal, result, final: final))
                .font(.caption.weight(.semibold))
                .foregroundStyle(result?.met == true ? Theme.completed : (result?.met == false ? Theme.warning : Color.secondary))
        }
    }
}

private struct TUSStageSection: View {
    let stage: StudyTUSStage

    var body: some View {
        Section {
            Text(stage.line).font(.body.weight(.medium))
            if let main = stage.mainLine { Text(main).foregroundStyle(Theme.muted) }
            DisclosureGroup("Kitaplar (\(stage.total))") {
                ForEach(stage.books) { book in
                    HStack {
                        Text(book.title).lineLimit(1)
                        Spacer()
                        Text(book.finished ? "Bitti" : book.percent.map { "%\($0)" } ?? "—")
                            .monospacedDigit()
                            .foregroundStyle(book.finished ? Theme.completed : Color.secondary)
                    }
                }
            }
        } header: {
            Text("TUS aşaması")
        } footer: {
            Text("Kitap planından kendiliğinden gelir (TUS › kitaplar).")
        }
    }
}

struct PastPeriodView: View {
    let closed: CoachPilotState.ClosedPeriod


    static func summary(_ closed: CoachPilotState.ClosedPeriod) -> String {
        let measured = closed.period.goals.filter { $0.measure != nil }
        let met = measured.filter { closed.results.result(for: $0.id)?.met == true }.count
        if !measured.isEmpty { return "\(met)/\(measured.count) hedef tuttu" }
        return GoalText.lines(closed.results).first ?? ""
    }

    var body: some View {
        List { Group {
            if !closed.period.goals.isEmpty {
                Section("Hedefler") {
                    ForEach(closed.period.goals) { goal in
                        GoalResultRow(goal: goal, result: closed.results.result(for: goal.id), final: true)
                    }
                }
            }
            Section("Sonuçlar") {
                ForEach(GoalText.lines(closed.results), id: \.self) { Text($0) }
            }
            if let note = closed.note {
                Section("Not") { Text(note) }
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .navigationTitle(GoalsFormat.span(closed.period))
        .navigationBarTitleDisplayMode(.inline)
    }
}



@MainActor
private struct LongTermEditor: View {
    @Bindable var model: TodayScreenModel

    let books: [GoalsBookChoice]
    @Environment(\.dismiss) private var dismiss

    struct Draft: Identifiable {
        var id = UUID()
        var title = ""
        var dated = true
        var year = 2028
        var month = 8


        var dayOfMonth = 0
        var bookID: UUID?
        var wish: Bool?

        var fills = false


        var reviews = false

        var measure: Int {
            get { reviews ? 2 : fills ? 1 : 0 }
            set { reviews = newValue == 2; fills = newValue == 1 }
        }
    }

    @State private var drafts: [Draft] = []

    @State private var base: [CoachPilotState.LongTermGoal] = []
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form { Group {
                ForEach(drafts) { draft in
                    LongTermDraftSection(draft: binding(draft.id), books: books) { drafts.removeAll { $0.id == draft.id } }
                }
                Section {
                    if drafts.count < CoachPilotState.longTermLimit {
                        Button { drafts.append(Draft()) } label: { Label("Hedef ekle", systemImage: "plus") }
                    }
                } footer: {
                    Text("En çok \(CoachPilotState.longTermLimit) hedef. Tarih ay ve yıl olarak yazılır.")
                }
                if let message = model.message {
                    Section { Text(message).foregroundStyle(Theme.warning) }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Uzun dönem")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Kaydet") { save() }.fontWeight(.semibold) }
            }
            .onAppear(perform: load)
        }
    }


    private func binding(_ id: UUID) -> Binding<Draft> {
        Binding(get: { drafts.first { $0.id == id } ?? Draft(id: id) },
                set: { new in if let i = drafts.firstIndex(where: { $0.id == id }) { drafts[i] = new } })
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        model.message = nil
        base = model.goalBook.longTerm
        drafts = base.map { g in
            let parts = (g.month ?? "").split(separator: "-").compactMap { Int($0) }
            return Draft(id: g.id, title: g.title, dated: parts.count == 2,
                         year: parts.count == 2 ? parts[0] : 2028, month: parts.count == 2 ? parts[1] : 8,
                         dayOfMonth: g.dueDay?.day ?? 0, bookID: g.bookID, wish: g.wish, fills: g.fills == true, reviews: g.reviews == true)
        }
    }

    private func save() {
        var goals: [CoachPilotState.LongTermGoal] = []
        for d in drafts where !d.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let month = d.dated ? GoalText.monthKey(year: d.year, month: d.month) : nil
            var day: String?
            if let month, d.dayOfMonth > 0 {
                let text = month + String(format: "-%02d", d.dayOfMonth)

                guard GoalText.day(text) != nil else {
                    model.message = "\"\(d.title)\" için seçilen gün o ayda yok."
                    return
                }
                day = text
            }


            let book = day == nil ? nil : d.bookID
            goals.append(.init(id: d.id, title: d.title, month: month, day: day, bookID: book,
                               wish: day == nil ? nil : d.wish, fills: book != nil && d.fills && !d.reviews ? true : nil,
                               reviews: day != nil && d.reviews ? true : nil))
        }
        if model.setLongTermGoals(goals, expecting: base) { dismiss() }
    }
}

@MainActor
private struct PeriodGoalsEditor: View {
    @Bindable var model: TodayScreenModel

    let books: [GoalsBookChoice]
    @Environment(\.dismiss) private var dismiss

    struct Draft: Identifiable {
        var id = UUID()
        var measure: CoachPilotState.GoalMeasure? = .tusHours
        var title = ""
        var target: Double = 120

        var bookID: UUID?
    }

    @State private var drafts: [Draft] = []
    @State private var loaded = false
    @State private var startDate = Date()
    @State private var endDate = Date()

    private var starting: Bool { model.goalBook.period == nil }

    private var dayCount: Int {
        let cal = Calendar.current
        return (cal.dateComponents([.day], from: cal.startOfDay(for: startDate), to: cal.startOfDay(for: endDate)).day ?? 0) + 1
    }

    private func setLength(_ unit: Calendar.Component, _ value: Int) {
        let cal = Calendar.current
        guard let after = cal.date(byAdding: unit, value: value, to: startDate),
              let last = cal.date(byAdding: .day, value: -1, to: after) else { return }
        endDate = last
    }


    private var daysSection: some View {
        Section {
            DatePicker(selection: $startDate, displayedComponents: .date) {
                Label("Başlangıç", systemImage: "calendar")
            }
            DatePicker(selection: $endDate, in: startDate.addingTimeInterval(6 * 86_400)..., displayedComponents: .date) {
                Label("Bitiş", systemImage: "flag.checkered")
            }
            Menu {
                ForEach([2, 4, 6], id: \.self) { weeks in
                    Button("\(weeks) hafta") { setLength(.day, weeks * 7) }
                }

                ForEach([1, 2, 3], id: \.self) { months in
                    Button("\(months) ay") { setLength(.month, months) }
                }
            } label: {
                HStack {
                    Label("Süre", systemImage: "hourglass").foregroundStyle(Theme.text)
                    Spacer()
                    Text("\(dayCount) gün").foregroundStyle(Theme.accent).monospacedDigit()
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Theme.accent)
                }
            }
        } header: {
            Text("Dönem")
        }
        .onChange(of: startDate) { old, new in

            endDate = endDate.addingTimeInterval(new.timeIntervalSince(old))
        }
        .environment(\.locale, Locale(identifier: "tr_TR"))
    }

    static func defaultTarget(_ m: CoachPilotState.GoalMeasure?) -> Double {
        switch m {
        case nil: return 0
        case .tusHours?: return 120
        case .workouts?: return 16
        case .drumsHours?: return 8
        case .weightKg?: return 75
        case .fatPercent?: return 18
        case .fatKg?: return 15
        case .tusBookPercent?, .tusBookFillPercent?: return 100
        }
    }

    static func step(_ m: CoachPilotState.GoalMeasure?) -> Double {
        switch m {
        case .tusHours?: return 5
        case .weightKg?, .fatPercent?, .fatKg?: return 0.5
        case .tusBookPercent?, .tusBookFillPercent?: return 5
        default: return 1
        }
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                daysSection
                ForEach(drafts) { draft in
                    PeriodDraftSection(draft: binding(draft.id), books: books) { drafts.removeAll { $0.id == draft.id } }
                }
                Section {
                    if drafts.count < CoachPilotState.periodGoalLimit {
                        Button { drafts.append(Draft()) } label: { Label("Hedef ekle", systemImage: "plus") }
                    }
                } footer: {
                    Text("En çok \(CoachPilotState.periodGoalLimit) hedef. Ölçülenler kayıtlarından kendiliğinden hesaplanır; yazıyla olanı dönem sonunda sen değerlendirirsin.")
                }
                if let message = model.message {
                    Section { Text(message).foregroundStyle(Theme.warning) }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle(starting ? "Dönemi başlat" : "Dönem hedefleri")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(starting ? "Başlat" : "Kaydet") { save() }.fontWeight(.semibold)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func binding(_ id: UUID) -> Binding<Draft> {
        Binding(get: { drafts.first { $0.id == id } ?? Draft(id: id) },
                set: { new in if let i = drafts.firstIndex(where: { $0.id == id }) { drafts[i] = new } })
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        model.message = nil
        let tz = TimeZone.current
        if let period = model.goalBook.period, let s = try? period.startDay().start(in: tz),
           let e = try? period.endDay().start(in: tz) {
            startDate = s; endDate = e
        } else {
            startDate = Date()
            endDate = Calendar.current.date(byAdding: .day, value: CoachPilotState.periodDays - 1, to: Date()) ?? Date()
        }
        if let period = model.goalBook.period {
            drafts = period.goals.map {
                Draft(id: $0.id, measure: $0.measure, title: $0.title, target: $0.target ?? 0, bookID: $0.bookID)
            }
        } else {
            drafts = [Draft(), Draft(measure: .workouts, target: 16)]
        }
    }

    private func save() {
        let goals = drafts.compactMap { d -> CoachPilotState.PeriodGoal? in
            if let m = d.measure {
                let target = min(max(d.target, m.range.lowerBound), m.range.upperBound)
                if m.namesBook {


                    let fill: Bool = m == .tusBookFillPercent
                    let book: GoalsBookChoice? = books.first { (b: GoalsBookChoice) -> Bool in b.id == d.bookID }
                    let bookTitle: String? = book?.title
                    let fallback: String = d.title.isEmpty ? GoalText.measured(m, target: target) : d.title
                    let title: String = bookTitle.map { GoalText.bookGoal($0, target: target, fill: fill) } ?? fallback
                    return .init(id: d.id, title: title, measure: m, target: target, bookID: d.bookID)
                }
                return .init(id: d.id, title: GoalText.measured(m, target: target), measure: m, target: target)
            }
            let title = d.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return title.isEmpty ? nil : .init(id: d.id, title: title)
        }
        let saved: Bool
        if starting {
            saved = model.startPeriod(goals: goals, start: startDate, end: endDate)
        } else {
            saved = model.setPeriodDays(start: startDate, end: endDate) && model.setPeriodGoals(goals)
        }
        if saved { dismiss() }
    }
}

private struct LongTermDraftSection: View {
    @Binding var draft: LongTermEditor.Draft
    let books: [GoalsBookChoice]
    let remove: () -> Void

    var body: some View {
        Section {
            HStack {
                HabitLineField(title: "Hedef", prompt: "Örn. TUS", text: $draft.title)
                RemoveGoalIcon(action: remove)
            }
            Toggle("Tarihi var", isOn: $draft.dated)
            if draft.dated {
                Picker("Ay", selection: $draft.month) {
                    ForEach(1...12, id: \.self) { Text(GoalsFormat.monthNames[$0 - 1]).tag($0) }
                }
                Stepper("Yıl: \(String(draft.year))", value: $draft.year, in: 2026...2040)
                Picker("Gün", selection: $draft.dayOfMonth) {
                    Text("Belli değil").tag(0)
                    ForEach(1...31, id: \.self) { Text(String($0)).tag($0) }
                }
                if draft.dayOfMonth > 0 {
                    Toggle("Söz değil, dilek", isOn: Binding(get: { draft.wish == true }, set: { draft.wish = $0 ? true : nil }))


                    Picker("İzlenecek kitap", selection: $draft.bookID) {
                        Text(draft.reviews ? "Bütün kitaplar" : "Yok (yalnız söz)").tag(UUID?.none)
                        ForEach(books) { book in Text(book.title).tag(UUID?.some(book.id)) }
                        if let id = draft.bookID, !books.contains(where: { $0.id == id }) {
                            Text("Listede olmayan kitap").tag(UUID?.some(id))
                        }
                    }


                    if draft.bookID != nil {
                        Picker("Ölçü", selection: $draft.measure) {
                            Text("İlk tur (sayfa)").tag(0)
                            Text("Doldurma (bölüm)").tag(1)
                            Text("Tekrar (sayfa)").tag(2)
                        }
                    } else {
                        Toggle("Tekrarları izle (bütün kitaplar)", isOn: $draft.reviews)
                    }
                }
            }
        }
    }
}

private struct PeriodDraftSection: View {
    @Binding var draft: PeriodGoalsEditor.Draft
    let books: [GoalsBookChoice]
    let remove: () -> Void


    private var fillBooks: [GoalsBookChoice] {
        books.filter { (b: GoalsBookChoice) -> Bool in b.fills || b.id == draft.bookID }
    }


    private var pickerBooks: [GoalsBookChoice] {
        draft.measure == .tusBookFillPercent ? fillBooks : books
    }


    private var measures: [CoachPilotState.GoalMeasure] {
        CoachPilotState.GoalMeasure.allCases.filter { (m: CoachPilotState.GoalMeasure) -> Bool in
            if draft.measure == m { return true }
            if m == .tusBookPercent { return !books.isEmpty }
            if m == .tusBookFillPercent { return books.contains { (b: GoalsBookChoice) -> Bool in b.fills } }
            return true
        }
    }



    private var bookNote: String {
        if draft.measure == .tusBookFillPercent { return "Videoyla doldurma ve Dolduruldu işaretlerinden gelir." }
        return "Yüzde okuma ve tekrar sayfalarından gelir; videoyla doldurma sayılmaz."
    }


    private func bookLine(_ b: GoalsBookChoice) -> String {
        let percent: Int? = draft.measure == .tusBookFillPercent ? b.fillPercent : b.percent
        return b.title + (percent.map { " · %\($0)" } ?? "")
    }

    var body: some View {
        Section {
            HStack {
                Picker("Hedef", selection: $draft.measure) {
                    Text(GoalsFormat.name(nil)).tag(CoachPilotState.GoalMeasure?.none)
                    ForEach(measures, id: \.self) { m in
                        Text(GoalsFormat.name(m)).tag(Optional(m))
                    }
                }
                RemoveGoalIcon(action: remove)
            }
            .onChange(of: draft.measure) { _, new in
                draft.target = PeriodGoalsEditor.defaultTarget(new)
                draft.bookID = pickBook(for: new)
            }
            if draft.measure?.namesBook == true {
                Picker("Kitap", selection: $draft.bookID) {
                    if draft.bookID == nil { Text("Seç").tag(UUID?.none) }
                    ForEach(pickerBooks) { b in
                        Text(bookLine(b)).tag(Optional(b.id))
                    }
                    if let id = draft.bookID, !books.contains(where: { $0.id == id }) {
                        Text("Kitap bulunamadı").tag(Optional(id))
                    }
                }

                Text(bookNote).font(.caption).foregroundStyle(Theme.muted)
            }
            if let m = draft.measure {
                Stepper(value: $draft.target, in: m.range, step: PeriodGoalsEditor.step(m)) {
                    Text(stepperLabel(m)).monospacedDigit()
                }
            } else {
                HabitLineField(title: "Hedef", prompt: "Örn. Her gece 00:30'da yat", text: $draft.title)
            }
        }
    }




    private func pickBook(for measure: CoachPilotState.GoalMeasure?) -> UUID? {
        guard let measure, measure.namesBook else { return nil }
        let fill: Bool = measure == .tusBookFillPercent
        let choices: [GoalsBookChoice] = fill ? books.filter { (b: GoalsBookChoice) -> Bool in b.fills } : books
        if let id = draft.bookID, choices.contains(where: { (b: GoalsBookChoice) -> Bool in b.id == id }) { return id }
        return choices.first?.id
    }



    private func stepperLabel(_ m: CoachPilotState.GoalMeasure) -> String {
        if m.namesBook, let id = draft.bookID, let book = books.first(where: { $0.id == id }) {
            return GoalText.bookGoal(book.title, target: draft.target, fill: m == .tusBookFillPercent)
        }
        return GoalText.measured(m, target: draft.target)
    }
}


private struct RemoveGoalIcon: View {
    let action: () -> Void
    var body: some View {
        Button(role: .destructive, action: action) {
            Image(systemName: "minus.circle.fill").foregroundStyle(Theme.warning.opacity(0.8))
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Bu hedefi kaldır")
    }
}
