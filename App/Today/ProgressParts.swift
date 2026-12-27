import SwiftUI
import Charts
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif


struct ProgressReadings {
    let today: LocalDay
    let studyMinutes: (LocalDay) -> Int?
    let drumsMinutes: (LocalDay) -> Int?
    let workout: (LocalDay) -> Bool
    let sleepMinutes: (LocalDay) -> Int?

    let correlation: (LocalDay) -> PlanCorrelation.Day
}


struct WeekChartCard: View {
    let readings: ProgressReadings
    @AppStorage("progress.chart") private var kindName = WeekSeries.Kind.study.rawValue
    @State private var back = 0

    private var kind: WeekSeries.Kind { WeekSeries.Kind(rawValue: kindName) ?? .study }
    private var slot: ThemePalette.Slot { kind == .study ? .tus : kind == .drums ? .drums : .sport }

    private func value(_ day: LocalDay) -> Int? {
        switch kind {
        case .study: return readings.studyMinutes(day)
        case .drums: return readings.drumsMinutes(day)
        case .workouts: return readings.workout(day) ? 1 : nil
        }
    }

    private static let names = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]

    var body: some View {
        let points = WeekSeries.week(containing: readings.today, weeksBack: back, value: value)
        let nights = WeekSeries.week(containing: readings.today, weeksBack: back, value: readings.sleepMinutes)
        VStack(alignment: .leading, spacing: 14) {
            Picker("Grafik", selection: $kindName) {
                ForEach(WeekSeries.Kind.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            HStack(alignment: .firstTextBaseline) {
                Text(total(points)).font(.system(.title, design: .rounded).weight(.bold)).monospacedDigit().foregroundStyle(Theme.text)
                Spacer()
                Button { back += 1 } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.accessibilityLabel("Önceki hafta")
                Text(back == 0 ? "Bu hafta" : back == 1 ? "Geçen hafta" : "\(back) hafta önce").font(.subheadline).foregroundStyle(Theme.muted)
                Button { back -= 1 } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                    .disabled(back == 0).accessibilityLabel("Sonraki hafta")
            }
            chart(points)
            Divider()
            if let average = WeekSeries.sleepAverage(nights) {
                LabeledContent("Ortalama uyku") {
                    Text(TodayText.duration(average.minutes) + " · \(average.nights) gece kayıtlı").foregroundStyle(Theme.areaText(.sleep)).monospacedDigit()
                }
            } else {
                LabeledContent("Ortalama uyku", value: "Kayıtlı gece yok")
            }
        }
        .foregroundStyle(Theme.text)
        .themeCard(padding: 18)
    }

    private func total(_ points: [WeekSeries.Point]) -> String {
        guard let sum = WeekSeries.total(points) else { return "Kayıt yok" }
        return kind.isCount ? "\(sum) antrenman" : TodayText.duration(sum)
    }

    private func chart(_ points: [WeekSeries.Point]) -> some View {
        Chart(Array(points.enumerated()), id: \.offset) { i, point in
            if let v = point.value {
                BarMark(x: .value("Gün", Self.names[i]), y: .value(kind.title, kind.isCount ? Double(v) : Double(v) / 60), width: .ratio(0.55))
                    .foregroundStyle(Theme.area(slot))
                    .cornerRadius(6)
                    .accessibilityValue(kind.isCount ? "\(v) antrenman" : TodayText.duration(v))
            }
        }
        .chartXScale(domain: Self.names)
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { mark in
                AxisGridLine().foregroundStyle(Theme.separator)
                AxisValueLabel {
                    if let v = mark.as(Double.self) { Text(kind.isCount ? "\(Int(v))" : LifeNumber.format(v, digits: 1) + " sa") }
                }
            }
        }
        .frame(height: 170)

        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}


struct CorrelationPage: View {
    let readings: ProgressReadings
    @State private var window = 30
    @State private var lag = PlanCorrelation.Lag.sameDay
    @State private var days: [LocalDay: PlanCorrelation.Day] = [:]
    @State private var last: LocalDay?

    var body: some View {
        List { Group {
            Section {
                Picker("Süre", selection: $window) { ForEach(PlanCorrelation.windows, id: \.self) { Text("\($0) gün").tag($0) } }.pickerStyle(.segmented)
                Picker("Gün", selection: $lag) { ForEach(PlanCorrelation.Lag.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
            } footer: { Text(PlanCorrelation.performanceDefinition) }
            if let last {
                ForEach(PlanCorrelation.Factor.allCases, id: \.self) { factor in
                    let outcome = PlanCorrelation.outcome(factor, lag: lag, window: window, through: last, days: days)
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(factor.title).font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                            Text(outcome.text(factor, lag)).font(.subheadline).foregroundStyle(Theme.text)
                            Text(factor.definition).font(.footnote).foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
            Section { Text(PlanCorrelation.disclaimer).foregroundStyle(Theme.muted) }
        }.listRowBackground(Theme.card) }
        .themedList()
        .navigationTitle("İlişkiler")
        .task(id: readings.today) {
            guard let yesterday = try? readings.today.adding(days: -1) else { return }
            var read: [LocalDay: PlanCorrelation.Day] = [:]

            for back in 0...(PlanCorrelation.windows.max() ?? 180) {
                if let d = try? yesterday.adding(days: -back) { read[d] = readings.correlation(d) }
                if back % 30 == 29 { await Task.yield() }
            }
            days = read
            last = yesterday
        }
    }
}
