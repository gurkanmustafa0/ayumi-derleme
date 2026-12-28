import SwiftUI
import SharedKernel
import CoachDomain




struct FixTimeSheet: View {
    enum Target: Identifiable {
        case fixed(CoachPilotState.BlockRecord, everyDay: Bool)
        case done(RecordID, title: String, start: Int, end: Int)

        case move(RecordID, title: String, start: Int, end: Int)
        var id: String {
            switch self {
            case .fixed(let b, _): return "f-\(b.id)"
            case .done(let id, _, _, _): return "d-\(id.rawValue)"
            case .move(let id, _, _, _): return "m-\(id.rawValue)"
            }
        }
    }

    @Bindable var model: TodayScreenModel
    let target: Target
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var start = 0
    @State private var end = 0
    @State private var loaded = false

    @State private var weekly = false

    @State private var byPrayer = false
    @State private var prayerLength = 45

    @State private var openDay: LocalDay?

    @State private var nudgeOn = true

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    if case .fixed = target {
                        TextField("Ad", text: $title)
                    } else if case .done(_, let name, _, _) = target {
                        Text(name).foregroundStyle(Theme.muted)
                    } else if case .move(_, let name, _, _) = target {
                        Text(name).foregroundStyle(Theme.muted)
                    }
                    if prayerShown {
                        LabeledContent("Başlangıç", value: "Öğle ezanı · bugün " + TodayText.clock(todayDhuhr))
                        Stepper("Süre: \(TodayText.duration(prayerLength))", value: $prayerLength, in: 5...240, step: 5)
                    } else {
                        MinutePicker(title: "Başlangıç", minute: $start, range: 0...(25 * 60 - length), startsOpen: true)
                    }
                    if prayerShown {
                        LabeledContent("Bitiş", value: TodayText.clock(todayDhuhr + prayerLength))
                    } else if case .move = target {
                        LabeledContent("Bitiş", value: TodayText.clock(start + length))
                    } else {
                        MinutePicker(title: "Bitiş", minute: $end, range: 0...(25 * 60))
                    }
                } footer: {
                    if case .move = target {
                        Text("Süresi aynı kalır; iş bu saate sabitlenir, öbür işler etrafına yerleşir.")
                    } else if case .fixed(_, true) = target {
                        Text("Bu her gün tekrarlanan bir sabit zaman; değişiklik her gün için geçerli olur.")
                    } else {
                        Text("Saati geçmiş olsa da düzeltebilirsin.")
                    }
                }
                if case .fixed(let b, let everyDay) = target {
                    Section {
                        if everyDay {
                            LabeledContent("Tekrar", value: TaskListView.daysText(b.weekdays ?? DailyRoutine.everyDay))
                        } else {
                            Toggle("Her \(weekdayName) tekrarla", isOn: $weekly)
                                .onChange(of: weekly) { _, on in if !on { byPrayer = false } }
                        }
                        Toggle("Öğle ezanına göre (İstanbul)", isOn: $byPrayer)
                            .disabled(!everyDay && !weekly)


                            .onChange(of: byPrayer) { _, on in
                                if on, b.prayer == nil { prayerLength = 30 }
                            }
                    } footer: {
                        if prayerShown {
                            Text("Her seferinde o günün İstanbul öğle ezanında başlar (cihazda hesaplanır; Diyanet saatinden 1–2 dakika farklı olabilir).")
                        } else if !everyDay {
                            Text("Ezana göre olması için önce haftalık tekrarı aç.")
                        }
                    }
                    Section {
                        Toggle("Başlangıçta bildirim", isOn: $nudgeOn)
                            .onChange(of: nudgeOn) { _, on in model.setFixedNudge(b.id, on: on) }
                    } footer: {
                        Text(everyDay ? "Bu cihazda; tekrarlandığı her gün için geçerli."
                                      : "Yalnız bu cihazda geçerli.")
                    }
                    Section {
                        Button("Bu sabit zamanı kaldır", role: .destructive) {
                            if model.removeFixed(b.id, everyDay: everyDay) { dismiss() }
                        }
                    }
                }

                if case .move(let id, _, _, _) = target {
                    Section {
                        Button("Bu işi bugünden sil", systemImage: "trash", role: .destructive) {
                            if model.removeTask(id) { dismiss() }
                        }
                    }
                }
                if let message = model.message {
                    Section { Text(message).foregroundStyle(Theme.warning) }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle(isMove ? "Saatini değiştir" : "Saati düzelt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { save() }.fontWeight(.semibold).disabled(!isMove && end <= start)
                }
            }
            .onAppear(perform: load)
        }
        .presentationDetents([.medium, .large])
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        model.message = nil
        switch target {
        case .fixed(let b, _):
            title = b.title; start = b.start; end = b.end
            byPrayer = b.prayer == CoachPilotState.BlockRecord.dhuhr
            prayerLength = max(5, min(240, (b.end - b.start + 2) / 5 * 5))
            openDay = model.day
            nudgeOn = model.fixedNudgeOn(b.id)
        case .done(_, _, let s, let e), .move(_, _, let s, let e): start = s; end = e
        }
    }


    private var prayerShown: Bool {
        guard byPrayer, case .fixed(_, let everyDay) = target else { return false }
        return everyDay || weekly
    }
    private var todayDhuhr: Int { model.day.map(PrayerTimes.istanbulDhuhr(on:)) ?? 13 * 60 }
    private var weekdayName: String {
        let names = ["pazartesi", "salı", "çarşamba", "perşembe", "cuma", "cumartesi", "pazar"]
        return model.day.map { names[$0.isoWeekday - 1] } ?? "hafta"
    }

    private var isMove: Bool { if case .move = target { return true } else { return false } }

    private var length: Int {
        if case .move(_, _, let s, let e) = target { return max(e - s, 0) } else { return 0 }
    }

    private func save() {
        let ok: Bool
        switch target {
        case .fixed(var b, let everyDay):
            let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { b.title = t }
            let prayer = prayerShown
            b.prayer = prayer ? CoachPilotState.BlockRecord.dhuhr : nil
            if prayer {
                b.start = todayDhuhr; b.end = todayDhuhr + prayerLength
            } else {
                b.start = start; b.end = end
            }
            if !everyDay && weekly {
                ok = openDay.map { model.makeFixedWeekly(b, from: $0) } ?? false
            } else {
                ok = model.saveFixed(b, everyDay: everyDay)
            }
        case .done(let id, _, _, _):
            ok = model.correctDone(id, start: start, end: end)
        case .move(let id, _, let s, _):

            ok = (start == s && !model.mealIDs.contains(id.rawValue)) || model.moveTask(id, start: start)
        }
        if ok { dismiss() }
    }
}
