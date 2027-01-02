import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif


enum LifePage: Hashable {
    case food, workout, drums, sleep, body, health
    case water, reminders, history, cards
    case metric(LifePilotState.Metric)

    var title: String {
        switch self {
        case .food: return "Beslenme"
        case .workout: return "Antrenman"
        case .drums: return "Bateri"
        case .sleep: return "Uyku"
        case .body: return "Vücut ölçümleri"
        case .health: return "Apple Sağlık"
        case .water: return "Su"
        case .reminders: return "Hatırlatıcılar"
        case .history: return "Geçmiş"
        case .cards: return "Kartlarım"
        case .metric(let m): return m.title
        }
    }
}



struct LifeBodyPage: View {
    @Bindable var model: LifePilotScreenModel
    @State private var adding = false

    var body: some View {
        List { Group {
            Section {
                ForEach(LifePilotState.Metric.allCases, id: \.self) { metric in
                    NavigationLink(value: LifePage.metric(metric)) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(metric.title).foregroundStyle(Theme.text)
                                if let last = model.measurements(metric).first {
                                    Text(LifePilotView.when(last.takenAt)).font(.subheadline).foregroundStyle(Theme.muted)
                                }
                            }
                            Spacer()
                            Text(model.measurements(metric).first.map { LifeNumber.format($0.value) + " " + metric.unitText } ?? "—")
                                .font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.text)
                        }
                        .frame(minHeight: 44)
                    }
                }
            } footer: {
                if let reading = model.bodyReading { Text(LifeBodyText.fat(reading.fat) + (LifeBodyText.olderFat(reading).map { ". " + $0 } ?? "")) }
            }
            if let trend = model.weightTrend { Section("Kilo eğilimi") { Text(LifePilotView.trendText(trend)).foregroundStyle(Theme.muted) } }
        }.listRowBackground(Theme.card) }
        .themedList()
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Ölçüm ekle") } }
        .sheet(isPresented: $adding) { MeasurementSheet(model: model) }
    }
}

struct LifeMetricPage: View {
    @Bindable var model: LifePilotScreenModel
    let metric: LifePilotState.Metric
    @State private var adding = false
    @State private var removing: LifePilotState.MeasurementRecord?

    var body: some View {
        let series = model.measurementSeries(metric)
        let rows = model.measurementHistory.filter { $0.record.metric == metric }
        List { Group {
            if series.count >= 2 {
                Section("Son 60 gün") {
                    WeightChart(points: series, label: metric.title, unit: metric.unitText, fat: metric == .weight ? model.fatSeries() : [])
                }
            }
            Section("Kayıtlar") {
                if rows.isEmpty { Text("Ölçüm yok.").foregroundStyle(Theme.muted) }
                ForEach(rows, id: \.record.id) { row in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(LifeNumber.format(row.record.value) + " " + metric.unitText).font(.body.weight(.medium)).monospacedDigit()
                            if let fat = row.fat { Text(LifeBodyText.fat(fat)).font(.subheadline).foregroundStyle(Theme.muted) }
                        }
                        Spacer()
                        Text(LifePilotView.when(row.record.takenAt)).font(.subheadline).foregroundStyle(Theme.muted)
                    }
                    .swipeActions { Button("Sil", role: .destructive) { removing = row.record } }
                    .contextMenu { Button("Sil", systemImage: "trash", role: .destructive) { removing = row.record } }
                }
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Ölçüm ekle") } }
        .sheet(isPresented: $adding) { MeasurementSheet(model: model) }
        .confirmationDialog("Ölçüm silinsin mi?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { m in
            Button("Sil", role: .destructive) { model.removeMeasurement(m.id) }
        }
    }
}


struct LifeDrumsPage: View {
    @Bindable var model: LifePilotScreenModel

    let goal: Int?
    let setGoal: (Int) -> String?
    @State private var editing = false
    @State private var history = false
    @State private var goalOpen = false
    @State private var goalMinutes = 60
    @State private var problem: String?

    var body: some View {
        let minutes = model.shownPractice(.drums)?.minutes ?? 0
        List { Group {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text(minutes > 0 ? TodayText.duration(minutes) : model.shownPractice(.drums)?.done == true ? "Yapıldı" : model.words("Bugün kayıt yok", past: "Kayıt yok"))
                        .font(.system(.largeTitle, design: .rounded).weight(.bold)).monospacedDigit().contentTransition(.numericText())
                    if let goal { ProgressView(value: min(Double(minutes) / Double(max(goal, 1)), 1)).tint(Theme.area(.drums)) }
                    Button { withAnimation(Theme.spring) { _ = model.quickTap(.drums, on: model.screenDay) } } label: { Text("+15 dk").frame(maxWidth: .infinity) }
                        .buttonStyle(ThemePrimaryButtonStyle())
                }
                .padding(.vertical, 6)
            } footer: { if let week = model.shownPracticeWeek(.drums) { Text(model.words("Bu", past: "O") + " hafta \(week.activeDays) gün, \(TodayText.duration(week.minutes)).") } }
            DrumPiecesSection(model: model)
            Section {
                Button("Süreyi düzelt") { editing = true }
                Button("Geçmiş") { history = true }
                Button { goalOpen.toggle() } label: {
                    LabeledContent("Günlük hedef", value: goal.map { TodayText.duration($0) } ?? "Yok")
                }
                if goalOpen {
                    DurationField(title: "Hedef", minutes: $goalMinutes, range: 5...360, step: 5, startsOpen: true)
                    Button("Hedefi kaydet") { problem = setGoal(goalMinutes); if problem == nil { goalOpen = false } }
                }
                if let problem { Text(problem).foregroundStyle(Theme.warning) }
            }
            .foregroundStyle(Theme.text)
            Section("Son iki hafta") { TrainingCalendar(cells: model.practiceCalendar(.drums), showMinutes: true) }
        }.listRowBackground(Theme.card) }
        .themedList()
        .onAppear { goalMinutes = goal ?? 60 }
        .sheet(isPresented: $editing) { LifeAmountDetail(model: model, kind: .drums) }
        .sheet(isPresented: $history) { LifeHistorySheet(model: model, kind: .drums) }
    }
}
