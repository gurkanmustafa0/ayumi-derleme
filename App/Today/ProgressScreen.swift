import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif










struct ProgressScreen: View {
    @Bindable var life: LifePilotScreenModel

    let plans: TodayScreenModel

    let tusText: (LocalDay) -> String

    let awayNote: (LocalDay) -> String?

    let report: WeeklyReport?

    let evaluation: (Bool) -> WeeklyEvaluation.Result?

    var review: (Bool) -> [WeeklyReview.Section] = { _ in [] }
    var simulation: () -> AnyView = { AnyView(EmptyView()) }

    let prepareCoachPrompt: (String) -> Void
    let goalsCard: AnyView
    let allTime: AllTimeTotals?

    var readings: ProgressReadings? = nil

    var studyPage: AnyView = AnyView(EmptyView())
    var studyLines: (LocalDay) -> [String] = { _ in [] }
    var refresh: () async -> Void = {}

    @State private var picked: LocalDay?
    @State private var editing: LifeCalendarCard.SelectedDay?
    @State private var lastWeek = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shownDay: LocalDay? { picked ?? life.day }

    var body: some View {
        NavigationStack {
            ScrollView {
                content


                    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: picked)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: lastWeek)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .frame(maxWidth: sizeClass == .regular ? 1100 : 720)
                    .frame(maxWidth: .infinity)
            }
            .refreshable { await refresh() }
            .background(Theme.background)
            .navigationTitle("İlerleme")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { AppSettingsButton() } }
            .sheet(item: $editing) { s in
                DaySheet(model: life, day: s.day, prepareCoachPrompt: prepareCoachPrompt)
            }
        }
    }



    @ViewBuilder private var content: some View {
        if sizeClass == .regular {
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 16) { calendarColumn }.frame(maxWidth: .infinity)
                VStack(spacing: 16) { weekColumn }.frame(maxWidth: .infinity)
            }
        } else {
            VStack(spacing: 16) {
                calendarColumn
                weekColumn
            }
        }
    }

    @ViewBuilder private var calendarColumn: some View {
        LifeCalendarCard(model: life, prepareCoachPrompt: prepareCoachPrompt,
                         onSelect: { picked = $0 }, selectedDay: shownDay,
                         monthSummary: { monthLine($0) }, isPlanned: { plannedAhead($0) })
        if let day = shownDay {
            ProgressDayCard(life: life, plans: plans, day: day, tus: tusText(day), away: awayNote(day), studyLines: studyLines(day)) {
                editing = LifeCalendarCard.SelectedDay(day: day)
            }
        }
    }

    @ViewBuilder private var weekColumn: some View {
        if let readings { WeekChartCard(readings: readings) }
        VStack(spacing: 0) {
            page("Haftalık değerlendirme", "text.badge.checkmark") {
                scroll {
                    WeeklyEvaluationCard(result: evaluation(lastWeek), sections: review(lastWeek), lastWeek: $lastWeek, prepare: prepareCoachPrompt)
                    if let report { WeeklyReportCard(report: report) }
                }
            }
            Divider().padding(.leading, 66)
            page("Kitaplar ve turlar", "books.vertical") { studyPage }
            Divider().padding(.leading, 66)
            page("TUS simülasyonu", "chart.line.uptrend.xyaxis") { simulation() }
            Divider().padding(.leading, 66)
            page("Hedefler ve toplamlar", "trophy") { ProgressTotalsPage(goalsCard: goalsCard, allTime: allTime) }
            if let readings {
                Divider().padding(.leading, 66)
                page("İlişkiler", "chart.dots.scatter") { CorrelationPage(readings: readings) }
            }
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }

    private func page<V: View>(_ title: String, _ symbol: String, @ViewBuilder _ content: @escaping () -> V) -> some View {
        NavigationLink { PageOnOpen(content: content).navigationTitle(title) } label: {
            HStack {
                MenuRow(title: title, symbol: symbol)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
        }
        .buttonStyle(.plain)
    }

    private func scroll<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        ScrollView { VStack(spacing: 16) { content() }.padding(16).frame(maxWidth: 720).frame(maxWidth: .infinity) }
            .background(Theme.background)
    }


    private func plannedAhead(_ d: LocalDay) -> Bool {
        guard let state = plans.state, let today = plans.day else { return false }
        return state.hasAheadWork(on: d, today: today)
    }




    private func monthLine(_ first: LocalDay) -> String? {
        guard let today = life.day else { return nil }
        var good = 0, okay = 0, bad = 0, away = 0
        for offset in 0..<31 {
            guard let d = try? first.adding(days: offset), d.month == first.month, d <= today else { continue }
            switch life.color(on: d) {
            case .good?: good += 1
            case .okay?: okay += 1
            case .bad?: bad += 1
            case nil: break
            }
            if awayNote(d) != nil { away += 1 }
        }
        guard good + okay + bad + away > 0 else { return nil }
        let isThisMonth = first.year == today.year && first.month == today.month
        var line = (isThisMonth ? "Bu ay: " : "Bu ayda: ") + "\(good) yeşil · \(okay) sarı · \(bad) kırmızı"
        if away > 0 { line += " · \(away) izin günü" }
        return line + ". Ara gün önceki yeşil günleri silmez."
    }
}




struct ProgressDayCard: View {
    @Bindable var life: LifePilotScreenModel
    let plans: TodayScreenModel
    let day: LocalDay
    let tus: String
    let away: String?

    var studyLines: [String] = []
    let edit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(DaySheet.title(day)).font(.headline).foregroundStyle(Theme.text)
            Text(colourLine).font(.subheadline).foregroundStyle(Theme.text)
            if let why { Text(why).font(.footnote).foregroundStyle(Theme.muted) }

            if !isFuture {
                let manual = life.state?.manualColor(on: day)
                ChoiceChips(options: LifeCalendarCard.colourOptions
                                + [QuickOption(title: "Otomatik", systemImage: "wand.and.stars")],
                            selected: manual.map(LifeCalendarCard.name) ?? "Otomatik") { picked in
                    life.setDayColor(LifePilotState.DayColor.allCases.first { LifeCalendarCard.name($0) == picked }, on: day)
                }
            }
            if let away {
                Label(away + ": boş geçmiş gün sayılmaz.", systemImage: "airplane")
                    .font(.subheadline).foregroundStyle(Theme.muted)
            }
            if !isFuture { Text("Neler yaptın").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).padding(.top, 2) }
            ForEach(Array(recordLines.enumerated()), id: \.offset) { _, line in
                Text(line).font(.subheadline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(life.events(on: day), id: \.id) { e in
                Label(e.title, systemImage: "calendar.badge.clock").font(.subheadline).foregroundStyle(Theme.muted)
            }
            if isFuture {
                Divider()
                AheadPlanSection(plans: plans, day: day, lifeEventIDs: life.events(on: day).map(\.id))
            }
            Button(action: edit) {
                Label("Günü düzenle", systemImage: "square.and.pencil")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .accessibilityHint("Etkinlik ekle, Koç'tan renk önerisi iste")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }

    private var isClosed: Bool { life.day.map { day < $0 } ?? false }

    private var isFuture: Bool {
        guard let today = life.day else { return false }
        let ahead: Int = day.days(since: today)
        return ahead >= 1 && ahead <= AheadPlan.maxDaysAhead
    }

    private var colourLine: String {
        if let manual = life.state?.manualColor(on: day) {
            return "Renk: " + LifeCalendarCard.name(manual) + " (elle seçildi)"
        }
        guard isClosed else { return "Gün sürüyor; renk gün bitince verilir." }
        if life.studyTimeUnavailable(on: day) { return "TUS süresi doğrulanamadı; otomatik renk hesaplanmadı." }
        if let c = life.color(on: day) { return "Renk: " + LifeCalendarCard.name(c) }
        return "Kayıt yok; renk verilmedi. Kayıt olmaması kötü gün sayılmaz."
    }


    private var why: String? {
        guard isClosed, life.state?.manualColor(on: day) == nil, life.color(on: day) != nil,
              let s = life.signals(on: day) else { return nil }
        return DaySheet.explain(s)
    }

    private var recordLines: [String] {

        var lines: [String] = studyLines.count == 1 && studyLines[0].contains(tus) ? ["TUS: " + studyLines[0]]
            : ["TUS: " + tus] + studyLines.map { "   " + $0 }
        guard !isFuture, let state = life.state else { return lines }
        if state.workout(on: day) != nil { lines.append("Spor: antrenman yapıldı") }
        for (activity, name) in [(LifePilotState.Activity.drums, "Bateri"), (.english, "İngilizce")] {
            if let p = state.practice(activity, on: day), p.done || p.minutes > 0 {
                lines.append(p.minutes > 0 ? "\(name): \(p.minutes) dk" : "\(name): yapıldı")
            }
        }
        let meals = state.meals(on: day)
        if !meals.isEmpty {
            let kcal = meals.reduce(0.0) { $0 + ($1.kilocalories ?? 0) }, protein = meals.reduce(0.0) { $0 + ($1.proteinGrams ?? 0) }
            lines.append("Beslenme: \(meals.count) öğün" + (kcal > 0 ? " · \(Int(kcal)) kcal" : "") + (protein > 0 ? " · \(Int(protein)) g protein" : ""))
        }
        if state.water(on: day) > 0 { lines.append("Su: \(state.water(on: day)) ml") }
        if let sleep = state.sleep(on: day) { lines.append("Uyku: " + TodayText.duration(sleep.minutes)) }

        let r = plans.state?.record(for: day)
        let done = Set((r?.completed ?? []).map(\.taskID))

        var jobs = Set<UUID>()
        var ticked = (r?.tasks ?? []).filter { done.contains($0.id) && $0.module != "study" && jobs.insert(LessonChain.key($0.id)).inserted }.map(\.title)
        if let plan = plans.state {
            ticked += (plan.settings.fixed(on: day) + (r?.fixed ?? [])).filter { plan.fixedMark($0.id, on: day) == .done }.map(\.title)
        }
        if !ticked.isEmpty { lines.append("Biten işler: " + ticked.joined(separator: ", ")) }
        return lines
    }
}




struct WeeklyEvaluationCard: View {
    let result: WeeklyEvaluation.Result?
    var sections: [WeeklyReview.Section] = []
    @Binding var lastWeek: Bool
    let prepare: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Haftalık değerlendirme", systemImage: "text.badge.checkmark").font(.headline)
            Picker("Hafta", selection: $lastWeek) {
                Text("Bu hafta").tag(false)
                Text("Geçen hafta").tag(true)
            }
            .pickerStyle(.segmented)
            if let result {
                if sections.isEmpty {
                    section(WeeklyEvaluation.Result.achievedTitle, result.achieved)
                    section(WeeklyEvaluation.Result.slippedTitle, result.slipped)
                    section(WeeklyEvaluation.Result.priorityTitle, [result.priority])
                } else { ForEach(sections) { section($0.title, $0.lines) } }
                ForEach(result.notes, id: \.self) { note in
                    Label(note, systemImage: "info.circle").font(.caption).foregroundStyle(Theme.muted)
                }
                Button {
                    prepare(CoachPreparedPrompt.weeklyReview(reportLines: sections.isEmpty ? result.lines : sections.flatMap { [$0.title] + $0.lines.map { "• " + $0 } } + result.notes.map { "– " + $0 }))
                } label: {
                    Label("Koçla konuşmak için taslak hazırla", systemImage: "bubble.left.and.bubble.right")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                Text("Öneri planı değiştirmez. Taslak gönderilmez; gönderme ve ücret denetimleri normal sohbetle aynıdır.")
                    .font(.caption).foregroundStyle(Theme.muted)
            } else {
                Text("Haftalık kayıtlar doğrulanamadı.").font(.subheadline).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }

    private func section(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
            ForEach(lines, id: \.self) { line in
                Text(line).font(.subheadline).foregroundStyle(Theme.text)
            }
        }
        .accessibilityElement(children: .combine)
    }
}



private struct PageOnOpen<Page: View>: View {
    @ViewBuilder let content: () -> Page
    var body: some View { content() }
}


struct ProgressTotalsPage: View {
    let goalsCard: AnyView
    let allTime: AllTimeTotals?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                goalsCard
                if let allTime, !allTime.isEmpty {
                    AllTimeCard(totals: allTime)
                } else {
                    ContentUnavailableView("Henüz kayıt yok", systemImage: "trophy",
                                           description: Text("TUS, bateri, spor veya su kaydettikçe toplamlar burada birikir."))
                        .padding(.top, 40)
                }
            }
            .padding(16)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle("Hedefler ve toplamlar")
    }
}
