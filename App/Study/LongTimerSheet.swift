import SwiftUI
#if canImport(StudyDomain)
import StudyDomain
#endif



enum LongTimerMemory {
    static let key = "study.longTimer.continued"

    static func continuedAt(_ session: UUID) -> TimeInterval? {
        guard let parts = UserDefaults.standard.string(forKey: key)?.split(separator: "|"), parts.count == 2,
              parts[0] == session.uuidString, let net = TimeInterval(parts[1]) else { return nil }
        return net
    }

    static func setContinued(_ session: UUID, at net: TimeInterval) {
        UserDefaults.standard.set(session.uuidString + "|" + String(net), forKey: key)
    }
}



struct LongTimerSheet: View {
    let study: StudyPilotScreenModel

    let onContinue: () -> Void

    let onFinishNow: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var earlier = false
    @State private var end = Date()
    @State private var problem: String?
    @State private var saved: String?

    var body: some View {
        NavigationStack {
            Form {
                if let saved {
                    Section { Text(saved) }
                    Section { Button("Tamam") { dismiss() } }
                } else if let timer = study.openTimer, timer.status == .running {
                    Section {
                        Text("Hâlâ çalışıyor musun, yoksa sayaç açık mı kaldı?")
                        Text("\(Self.clock(timer.startedAt))'de başladı. Cevap verene kadar saymaya devam eder.")
                            .font(.footnote).foregroundStyle(Theme.muted)
                    }
                    Section {
                        Button("Devam ediyorum") { onContinue(); dismiss() }
                        Button("Şimdi bitti") { dismiss(); onFinishNow() }
                        Button("Daha önce bıraktım") { end = Self.middle(timer.startedAt); earlier = true }
                    }
                    if earlier {
                        Section("Ne zaman bıraktın?") {
                            DatePicker("Bıraktığım saat", selection: $end, in: timer.startedAt...Date(),
                                       displayedComponents: Calendar.current.isDateInToday(timer.startedAt) ? [.hourAndMinute] : [.date, .hourAndMinute])
                            Button("Bu saatte bitir") { finish(at: end) }
                            if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.warning) }
                        }
                    }
                } else {
                    Section { Text("Sayaç artık çalışmıyor.") }
                    Section { Button("Tamam") { dismiss() } }
                }
            }
            .navigationTitle("Sayaç 3 saattir açık")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }



    private func finish(at end: Date) {
        var done: (startedAt: Date, minutes: Int)?
        let clock = PilotStudyClockSource.clock()
        problem = study.clockEdit { done = try $0.finishTimerEarlier(end: end, clock: clock, in: .current) }
        guard problem == nil, let done else { return }
        saved = "\(Self.clock(done.startedAt))'de başlamıştın. Bitiş \(Self.clock(end)) yazıldı, net \(TodayText.duration(done.minutes)). Yanlışsa TUS kayıtlarından düzeltebilirsin."
    }

    private static func clock(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }


    private static func middle(_ start: Date) -> Date {
        max(start.addingTimeInterval(60), Date().addingTimeInterval(-3600))
    }
}
