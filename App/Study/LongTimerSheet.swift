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


struct LongTimerAsk: Identifiable, Equatable {

    let id: UUID
    let startedAt: Date
}





struct LongTimerSheet: View {
    let ask: LongTimerAsk
    let study: StudyPilotScreenModel

    let onContinue: (UUID) -> Void

    let onFinishNow: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var earlier = false
    @State private var end = Date()
    @State private var problem: String?
    @State private var saved: String?


    private var stands: Bool {
        guard let timer = study.openTimer else { return false }
        return timer.sessionID.rawValue == ask.id && timer.status == .running
    }

    var body: some View {
        NavigationStack {
            Form {
                if let saved {
                    Section { Text(saved) }
                    Section { Button("Tamam") { dismiss() } }
                } else if stands {
                    Section {
                        Text("Hâlâ çalışıyor musun, yoksa sayaç açık mı kaldı?")
                        Text("\(Self.clock(ask.startedAt))'de başladı. Cevap verene kadar saymaya devam eder.")
                            .font(.footnote).foregroundStyle(Theme.muted)
                    }
                    Section {
                        Button("Devam ediyorum") { if stands { onContinue(ask.id) }; dismiss() }
                        Button("Şimdi bitti") { dismiss(); onFinishNow(ask.id) }
                        Button("Daha önce bıraktım") { end = Self.middle(ask.startedAt); earlier = true }
                    }
                    if earlier {
                        Section("Ne zaman bıraktın?") {


                            if let range = Self.range(from: ask.startedAt) {
                                DatePicker("Bıraktığım saat", selection: $end, in: range,
                                           displayedComponents: Calendar.current.isDateInToday(ask.startedAt) ? [.hourAndMinute] : [.date, .hourAndMinute])
                                Button("Bu saatte bitir") { finish(at: end) }
                            } else {
                                Text("Cihazın saati sayacın başlangıcından önce görünüyor. Saati düzeltince ya da TUS ekranından bitirebilirsin; şimdi bir şey yazmadım.")
                                    .font(.footnote).foregroundStyle(Theme.muted)
                            }
                            if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.warning) }
                        }
                    }
                } else {
                    Section { Text("Bu sorunun sayacı artık çalışmıyor. Hiçbir şey yazılmadı.") }
                    Section { Button("Tamam") { dismiss() } }
                }
            }
            .navigationTitle("Sayaç 3 saattir açık")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }



    private func finish(at end: Date) {
        var done: (startedAt: Date, end: Date, minutes: Int)?
        let clock = PilotStudyClockSource.clock()
        let session = ask.id
        problem = study.clockEdit { done = try $0.finishTimerEarlier(.at(end), session: session, clock: clock, in: .current) }
        guard problem == nil, let done else { return }
        saved = "\(Self.clock(done.startedAt))'de başlamıştın. Bitiş \(Self.clock(done.end)) yazıldı, net \(TodayText.duration(done.minutes)). Yanlışsa TUS kayıtlarından düzeltebilirsin."
    }

    private static func clock(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }


    private static func range(from start: Date) -> ClosedRange<Date>? {
        let first = start.addingTimeInterval(60), now = Date()
        return first < now ? first...now : nil
    }


    private static func middle(_ start: Date) -> Date {
        max(start.addingTimeInterval(60), Date().addingTimeInterval(-3600))
    }
}
