import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif



struct PracticeCard: View {
    @Bindable var model: LifePilotScreenModel

    var body: some View {
        LifeCard {


            ForEach(Self.shown, id: \.self) { activity in
                if activity != Self.shown.first { Divider() }
                row(activity)
            }
            Text("Çaldığın süreyi +15 / +30 ile ekle. Yanlış eklediysen ⋯ menüsünden bugünü temizle.")
                .font(.caption).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    static let shown: [LifePilotState.Activity] = [.drums]

    static func name(_ a: LifePilotState.Activity) -> String { a == .drums ? "Bateri" : "İngilizce" }
    static func icon(_ a: LifePilotState.Activity) -> String { a == .drums ? "music.quarternote.3" : "character.book.closed" }

    private func row(_ activity: LifePilotState.Activity) -> some View {
        let today = model.shownPractice(activity)
        let week = model.shownPracticeWeek(activity)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                LifeSectionTitle(Self.name(activity), systemImage: Self.icon(activity))
                Spacer()
                if today != nil {
                    Menu {
                        Button(role: .destructive) { model.clearPractice(activity, on: model.screenDay) } label: {
                            Label(model.words("Bugünü temizle", past: "O günü temizle"), systemImage: "arrow.uturn.backward")
                        }
                    } label: { Image(systemName: "ellipsis.circle").font(.title3) }
                    .accessibilityLabel("\(Self.name(activity)) seçenekleri")
                }
            }
            Text(Self.summary(today: today, week: week, past: model.isPast)).font(.subheadline).foregroundStyle(Theme.muted)
            ViewThatFits(in: .horizontal) {
                HStack { buttons(activity, today: today) }
                VStack(alignment: .leading) { buttons(activity, today: today) }
            }
            TrainingCalendar(cells: model.practiceCalendar(activity), showMinutes: true)
        }
    }

    @ViewBuilder private func buttons(_ activity: LifePilotState.Activity, today: LifePilotState.PracticeRecord?) -> some View {
        Button("+15 dk") { model.addPractice(15, activity, on: model.screenDay) }.buttonStyle(.bordered)
        Button("+30 dk") { model.addPractice(30, activity, on: model.screenDay) }.buttonStyle(.bordered)
    }

    static func summary(today: LifePilotState.PracticeRecord?, week: LifePilotState.PracticeWeek?, past: Bool = false) -> String {
        var parts: [String] = []
        if let today, today.minutes > 0 { parts.append((past ? "" : "Bugün ") + "\(today.minutes) dk") }
        else if today?.done == true { parts.append(past ? "Yapıldı" : "Bugün yapıldı") }
        else { parts.append(past ? "Kayıt yok" : "Bugün henüz yok") }
        if let week { parts.append((past ? "o" : "bu") + " hafta \(week.activeDays) gün" + (week.minutes > 0 ? ", \(week.minutes) dk" : "")) }
        return parts.joined(separator: " · ")
    }
}



struct RemindersCard: View {
    @Bindable var model: LifePilotScreenModel
    @State private var editor: ReminderDraft?
    @State private var showAll = false

    var body: some View {
        LifeCard {
            HStack {
                LifeSectionTitle("Hatırlatıcılar", systemImage: "bell")
                Spacer()
                Button { editor = ReminderDraft() } label: { Label("Ekle", systemImage: "plus") }
                    .buttonStyle(ThemePrimaryButtonStyle())
            }
            let open = model.openReminders
            if open.isEmpty {
                Text("Araç muayenesi, sigorta, kombi bakımı, fatura ya da abonelik gibi şeyleri ekle; tarihi gelince burada üstte görünür. Bildirim gönderilmez.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(open.prefix(showAll ? open.count : 5)), id: \.id) { r in
                        row(r)
                        Divider()
                    }
                }
                if open.count > 5 {
                    Button(showAll ? "Daha az göster" : "Tümünü göster (\(open.count))") { showAll.toggle() }
                        .buttonStyle(.borderless)
                }
                if let total = model.state?.monthlySubscriptionTotal, total > 0 {
                    Text("Abonelikler aylık yaklaşık \(LifeNumber.format(total, digits: 0)) TL.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            }
        }
        .sheet(item: $editor) { draft in ReminderSheet(model: model, draft: draft) }
    }

    private func row(_ r: LifePilotState.ReminderRecord) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: Self.icon(r.area))
                .foregroundStyle(model.isOverdue(r) ? Theme.warning : Theme.accent)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.title)
                Text(detail(r)).font(.subheadline)
                    .foregroundStyle(model.isOverdue(r) ? Theme.warning : Color.secondary)
            }
            Spacer()
            Button { model.completeReminder(r.id) } label: {
                Image(systemName: "checkmark.circle").font(.title3)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Yapıldı: \(r.title)")
            Menu {
                Button { model.completeReminder(r.id) } label: { Label("Yapıldı", systemImage: "checkmark") }
                Button { editor = ReminderDraft(r) } label: { Label("Düzenle", systemImage: "pencil") }
                #if canImport(EventKit)
                CalendarMenuButtons(item: CalendarLink.item(for: r))
                #endif
                Button(role: .destructive) { model.removeReminder(r.id) } label: { Label("Sil", systemImage: "trash") }
            } label: { Image(systemName: "ellipsis.circle").font(.title3) }
            .accessibilityLabel("Hatırlatıcı seçenekleri")
        }
        .padding(.vertical, 8)
    }

    private func detail(_ r: LifePilotState.ReminderRecord) -> String {

        var parts = [r.dueDay.map { Self.dueText($0) + (model.isOverdue(r) ? " · tarihi geçti" : model.isDueSoon(r) ? " · yaklaşıyor" : "") } ?? "son günü yok"]
        if let t = r.dueTime { parts[0] += " " + t }
        if let text = Self.repeatDescription(r) { parts.append(text) }
        if let e = r.endDay { parts.append("en geç " + Self.dueText(e)) }
        if let a = r.amount { parts.append("\(LifeNumber.format(a, digits: 2)) TL") }


        if let from = r.fromDay { parts[0] = r.dueDay == nil ? "en erken " + Self.dueText(from) + " · son günü yok" : Self.dueText(from) + " – " + parts[0] }
        if let m = r.minutes { parts.append("\(m) dk") }
        if r.priority == 1 { parts.append("önemli") } else if r.priority == 3 { parts.append("düşük öncelik") }
        if let place = r.place { parts.append(place) }
        if let p = r.plannedDay { parts.append("konduğu gün " + Self.dueText(p) + (r.plannedStart.map { " " + $0 } ?? "")) }
        else if r.fromDay != nil || r.dueDay == nil { parts.append("henüz bir güne konmadı") }
        return parts.joined(separator: " · ")
    }

    static func icon(_ a: LifePilotState.Area) -> String {
        switch a {
        case .vehicle: return "car"
        case .home: return "house"
        case .budget: return "turkishlirasign.circle"
        case .subscription: return "repeat.circle"
        case .other: return "bell"
        }
    }

    static func areaName(_ a: LifePilotState.Area) -> String {
        switch a {
        case .vehicle: return "Araç"
        case .home: return "Ev"
        case .budget: return "Bütçe"
        case .subscription: return "Abonelik"
        case .other: return "Diğer"
        }
    }

    static func repeatText(_ months: Int) -> String {
        switch months {
        case 1: return "her ay"
        case 12: return "her yıl"
        default: return "\(months) ayda bir"
        }
    }


    static func repeatDescription(_ r: LifePilotState.ReminderRecord) -> String? {
        if let m = r.repeatMonths { return repeatText(m) }
        guard let n = r.repeatEvery, let unit = r.repeatUnit else { return nil }
        if unit == .month, n == 1, r.anchorDay == 31 { return "her ayın son günü" }
        return unitPhrase(n, unit)
    }

    static func unitPhrase(_ n: Int, _ unit: LifePilotState.RepeatUnit) -> String {
        switch (unit, n) {
        case (.day, 1): return "her gün"
        case (.week, 1): return "her hafta"
        case (.month, 1): return "her ay"
        case (.year, 1): return "her yıl"
        case (.day, _): return "\(n) günde bir"
        case (.week, _): return "\(n) haftada bir"
        case (.month, _): return "\(n) ayda bir"
        case (.year, _): return "\(n) yılda bir"
        }
    }

    static func unitName(_ unit: LifePilotState.RepeatUnit) -> String {
        switch unit {
        case .day: return "gün"
        case .week: return "hafta"
        case .month: return "ay"
        case .year: return "yıl"
        }
    }

    static func dueText(_ day: String) -> String {
        guard let date = ReminderDraft.date(day) else { return day }
        return date.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "tr_TR")))
    }
}

struct ReminderDraft: Identifiable {
    let id = UUID()
    var reminderID: UUID?
    var area: LifePilotState.Area = .vehicle
    var title = ""
    var due = Date()

    var undated = false

    var repeatEvery: Int? = nil
    var repeatUnit: LifePilotState.RepeatUnit? = nil
    var monthEnd = false
    var hasTime = false
    var time = ReminderDraft.defaultTime
    var hasEnd = false
    var end = Date()
    var amount: Double?


    var hasWindow = false
    var from = Date()
    var hasMinutes = false
    var minutes = 60
    var priority = 2
    var place = ""
    var note = ""

    var plannedDay: String?
    var plannedStart: String?

    var previous: LifePilotState.ReminderRecord?

    init() {}

    init(_ r: LifePilotState.ReminderRecord) {
        reminderID = r.id
        area = r.area
        title = r.title
        due = r.dueDay.flatMap(Self.date) ?? Date()
        undated = r.dueDay == nil
        if let months = r.repeatMonths {
            repeatEvery = months % 12 == 0 ? months / 12 : months
            repeatUnit = months % 12 == 0 ? .year : .month
        } else {
            repeatEvery = r.repeatEvery
            repeatUnit = r.repeatUnit
        }

        monthEnd = r.anchorDay == 31 && (r.repeatUnit == .month || r.repeatUnit == .year)
        previous = r
        if let t = r.dueTime, let date = Self.time(t) { hasTime = true; time = date }
        if let e = r.endDay, let date = Self.date(e) { hasEnd = true; end = date }
        amount = r.amount
        if let f = r.fromDay, let date = Self.date(f) { hasWindow = true; from = date }
        if let m = r.minutes { hasMinutes = true; minutes = m }
        priority = r.priority ?? 2
        place = r.place ?? ""
        note = r.note ?? ""
        plannedDay = r.plannedDay
        plannedStart = r.plannedStart
    }

    static var defaultTime: Date {
        Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
    }

    static func time(_ text: String) -> Date? {
        let p = text.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2 else { return nil }
        return Calendar.current.date(bySettingHour: p[0], minute: p[1], second: 0, of: Date())
    }

    static func timeText(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }


    static func date(_ day: String) -> Date? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        var c = DateComponents(); c.year = p[0]; c.month = p[1]; c.day = p[2]; c.hour = 12
        return Calendar(identifier: .gregorian).date(from: c)
    }
}

struct ReminderSheet: View {
    @Bindable var model: LifePilotScreenModel
    @State var draft: ReminderDraft
    @State private var problem: String?
    @State private var customOpen = false
    @Environment(\.dismiss) private var dismiss

    private static let presets: [(title: String, every: Int, unit: LifePilotState.RepeatUnit)] = [
        ("Her ay", 1, .month), ("3 ayda bir", 3, .month), ("6 ayda bir", 6, .month), ("Her yıl", 1, .year),
    ]

    private func setRepeat(months: Int?) {
        guard let months else { draft.repeatEvery = nil; draft.repeatUnit = nil; draft.hasEnd = false; return }
        if months % 12 == 0 { draft.repeatEvery = months / 12; draft.repeatUnit = .year }
        else { draft.repeatEvery = months; draft.repeatUnit = .month }
    }

    private var selectedChip: String {
        guard let n = draft.repeatEvery, let unit = draft.repeatUnit else { return "Bir kez" }
        if customOpen { return "Özel" }
        return Self.presets.first { $0.every == n && $0.unit == unit }?.title ?? "Özel"
    }

    private func pickChip(_ title: String) {
        switch title {
        case "Bir kez":
            customOpen = false
            setRepeat(months: nil)
        case "Özel":
            customOpen = true
            if draft.repeatEvery == nil { draft.repeatEvery = 2; draft.repeatUnit = .week }
        default:
            customOpen = false
            if let p = Self.presets.first(where: { $0.title == title }) { draft.repeatEvery = p.every; draft.repeatUnit = p.unit }
        }
    }

    private var customRepeat: some View {
        let unit = draft.repeatUnit ?? .week
        return VStack(alignment: .leading, spacing: 8) {
            NumberField(title: "Her", unit: RemindersCard.unitName(unit),
                        value: Binding(get: { draft.repeatEvery ?? 1 }, set: { draft.repeatEvery = $0 }), range: unit.allowedEvery)
            Picker("Birim", selection: Binding(get: { draft.repeatUnit ?? .week }, set: { newUnit in
                draft.repeatUnit = newUnit
                let range = newUnit.allowedEvery
                draft.repeatEvery = min(max(draft.repeatEvery ?? 1, range.lowerBound), range.upperBound)
            })) {
                ForEach(LifePilotState.RepeatUnit.allCases, id: \.self) { Text(RemindersCard.unitName($0).capitalized).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    static func suggestions(_ area: LifePilotState.Area) -> [String] {
        switch area {
        case .vehicle: return ["Muayene", "Trafik sigortası", "Kasko", "Yağ bakımı", "Lastik değişimi", "MTV"]
        case .home: return ["Kira", "Elektrik faturası", "Doğalgaz faturası", "Su faturası", "İnternet", "Kombi bakımı", "Aidat"]
        case .budget: return ["Kredi kartı", "Birikim", "Kredi taksiti", "Aylık bütçe kontrolü"]
        case .subscription: return ["Telefon hattı", "Müzik", "Dizi/film", "Bulut depolama", "Spor salonu"]
        case .other: return ["Doktor randevusu", "Doğum günü", "Belge yenileme"]
        }
    }

    static func defaultRepeat(_ title: String) -> Int? {
        switch title {
        case "Muayene": return nil
        case "Trafik sigortası", "Kasko", "MTV", "Kombi bakımı", "Bulut depolama": return 12
        case "Yağ bakımı", "Lastik değişimi": return 6
        case "Kira", "Elektrik faturası", "Doğalgaz faturası", "Su faturası", "İnternet", "Aidat", "Kredi kartı", "Birikim",
             "Kredi taksiti", "Aylık bütçe kontrolü", "Telefon hattı", "Müzik", "Dizi/film", "Spor salonu": return 1
        default: return nil
        }
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                Section("Alan") {
                    ChoiceChips(options: LifePilotState.Area.allCases.map { QuickOption(title: RemindersCard.areaName($0), systemImage: RemindersCard.icon($0)) },
                                selected: RemindersCard.areaName(draft.area)) { picked in
                        if let a = LifePilotState.Area.allCases.first(where: { RemindersCard.areaName($0) == picked }) { draft.area = a }
                    }
                }
                Section("Ne?") {
                    ChoiceChips(options: Self.suggestions(draft.area).map { QuickOption(title: $0) }, selected: draft.title) { picked in
                        draft.title = picked


                        if draft.reminderID == nil, !draft.undated { setRepeat(months: Self.defaultRepeat(picked)); customOpen = false }
                    }
                    OptionalTextEntry(title: "Kendi adını yaz", prompt: "Örn. Pasaport yenileme", text: $draft.title)
                }
                Section {
                    Toggle("Son günü yok", isOn: Binding(get: { draft.undated }, set: { on in
                        draft.undated = on
                        if on { draft.hasTime = false; draft.hasEnd = false; draft.monthEnd = false; customOpen = false; setRepeat(months: nil) }
                    }))
                    if !draft.undated {
                    DatePicker("Tarih", selection: $draft.due, displayedComponents: .date)
                    Toggle("Saat de ekle", isOn: $draft.hasTime)
                    if draft.hasTime {
                        DatePicker("Saat", selection: $draft.time, displayedComponents: .hourAndMinute)
                    }
                    }
                    if !draft.undated {
                    ChoiceChips(options: (["Bir kez"] + Self.presets.map(\.title) + ["Özel"]).map { QuickOption(title: $0) },
                                selected: selectedChip) { pickChip($0) }
                    }
                    if customOpen && draft.repeatEvery != nil { customRepeat }
                    if draft.repeatUnit == .month || draft.repeatUnit == .year {
                        Toggle("Hep ayın son günü", isOn: $draft.monthEnd)
                    }
                    if draft.repeatEvery != nil {
                        Toggle("Bitiş tarihi koy", isOn: $draft.hasEnd)
                        if draft.hasEnd {
                            DatePicker("Son tarih", selection: $draft.end, in: draft.due..., displayedComponents: .date)
                        }
                    }
                    AmountField(title: "Tutar (isteğe bağlı)", unit: "TL", value: $draft.amount,
                                range: 0...LifePilotState.maximumAmount)
                } header: {
                    Text("Ne zaman?")
                } footer: {
                    Text("Tekrarlayan hatırlatıcı \"yapıldı\" deyince bir sonraki tarihe geçer; ayın 31'i gibi günler kısa aylarda ayın son gününe kayar, sonra yerine döner. Son tarihten sonrası eklenmez. Bildirim tarihin gününde seçtiğin saatte, saat seçmediysen 09:00'da gelir (bu cihazda Bildirimler açık olmalı; günlük sınır ve sessiz saatler geçerli).")
                }
                if draft.repeatEvery == nil {
                    Section {
                        Toggle(draft.undated ? "Belli bir günden önce yapılamaz" : "İki tarih arasında yapılacak", isOn: $draft.hasWindow)
                        if draft.hasWindow {
                            if draft.undated {
                                DatePicker("En erken", selection: $draft.from, displayedComponents: .date)
                            } else {
                                DatePicker("İlk gün", selection: $draft.from, in: ...draft.due, displayedComponents: .date)
                            }
                        }
                        Toggle("Süresi belli", isOn: $draft.hasMinutes)
                        if draft.hasMinutes {
                            DurationField(title: "Süre", minutes: $draft.minutes, range: LifePilotState.reminderMinutes)
                        }
                        Picker("Öncelik", selection: $draft.priority) {
                            Text("Önemli").tag(1); Text("Normal").tag(2); Text("Düşük").tag(3)
                        }
                        OptionalTextEntry(title: "Yer", prompt: "Örn. Servis", text: $draft.place)
                        OptionalTextEntry(title: "Not", prompt: "Örn. Yağ ve filtre", text: $draft.note)
                        if let planned = draft.plannedDay {
                            HStack {
                                Text("Konduğu gün: " + RemindersCard.dueText(planned) + (draft.plannedStart.map { " " + $0 } ?? ""))
                                Spacer()
                                Button("Kaldır") { draft.plannedDay = nil; draft.plannedStart = nil }.buttonStyle(.borderless)
                            }
                        }
                    } header: {
                        Text("Bekleyen iş")
                    } footer: {
                        Text("İki tarih arasında yapılacak işte yukarıdaki tarih son gündür; iki gün de dahildir. Koç aralığın içinde boş bir yer önerir, sen onaylayınca o güne konur; tarih aralığının dışına taşınmaz. Son günü olmayan iş gecikmiş sayılmaz ve bildirimi olmaz; bir güne konana ya da yapılana kadar bekleyen işlerde durur.")
                    }
                }
                if let problem { Section { Text(problem).foregroundStyle(Theme.warning) } }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle(draft.reminderID == nil ? "Hatırlatıcı ekle" : "Hatırlatıcıyı düzenle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Kaydet", action: save).fontWeight(.semibold) }
            }
        }
        .environment(\.locale, Locale(identifier: "tr_TR"))
        .onAppear {
            guard let n = draft.repeatEvery, let unit = draft.repeatUnit else { return }
            customOpen = !Self.presets.contains { $0.every == n && $0.unit == unit }
        }
    }

    private func save() {
        guard !draft.title.trimmingCharacters(in: .whitespaces).isEmpty else { problem = "Ne olduğunu seç."; return }
        guard let day = try? LocalDay(containing: draft.due, in: .current) else { problem = "Tarih okunamadı."; return }
        var dueDay = day
        let anchor = LifePilotState.reminderAnchor(chosen: day, unit: draft.repeatUnit, monthEnd: draft.monthEnd,
                                                   previous: draft.previous)
        if anchor == 31 && draft.monthEnd {

            for d in stride(from: 31, through: 28, by: -1) {
                if let last = try? LocalDay(year: day.year, month: day.month, day: d) { dueDay = last; break }
            }
        }
        var endDay: LocalDay?
        if draft.repeatEvery != nil, draft.hasEnd {
            guard let end = try? LocalDay(containing: draft.end, in: .current), end >= dueDay else {
                problem = "Son tarih, ilk tarihten önce olamaz."; return
            }
            endDay = end
        }
        guard !draft.undated || draft.repeatEvery == nil else {
            problem = "Son günü olmayan iş tekrarlayamaz. Tekrarı kaldır ya da bir tarih seç."; return
        }
        let undated = draft.undated
        var record = LifePilotState.ReminderRecord(id: draft.reminderID ?? UUID(), area: draft.area, title: draft.title,
                                                   dueDay: undated ? nil : dueDay, amount: draft.amount,
                                                   repeatEvery: draft.repeatEvery, repeatUnit: draft.repeatUnit,
                                                   anchorDay: undated ? nil : anchor,
                                                   dueTime: draft.hasTime && !undated ? ReminderDraft.timeText(draft.time) : nil,
                                                   endDay: endDay)

        if draft.repeatEvery == nil {
            var first = dueDay
            if draft.hasWindow {
                guard let from = try? LocalDay(containing: draft.from, in: .current), undated || from <= dueDay else {
                    problem = "İlk gün, son günden sonra olamaz."; return
                }
                record.fromDay = from.description
                first = from
            }
            if draft.hasMinutes { record.minutes = draft.minutes }
            if draft.priority != 2 { record.priority = draft.priority }
            let place = draft.place.trimmingCharacters(in: .whitespacesAndNewlines), note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
            guard place.count <= LifePilotState.reminderPlaceLimit, note.count <= LifePilotState.reminderNoteLimit else {
                problem = "Yer en çok \(LifePilotState.reminderPlaceLimit), not en çok \(LifePilotState.reminderNoteLimit) harf olabilir."; return
            }
            if !place.isEmpty { record.place = place }
            if !note.isEmpty { record.note = note }

            if let planned = draft.plannedDay, planned >= first.description || (undated && !draft.hasWindow), undated || planned <= dueDay.description {
                record.plannedDay = planned
                record.plannedStart = draft.plannedStart
            }
        }
        if model.saveReminder(record, original: draft.previous) { dismiss() } else { problem = model.message }
    }
}
