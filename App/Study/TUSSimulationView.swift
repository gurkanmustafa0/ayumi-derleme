import SwiftUI
#if canImport(StudyDomain)
import StudyDomain
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif
#if canImport(SharedKernel)
import SharedKernel
#endif



struct TUSSimulationView: View {

    let facts: StudySimulation.Facts?

    let measured: StudySimulation.Scenario
    let measuredNote: String
    let examText: String
    @State private var scenario: StudySimulation.Scenario?
    @AppStorage("tus.simulation") private var saved = ""

    private var s: StudySimulation.Scenario { scenario ?? (saved.data(using: .utf8).flatMap { try? JSONDecoder().decode(StudySimulation.Scenario.self, from: $0) }) ?? measured }
    private func set(_ change: (inout StudySimulation.Scenario) -> Void) {
        var next = s
        change(&next)
        scenario = next
        saved = (try? JSONEncoder().encode(next)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    var body: some View {
        List {
            if let facts {
                let result = StudySimulation.simulate(facts, s), now = StudySimulation.simulate(facts, measured)
                Section { answer(result, now) } header: { Text("Sınav: " + examText) }.listRowBackground(Theme.card)
                Section {
                    stepper("Staj/ders gününde", TodayText.duration(s.wardMinutes), s.wardMinutes, 0...960, 30) { v in set { $0.wardMinutes = v } }
                    stepper("Boş günde", TodayText.duration(s.freeMinutes), s.freeMinutes, 0...960, 30) { v in set { $0.freeMinutes = v } }
                    stepper("Haftada staj/ders günü", "\(s.wardDays) gün", s.wardDays, 0...7, 1) { v in set { $0.wardDays = v } }
                    stepper("Yılda çalışılmayan gün", "\(s.offPerYear) gün", s.offPerYear, 0...340, 5) { v in set { $0.offPerYear = v } }
                    stepper("Tekrarlara ayrılan", "%\(s.reviewShare)", s.reviewShare, 0...60, 5) { v in set { $0.reviewShare = v } }
                    stepper("Sonraki turların uzunluğu", "ilk turun %\(s.laterTour) kadarı", s.laterTour, 20...100, 10) { v in set { $0.laterTour = v } }
                    if s != measured { Button("Şimdiki temponla başla") { scenario = measured; saved = "" } }
                } header: { Text("Dene") } footer: { Text(measuredNote + " Burada değiştirdiğin hiçbir şey planını, hedefini ya da kayıtlarını değiştirmez.") }
                    .listRowBackground(Theme.card)
                Section("Kitaplar") {
                    ForEach(result.books) { b in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(b.title)
                            Text(range(b.early, b.late)).font(.footnote).foregroundStyle(Theme.muted)
                        }.accessibilityElement(children: .combine)
                    }
                    if result.books.isEmpty { Text(unknown > 0 ? "Bilgisi tam olan kitap yok; eksikler aşağıda." : "Bitmemiş kitap görünmüyor.").foregroundStyle(Theme.muted) }
                }.listRowBackground(Theme.card)
                let gaps = facts.books.filter { !$0.assumed.isEmpty || !$0.missing.isEmpty }
                if !gaps.isEmpty || facts.reviewShare == nil {
                    Section {
                        ForEach(gaps) { b in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(b.title)
                                if !b.missing.isEmpty { Text("Hesaba katılamadı: " + b.missing.joined(separator: ", ")).font(.footnote).foregroundStyle(Theme.warning) }
                                if !b.assumed.isEmpty { Text("Varsayım: " + b.assumed.joined(separator: ", ")).font(.footnote).foregroundStyle(Theme.muted) }
                            }
                        }
                        if facts.reviewShare == nil { Text("Tekrarlara ayırdığın pay henüz ölçülemiyor; %20 varsaydım.").font(.footnote).foregroundStyle(Theme.muted) }
                    } header: { Text("Belirsiz olanlar") } footer: { Text("Eksikler tamamlandıkça tarih aralığı daralır.") }.listRowBackground(Theme.card)
                }
            } else {
                ContentUnavailableView("Simülasyon için veri yok", systemImage: "chart.line.uptrend.xyaxis",
                                       description: Text("En az bir kitabın sayfa sayısı, kalan videosu ya da soru sayısı gerekiyor; sınav günü de ileride olmalı."))
            }
        }
        .themedList()
    }

    private var unknown: Int { facts?.books.filter { !$0.missing.isEmpty }.count ?? 0 }


    private func verdict(_ r: StudySimulation.Result) -> String {
        if r.onTrack == false { return "Bu tempoyla ilk tur sınava yetişmiyor." }
        if unknown > 0 { return "Kesin değil: \(unknown) kitap hesaba tam katılamadı." }
        return r.onTrack == true ? "Bu tempoyla ilk tur sınavdan önce biter." : "Sınırda: hızına göre yetişebilir de yetişmeyebilir de."
    }

    @ViewBuilder private func answer(_ r: StudySimulation.Result, _ now: StudySimulation.Result) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verdict(r))
                .font(.headline).foregroundStyle(r.onTrack == false ? Theme.warning : Theme.text)
            Text((unknown > 0 ? "Bilinen kitaplarla ilk tur: " : "İlk tur: ") + range(r.firstEarly, r.firstLate)).font(.subheadline)
        }
        LabeledContent(unknown > 0 ? "Bilinen kitaplarla tur" : "Sınava kadar tur", value: "\(tours(r.toursLow))–\(tours(r.toursHigh))")
        if s != measured { LabeledContent("Şimdiki temponla", value: "\(tours(now.toursLow))–\(tours(now.toursHigh)) tur").foregroundStyle(Theme.muted) }
        LabeledContent("Çalışılacak gün", value: "\(r.studyDays)")
        if let need = r.neededPerDay { LabeledContent("İlk tur için günde en az", value: TodayText.duration(need)) }
        if let facts, facts.backlog >= 5 {
            LabeledContent("Biriken \(TodayText.duration(Int(facts.backlog))) tekrar", value: r.backlogDone.map { "\(day($0)) civarı biter" } ?? "sınava kadar bitmiyor")
        }
    }

    private func stepper(_ title: String, _ value: String, _ now: Int, _ bounds: ClosedRange<Int>, _ step: Int, _ set: @escaping (Int) -> Void) -> some View {
        Stepper(value: Binding(get: { min(max(now, bounds.lowerBound), bounds.upperBound) }, set: set), in: bounds, step: step) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(value).font(.footnote).foregroundStyle(Theme.muted).monospacedDigit()
            }
        }
        .accessibilityValue(value)
    }

    private func tours(_ x: Double) -> String { String(format: "%.1f", x).replacingOccurrences(of: ".", with: ",") }
    private func day(_ d: LocalDay) -> String { TUSNames.fullDay(d, today: facts?.today) }
    private func month(_ d: LocalDay) -> String {
        let names = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]
        return "\(names[d.month - 1]) \(d.year)"
    }

    private func range(_ a: LocalDay?, _ b: LocalDay?) -> String {
        guard let a else { return "sınavdan önce bitmiyor" }
        guard let b else { return "en erken \(month(a)); yavaş giderse sınava yetişmiyor" }
        if a == b { return a == facts?.today ? "bitti" : day(a) }
        if let today = facts?.today, b.days(since: today) <= 60 { return "\(day(a)) – \(day(b))" }
        return month(a) == month(b) ? "\(month(a)) civarı" : "\(month(a)) – \(month(b))"
    }
}
