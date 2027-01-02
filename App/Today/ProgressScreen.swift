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


    var digest: (Bool) -> WeeklyReview.Digest? = { _ in nil }
    var simulation: () -> AnyView = { AnyView(EmptyView()) }

    let prepareCoachPrompt: (String) -> Void
    let goalsCard: AnyView
    let allTime: AllTimeTotals?

    var readings: ProgressReadings? = nil

    var studyLines: (LocalDay) -> [String] = { _ in [] }
    var schoolLines: (LocalDay) -> [String] = { _ in [] }
    var refresh: () async -> Void = {}

    @State private var picked: LocalDay?
    @State private var editing: LifeCalendarCard.SelectedDay?
    @State private var lastWeek = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shownDay: LocalDay? { picked ?? life.screenDay }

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
            .onChange(of: life.browsedDay) { _, _ in picked = nil }
            .background(Theme.background)
            .navigationTitle("İlerleme")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { AppSettingsButton() } }
            .sheet(item: $editing) { s in
                DayAgendaSheet(life: life, plans: plans, day: s.day, prepareCoachPrompt: prepareCoachPrompt)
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
            ProgressDayCard(life: life, plans: plans, day: day, tus: tusText(day), away: awayNote(day),
                            studyLines: studyLines(day), schoolLines: schoolLines(day)) {
                editing = LifeCalendarCard.SelectedDay(day: day)
            }
        }
    }

    @ViewBuilder private var weekColumn: some View {
        if let readings { WeekChartCard(readings: readings) }
        VStack(spacing: 0) {
            page("Haftalık değerlendirme", "text.badge.checkmark") {
                scroll {
                    WeeklyEvaluationCard(digest: digest(lastWeek), lastWeek: $lastWeek)


                    if let report, !lastWeek { WeeklyReportCard(report: report, lean: true, hidden: ["TUS", "Spor", "Bateri"]) }
                }
            }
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
        return line
    }
}




struct ProgressDayCard: View {
    @Bindable var life: LifePilotScreenModel
    let plans: TodayScreenModel
    let day: LocalDay
    let tus: String
    let away: String?

    var studyLines: [String] = []
    var schoolLines: [String] = []
    let edit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(DaySheet.title(day)).font(.headline).foregroundStyle(Theme.text)
            if let colourLine { Text(colourLine).font(.subheadline).foregroundStyle(Theme.text) }
            if let why { Text(why).font(.footnote).foregroundStyle(Theme.muted) }

            if let away {
                Label(away + ": boş geçmiş gün sayılmaz.", systemImage: "airplane")
                    .font(.subheadline).foregroundStyle(Theme.muted)
            }
            if !isFuture { Text("Neler yaptın").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).padding(.top, 2) }
            ForEach(Array(recordLines.enumerated()), id: \.offset) { _, line in
                Text(line).font(.subheadline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(life.events(on: day), id: \.id) { e in
                Label(e.title + " · " + e.hoursText, systemImage: "calendar.badge.clock").font(.subheadline).foregroundStyle(Theme.muted)
            }
            if isFuture {
                Divider()
                AheadPlanSection(plans: plans, day: day, lifeEventIDs: life.events(on: day).map(\.id))
            }
            Button(action: edit) {
                Label("Günü düzenle", systemImage: "square.and.pencil")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .accessibilityHint("Günü saat saat açar: renk, etkinlik ekleme ve düzenleme")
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

    private var colourLine: String? {
        if let manual = life.state?.manualColor(on: day) {
            return "Renk: " + LifeCalendarCard.name(manual) + " (elle seçildi)"
        }

        guard isClosed else { return day == life.day ? "Gün sürüyor" : nil }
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
        if isFuture, studyLines.isEmpty { return [] }

        var lines: [String] = studyLines.count == 1 && studyLines[0].contains(tus) ? ["TUS: " + studyLines[0]]
            : ["TUS: " + tus] + studyLines.map { "   " + $0 }
        if !isFuture { lines += schoolLines }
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
            ticked += (plan.weeklyFixed(on: day) + (r?.fixed ?? [])).filter { plan.fixedMark($0.id, on: day) == .done }.map(\.title)
        }
        if !ticked.isEmpty { lines.append("Biten işler: " + ticked.joined(separator: ", ")) }
        return lines
    }
}





struct WeeklyEvaluationCard: View {
    let digest: WeeklyReview.Digest?
    @Binding var lastWeek: Bool
    @State private var showNotes = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("Hafta", selection: $lastWeek) {
                Text("Bu hafta").tag(false)
                Text("Geçen hafta").tag(true)
            }
            .pickerStyle(.segmented)
            if let digest {
                HStack(alignment: .top, spacing: 8) {

                    Text(digest.gauges.isEmpty ? digest.headline : "").font(.title3.weight(.semibold)).foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !digest.notes.isEmpty {
                        Button { showNotes.toggle() } label: { Image(systemName: showNotes ? "info.circle.fill" : "info.circle") }
                            .buttonStyle(.plain).foregroundStyle(Theme.muted)
                            .accessibilityLabel("Hesaba katılmayanlar")
                    }
                }
                if let notice = digest.notice {
                    Label(notice, systemImage: "arrow.triangle.2.circlepath").font(.footnote).foregroundStyle(Theme.warning)
                }
                if showNotes {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(digest.notes, id: \.self) { Text($0).font(.caption).foregroundStyle(Theme.muted) }
                    }
                }
                if !digest.gauges.isEmpty {
                    HStack(alignment: .top, spacing: 10) { ForEach(digest.gauges) { tile($0) } }
                }
                if !digest.days.isEmpty { dayBars(digest.days) }
                ForEach(digest.meters) { meter($0) }
                ForEach(digest.sections) { s in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.title).font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                        ForEach(s.lines, id: \.self) { Text($0).font(.subheadline).foregroundStyle(Theme.text) }
                    }
                    .accessibilityElement(children: .combine)
                }
            } else {
                Text("Haftalık kayıtlar doğrulanamadı.").font(.subheadline).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }



    private func dayBars(_ days: [WeeklyReview.DayBar]) -> some View {
        let names = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]
        let top = Double(max(days.compactMap(\.minutes).max() ?? 0, days.compactMap(\.goal).max() ?? 0, 1))
        return VStack(alignment: .leading, spacing: 6) {
            Text("TUS, gün gün").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(1...7, id: \.self) { n in
                    let d = days.first { $0.weekday == n }
                    VStack(spacing: 4) {
                        ZStack(alignment: .bottom) {
                            Color.clear
                            if let d, let m = d.minutes, m > 0 {
                                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(d.under ? Theme.middling : Theme.accent)
                                    .frame(height: max(64 * Double(m) / top, 4))
                            } else if let d, d.zero {

                                Capsule().fill(d.under ? Theme.middling : Theme.accent).frame(height: 4)
                            } else {
                                Capsule().fill(Theme.separator.opacity(d == nil ? 0.25 : 0.6)).frame(height: 4)
                            }
                            if let d, let g = d.goal, !d.away {
                                Rectangle().fill(Theme.text.opacity(0.45)).frame(height: 1.5).offset(y: -64 * Double(g) / top)
                            }
                        }
                        .frame(height: 68)
                        Text(names[n - 1]).font(.caption2).foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(names[n - 1])
                    .accessibilityValue(d.map { $0.away ? "izin" : $0.minutes.map { TodayText.duration($0) } ?? "ölçüm yok" } ?? "")
                }
            }
            if days.contains(where: { $0.goal != nil && !$0.away }) {
                Text("çizgi: günün hedefi").font(.caption2).foregroundStyle(Theme.muted)
            }
        }
    }

    private func meter(_ m: WeeklyReview.Meter) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(m.kind == .sleep ? "Uyku" : "Plan", systemImage: m.kind == .sleep ? "moon.zzz.fill" : "checklist")
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                Spacer()
                Text(m.value).font(.caption.weight(.semibold)).foregroundStyle(Theme.text).monospacedDigit()
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.separator.opacity(0.5))
                    Capsule().fill(m.low ? Theme.middling : Theme.accent).frame(width: max(g.size.width * m.fraction, 6))
                    if let mark = m.mark { Rectangle().fill(Theme.text).frame(width: 2, height: 14).offset(x: g.size.width * mark - 1) }
                }
            }
            .frame(height: 8)
            if let caption = m.caption { Text(caption).font(.caption2).foregroundStyle(Theme.muted) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(m.kind == .sleep ? "Uyku" : "Plan")
        .accessibilityValue([m.value, m.caption ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    private func icon(_ kind: WeeklyReview.Gauge.Kind) -> String {
        switch kind {
        case .tus: return "book.closed.fill"
        case .sport: return "figure.strengthtraining.traditional"
        case .drums: return "music.note"
        }
    }

    private func name(_ kind: WeeklyReview.Gauge.Kind) -> String {
        switch kind {
        case .tus: return "TUS"
        case .sport: return "Spor"
        case .drums: return "Bateri"
        }
    }


    private func tile(_ g: WeeklyReview.Gauge) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Theme.separator.opacity(0.5), lineWidth: 5)
                if let f = g.fraction {
                    Circle().trim(from: 0, to: max(f, 0.02)).stroke(Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                }
                Image(systemName: icon(g.kind)).font(.subheadline).foregroundStyle(Theme.accent)
            }
            .frame(width: 46, height: 46)
            .accessibilityHidden(true)
            Text(g.value).font(.headline).foregroundStyle(Theme.text).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(g.caption).font(.caption2).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            if let beside = g.beside {
                HStack(spacing: 2) {
                    if g.trend != 0 { Image(systemName: g.trend > 0 ? "arrow.up" : "arrow.down").accessibilityHidden(true) }
                    Text(beside)
                }
                .font(.caption2).foregroundStyle(Theme.muted).lineLimit(2).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12).padding(.horizontal, 6)
        .background(Theme.background.opacity(0.5), in: RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(name(g.kind))
        .accessibilityValue([g.value, g.caption, g.beside ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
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
