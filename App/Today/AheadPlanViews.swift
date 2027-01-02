import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif








struct AheadPlanSection: View {
    let plans: TodayScreenModel
    let day: LocalDay

    var lifeEventIDs: [UUID] = []
    @State private var editing: AheadEdit?

    @State private var calendarEvents: [FutureDayCalendar.ReadEvent] = []
    #if canImport(EventKit)
    @Environment(CalendarLink.self) private var link: CalendarLink?
    #endif

    struct AheadEdit: Identifiable {

        let rowID: UUID?
        var id: String { rowID?.uuidString ?? "new" }
    }

    var body: some View {
        let rows: [AheadPlan.Row] = plans.aheadRows(on: day)
        VStack(alignment: .leading, spacing: 8) {
            Label("Planlanan", systemImage: "calendar.badge.plus").font(.subheadline.weight(.semibold))
            if rows.isEmpty {
                Text("Bu gün için henüz plan yok.").font(.subheadline).foregroundStyle(Theme.muted)
            }
            ForEach(rows, id: \.id) { row in rowView(row) }
            #if canImport(EventKit)
            let lines: [FutureDayCalendar.Line] = FutureDayCalendar.lines(calendarEvents, day: day, rows: rows,
                                                                          lifeEventIDs: lifeEventIDs,
                                                                          timeZone: plans.timeZone)
            AheadCalendarLines(lines: lines)
            #endif
            Button { editing = AheadEdit(rowID: nil) } label: {
                Label("Plan ekle", systemImage: "plus")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            Text("Planlanan iş yapılmış sayılmaz; o gün Bugün'de işaretlersin. TUS süresi öneridir: günün hedefi o gün planı onaylayınca oluşur. Takvime yalnız sen “Takvime yaz” dersen yazılır.")
                .font(.caption).foregroundStyle(Theme.muted)
            #if canImport(EventKit)
            if let message = link?.message {
                Text(message).font(.footnote).foregroundStyle(Theme.muted)
            }
            #endif
        }
        .sheet(item: $editing) { e in
            AheadItemSheet(plans: plans, day: day, rowID: e.rowID)
        }
        #if canImport(EventKit)

        .task(id: readID) { readCalendar() }
        #endif
    }

    #if canImport(EventKit)
    private var readID: String {
        let read: String = link?.lastRead.map { String($0.timeIntervalSince1970) } ?? "-"
        return day.description + "|" + read
    }

    private func readCalendar() {
        guard let link, let today = plans.day else {
            calendarEvents = []
            return
        }
        calendarEvents = link.events(onFutureDay: day, today: today)
    }


    private func calendarItem(_ row: AheadPlan.Row) -> CalendarWriteItem? {
        guard let state = plans.state, let today = plans.day else { return nil }
        return state.aheadCalendarItem(row.id, on: day, today: today, timeZone: plans.timeZone)
    }
    #endif

    @ViewBuilder private func rowView(_ row: AheadPlan.Row) -> some View {
        let line: String = Self.line(row)
        if row.editable {
            HStack(alignment: .top, spacing: 4) {
                Button { editing = AheadEdit(rowID: row.id) } label: {
                    HStack {
                        Text(line).font(.subheadline).foregroundStyle(Theme.text)
                        Spacer()
                        Image(systemName: "square.and.pencil").foregroundStyle(Theme.muted)
                    }
                    .frame(minHeight: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityHint("Düzenle veya sil")
                #if canImport(EventKit)
                AheadCalendarMenu(item: calendarItem(row), key: CoachPilotState.aheadCalendarKey(row.id, on: day))
                    .buttonStyle(.borderless)
                #endif
            }
        } else {
            Text(line + " · bu gün için kayıtlı").font(.subheadline).foregroundStyle(Theme.muted)
        }
    }

    static func line(_ row: AheadPlan.Row) -> String {
        let length: String = TodayText.duration(row.minutes)
        let study: String = row.isStudy ? " (öneri)" : ""
        guard let start = row.start else { return row.title + " · " + length + study }
        let range: String = TodayText.clock(start) + "–" + TodayText.clock(start + row.minutes)
        return range + " " + row.title + study
    }
}

struct AheadItemSheet: View {
    let plans: TodayScreenModel
    let day: LocalDay

    let rowID: UUID?

    @Environment(\.dismiss) private var dismiss
    @State private var kind: AheadPlan.Kind = .tus
    @State private var title = ""

    @State private var minutes: Int?
    @State private var timed = false
    @State private var time = Date()
    @State private var problem: String?
    @State private var confirmRemove = false
    @State private var loaded = false
    #if canImport(EventKit)
    @Environment(CalendarLink.self) private var link: CalendarLink?
    #endif

    static let lengths: [Int] = [15, 20, 30, 45, 60, 90, 120, 150, 180, 240, 300, 360, 480, 600, 720]

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    Picker("Tür", selection: $kind) {
                        ForEach(AheadPlan.Kind.allCases, id: \.self) { k in Text(k.title).tag(k) }
                    }
                    TextField(kind.title, text: $title)
                }
                Section {
                    Picker(kind == .tus ? "Önerilen süre" : "Süre", selection: $minutes) {
                        Text("Seç").tag(Int?.none)
                        ForEach(Self.lengths, id: \.self) { m in Text(TodayText.duration(m)).tag(Int?.some(m)) }
                    }
                    Toggle("Saati belli", isOn: $timed)
                    if timed {
                        DatePicker("Saat", selection: $time, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    Text(footer)
                }
                if let item {
                    let warnings: [String] = plans.aheadWarnings(item, on: day, editing: rowID)
                    if !warnings.isEmpty {
                        Section {
                            ForEach(warnings, id: \.self) { w in
                                Label(w, systemImage: "exclamationmark.triangle").font(.footnote)
                            }
                        }
                    }
                }
                if let problem {
                    Section { Text(problem).foregroundStyle(Theme.warning) }
                }
                if rowID != nil {
                    Section {
                        Button("Planı sil", role: .destructive) { confirmRemove = true }
                    } footer: {
                        if writtenKey != nil {
                            Text("Ayumi takvimine yazılmıştı. Saati değiştirirsen listedeki takvim düğmesiyle güncellersin; kendiliğinden değişmez.")
                        }
                    }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle(DaySheet.title(day))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { save() }.disabled(item == nil)
                }
            }
            .confirmationDialog(writtenKey == nil ? "Bu plan silinsin mi?" : "Bu plan Ayumi takvimine yazılmıştı",
                                isPresented: $confirmRemove, titleVisibility: .visible) {
                if let key = writtenKey {
                    Button("Planı ve takvimdeki kaydı sil", role: .destructive) { removeWithEvent(key) }
                    Button("Yalnız planı sil (takvimde kalsın)") { remove() }
                } else {
                    Button("Sil", role: .destructive) { remove() }
                }
            } message: {
                if writtenKey != nil {
                    Text("Takvimden yalnız uygulamanın yazdığı bu kayıt kaldırılır; başka kayıtlarına dokunulmaz.")
                }
            }
            .onAppear(perform: load)
            .onChange(of: kind) { old, new in kindChanged(from: old, to: new) }
        }
    }

    private var footer: String {
        if kind == .tus {
            return "Bu süre şimdilik öneri. O günün planını onayladığında günün TUS hedefi olur; onaylamazsan hedef konmaz."
        }
        if kind == .internship || kind == .appointment {
            return "Saati belli staj ve randevu o günün sabit zamanı olur."
        }
        return "Saat verirsen planlayıcı işi o saatte tutar."
    }


    private var item: AheadPlan.Item? {
        guard let minutes else { return nil }
        let start: Int? = timed ? Self.minute(of: time) : nil
        return AheadPlan.Item(kind: kind, title: title, minutes: minutes, start: start)
    }


    static func minute(of date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let m: Int = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        return m < MinuteRange.rolloverMinute ? m + 24 * 60 : m
    }

    static func date(atMinute minute: Int) -> Date {
        let m: Int = minute % (24 * 60)
        let start: Date = Calendar.current.startOfDay(for: Date())
        return start.addingTimeInterval(TimeInterval(m * 60))
    }



    static func defaultMinutes(_ kind: AheadPlan.Kind) -> Int? {

        kind.defaultMinutes
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let rowID, let existing = plans.aheadItem(rowID, on: day) else {
            minutes = Self.defaultMinutes(kind)
            return
        }
        kind = existing.kind
        title = existing.title == existing.kind.title ? "" : existing.title
        minutes = existing.minutes
        if let s = existing.start {
            timed = true
            time = Self.date(atMinute: s)
        }
    }

    private func kindChanged(from old: AheadPlan.Kind, to new: AheadPlan.Kind) {
        guard loaded else { return }

        if minutes == nil || minutes == Self.defaultMinutes(old) { minutes = Self.defaultMinutes(new) }
    }

    private func save() {
        guard let item else { return }
        let saved: Bool
        if let rowID {





            let state: AheadPlan.CalendarState = kindChanges ? calendarState(rowID) : .free
            saved = plans.updateAhead(rowID, to: item, on: day) { _ in state }
        } else {
            saved = plans.addAhead(item, on: day)
        }
        if saved {
            dismiss()
        } else if let message = plans.message {
            problem = message
        } else {
            problem = rowID == nil ? "Bu iş o gün zaten planlı." : "Değişiklik yok."
        }
    }


    private var kindChanges: Bool {
        guard let rowID, let stored = plans.aheadItem(rowID, on: day) else { return false }
        return stored.kind != kind
    }



    private func calendarState(_ id: UUID) -> AheadPlan.CalendarState {
        #if canImport(EventKit)
        guard let link else { return .cannotVerify }
        return FutureDayCalendar.lineState(id, on: day, map: link.written) { link.aheadLookup($0) }
        #else
        return .cannotVerify
        #endif
    }



    private var writtenKey: String? {
        #if canImport(EventKit)
        guard let rowID, let link else { return nil }
        return FutureDayCalendar.removalKey(rowID, on: day, map: link.written)
        #else
        return nil
        #endif
    }




    private func removeWithEvent(_ key: String) {
        #if canImport(EventKit)
        guard let link, let rowID else { return }
        Task { @MainActor in
            await link.remove(key)
            guard !link.isWritten(key) else {
                problem = link.message ?? "Takvimden kaldırılamadı; plan silinmedi."
                return
            }
            if plans.removeAhead(rowID, on: day) {
                dismiss()
            } else {
                problem = plans.message ?? "Takvim kaydı kaldırıldı; plan silinemedi."
            }
        }
        #endif
    }

    private func remove() {
        guard let rowID else { return }
        if plans.removeAhead(rowID, on: day) {
            dismiss()
        } else {
            problem = plans.message ?? "Silinemedi."
        }
    }
}
