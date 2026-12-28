import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif





struct LifeCalendarCard: View {
    @Bindable var model: LifePilotScreenModel
    var prepareCoachPrompt: ((String) -> Void)? = nil


    var onSelect: ((LocalDay) -> Void)? = nil
    var selectedDay: LocalDay? = nil

    var monthSummary: ((LocalDay) -> String?)? = nil


    var isPlanned: ((LocalDay) -> Bool)? = nil
    @State private var monthOffset = 0
    @State private var selected: SelectedDay?

    struct SelectedDay: Identifiable {
        let day: LocalDay
        var id: String { day.description }
    }

    private static let weekdays: [String] = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]

    var body: some View {
        LifeCard {
            HStack {
                LifeSectionTitle("Takvim", systemImage: "calendar")
                Spacer()
                if model.goodStreak > 0 {
                    Label("\(model.goodStreak) gün yeşil", systemImage: "flame.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.warning)
                }
            }
            if let first = monthStart {
                HStack {
                    Button { monthOffset -= 1 } label: { Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44) }
                        .accessibilityLabel("Önceki ay")
                    Spacer()
                    Text(Self.monthTitle(first)).font(.headline)
                    Spacer()
                    Button { monthOffset += 1 } label: { Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44) }
                        .accessibilityLabel("Sonraki ay")
                }
                .buttonStyle(.borderless)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                    ForEach(Self.weekdays, id: \.self) { Text($0).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Theme.muted) }
                    ForEach(0..<(first.isoWeekday - 1), id: \.self) { _ in Color.clear.frame(height: 44) }
                    ForEach(days(from: first), id: \.description) { day in dayCell(day) }
                }
                legend
                if let line = monthSummary?(first) {
                    Text(line).font(.footnote).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            upcoming
        }
        .sheet(item: $selected) { s in
            DaySheet(model: model, day: s.day, prepareCoachPrompt: prepareCoachPrompt)
        }
    }

    private var monthStart: LocalDay? {
        guard let today = model.day else { return nil }
        let total = today.year * 12 + (today.month - 1) + monthOffset
        return try? LocalDay(year: total / 12, month: total % 12 + 1, day: 1)
    }

    private func days(from first: LocalDay) -> [LocalDay] {
        (0..<31).compactMap { try? first.adding(days: $0) }.filter { $0.month == first.month }
    }

    private func dayCell(_ day: LocalDay) -> some View {
        let color = model.color(on: day)
        let unavailable = day <= (model.day ?? day) && model.studyTimeUnavailable(on: day)
        let isToday = day == model.day
        let hasEvent = !model.events(on: day).isEmpty
        let isSelected = day == selectedDay
        let planned: Bool = isPlanned?(day) ?? false
        let ink: Color = Self.ink(color)
        let mark: Color = color == nil ? Theme.accent : ink
        let ring: Color = isSelected ? Theme.text : (isToday ? Theme.accent : Color.clear)
        return Button {
            if let onSelect { onSelect(day) } else { selected = SelectedDay(day: day) }
        } label: {
            VStack(spacing: 2) {
                Text("\(day.day)")
                    .font(.callout.weight(isToday ? .bold : .regular))
                    .foregroundStyle(ink)
                HStack(spacing: 3) {
                    if unavailable {
                        Image(systemName: "exclamationmark.circle").font(.caption2).foregroundStyle(color == nil ? Theme.warning : ink)
                    } else {
                        Circle().fill(hasEvent ? mark : Color.clear).frame(width: 5, height: 5)
                    }
                    if planned {
                        RoundedRectangle(cornerRadius: 1.5).stroke(mark, lineWidth: 1.2).frame(width: 6, height: 6)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Self.fill(color), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(ring, lineWidth: isSelected ? 3 : 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Self.accessibility(day, color: color, hasEvent: hasEvent) + (unavailable ? ", TUS süresi doğrulanamadı" : "")
                            + (planned ? ", planlı iş var" : ""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }


    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { marks; Spacer(minLength: 8); hint }
            VStack(alignment: .leading, spacing: 6) {
                FlowLayout(spacing: 12) { marks }
                hint
            }
        }
    }

    @ViewBuilder private var marks: some View {
        ForEach(LifePilotState.DayColor.allCases, id: \.self) { c in
            HStack(spacing: 4) {
                Circle().fill(Self.fill(c)).frame(width: 10, height: 10)
                Text(Self.name(c)).font(.caption).foregroundStyle(Theme.muted).fixedSize()
            }
        }
        if isPlanned != nil {
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 1.5).stroke(Theme.accent, lineWidth: 1.2).frame(width: 8, height: 8)
                Text("Planlı").font(.caption).foregroundStyle(Theme.muted).fixedSize()
            }
        }
    }

    private var hint: some View {
        Text(onSelect == nil ? "Güne dokun: renk ve etkinlik" : "Güne dokun: ayrıntı").font(.caption).foregroundStyle(Theme.muted)
    }

    @ViewBuilder private var upcoming: some View {
        let next = Array(model.upcomingEvents.prefix(3))
        if !next.isEmpty {
            Divider()
            ForEach(next, id: \.id) { e in
                HStack {
                    Image(systemName: "calendar.badge.clock").foregroundStyle(Theme.accent)
                    Text(e.title)
                    Spacer()
                    Text(Self.eventWhen(e)).font(.subheadline).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    static func fill(_ c: LifePilotState.DayColor?) -> Color {
        switch c {
        case .good: return Theme.completed
        case .okay: return Theme.middling
        case .bad: return Theme.bad
        case nil: return Color(.tertiarySystemFill)
        }
    }


    static func ink(_ c: LifePilotState.DayColor?) -> Color {
        switch c {
        case .good: return Theme.onCompleted
        case .okay: return Theme.onMiddling
        case .bad: return Theme.onBad
        case nil: return Color.primary
        }
    }


    static var colourOptions: [QuickOption] {
        LifePilotState.DayColor.allCases.map { QuickOption(title: name($0), systemImage: "circle.fill", tint: fill($0), ink: ink($0)) }
    }

    static func name(_ c: LifePilotState.DayColor) -> String {
        switch c {
        case .good: return "İyi"
        case .okay: return "Orta"
        case .bad: return "Kötü"
        }
    }

    static func monthTitle(_ d: LocalDay) -> String {
        guard let date = ReminderDraft.date(d.description) else { return d.description }
        return date.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "tr_TR"))).capitalized(with: Locale(identifier: "tr_TR"))
    }

    static func eventWhen(_ e: LifePilotState.EventRecord) -> String {
        let date = ReminderDraft.date(e.day).map {
            $0.formatted(.dateTime.day().month(.abbreviated).weekday(.abbreviated).locale(Locale(identifier: "tr_TR")))
        } ?? e.day
        return date + (e.minute.map { String(format: " %02d:%02d", $0 / 60, $0 % 60) } ?? "")
    }

    static func accessibility(_ day: LocalDay, color: LifePilotState.DayColor?, hasEvent: Bool) -> String {
        "\(day.day). gün" + (color.map { ", " + name($0) } ?? "") + (hasEvent ? ", etkinlik var" : "")
    }
}


struct DaySheet: View {
    @Bindable var model: LifePilotScreenModel
    let day: LocalDay
    var prepareCoachPrompt: ((String) -> Void)? = nil
    @State private var title = ""
    @State private var hasTime = false
    @State private var time = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var remind = true
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    static let eventSuggestions: [String] = ["Seyahat", "Doktor", "Sınav", "Toplantı", "Doğum günü", "Randevu"]

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    let manual = model.state?.manualColor(on: day)
                    ChoiceChips(options: [QuickOption(title: "Otomatik", systemImage: "wand.and.stars")]
                                    + LifeCalendarCard.colourOptions,
                                selected: manual.map(LifeCalendarCard.name) ?? "Otomatik") { picked in
                        model.setDayColor(LifePilotState.DayColor.allCases.first { LifeCalendarCard.name($0) == picked }, on: day)
                    }
                    if model.studyTimeUnavailable(on: day) {
                        Text("TUS süresi doğrulanamadı; otomatik gün rengi hesaplanmadı.").font(.subheadline).foregroundStyle(Theme.muted)
                    } else if let s = model.signals(on: day) {
                        Text(Self.explain(s)).font(.subheadline).foregroundStyle(Theme.muted)
                    }
                } header: {
                    Text("Gün nasıl geçti?")
                } footer: {
                    Text("Otomatik renk: spor, bateri, beslenme \"tamam\" ve TUS süresinden puan. 2+ yeşil, 1 sarı, 0 kırmızı. Elle seçilen renk önceliklidir.")
                }
                if let prepareCoachPrompt {
                    Section {
                        if let prompt = model.calendarCoachPrompt(on: day) {
                            Button {
                                dismiss()
                                prepareCoachPrompt(prompt)
                            } label: {
                                Label("Koçtan renk önerisi iste", systemImage: "sparkles")
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            }
                        } else if model.state == nil || model.day == nil {
                            Text("Gün kayıtları doğrulanamadı.").foregroundStyle(Theme.muted)
                        } else {
                            Text("Koç yalnız bugün ve son 366 gün için renk önerebilir.")
                                .foregroundStyle(Theme.muted)
                        }
                    } footer: {
                        Text("Seçtiğin günün kayıtlarından bir mesaj taslağı açılır. Kendin göndermeden AI çağrısı yapılmaz; önerilen renk ancak işlem kartında onaylarsan uygulanır. Otomatik kural ve elle seçim aynen kalır.")
                    }
                }
                Section("Etkinlikler") {
                    let list = model.events(on: day)
                    if list.isEmpty { Text("Bu gün için etkinlik yok.").foregroundStyle(Theme.muted) }
                    ForEach(list, id: \.id) { e in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(e.title)
                                Text((e.minute.map { String(format: "%02d:%02d", $0 / 60, $0 % 60) } ?? "Tüm gün")
                                     + (e.remindEveningBefore ? " · önceki akşam 20:00 hatırlatma" : ""))
                                    .font(.caption).foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            #if canImport(EventKit)
                            CalendarWriteMenu(item: CalendarLink.item(for: e))
                                .buttonStyle(.borderless)
                            #endif
                            Button(role: .destructive) { model.removeEvent(e.id) } label: {
                                Image(systemName: "trash").frame(minWidth: 44, minHeight: 44)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Sil: \(e.title)")
                        }
                    }
                }
                Section {
                    ChoiceChips(options: Self.eventSuggestions.map { QuickOption(title: $0) }, selected: title) { title = $0 }
                    OptionalTextEntry(title: "Kendi adını yaz", prompt: "Örn. Ankara'ya gidiş", text: $title)
                    Toggle("Saat ekle", isOn: $hasTime)
                    if hasTime { DatePicker("Saat", selection: $time, displayedComponents: .hourAndMinute) }
                    Toggle("Bir gün önce akşam 20:00'de hatırlat", isOn: $remind)
                    Button {
                        add()
                    } label: {
                        Label("Etkinliği ekle", systemImage: "plus.circle.fill").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(ThemePrimaryButtonStyle())
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                } header: {
                    Text("Etkinlik ekle")
                } footer: {
                    Text("Hatırlatma bu cihazın bildirimiyle gelir; Bildirimler açık olmalı. Kapalıysa etkinlik yine takvimde görünür.")
                }
                if let problem { Section { Text(problem).foregroundStyle(Theme.warning) } }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle(Self.title(day))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Tamam") { dismiss() } } }
        }
        .environment(\.locale, Locale(identifier: "tr_TR"))
    }

    private func add() {
        var minute: Int?
        if hasTime {
            let c = Calendar.current.dateComponents([.hour, .minute], from: time)
            minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
        let event = LifePilotState.EventRecord(day: day, minute: minute, title: title, remindEveningBefore: remind)
        if model.saveEvent(event) {
            title = ""; problem = nil
        } else {
            problem = model.message
        }
    }

    static func explain(_ s: LifePilotState.DaySignals) -> String {
        var parts: [String] = []
        if s.workout { parts.append("spor") }
        if s.practice { parts.append("bateri") }
        if s.nutritionComplete { parts.append("beslenme tamam") }
        if s.externalPoints > 0 { parts.append("TUS (\(s.externalPoints) puan)") }
        return parts.isEmpty ? "Bu gün için kayıt yok (0 puan)." : "Sayılanlar: " + parts.joined(separator: ", ") + " · \(s.points) puan"
    }

    static func title(_ day: LocalDay) -> String {
        ReminderDraft.date(day.description)?
            .formatted(.dateTime.day().month(.wide).weekday(.wide).locale(Locale(identifier: "tr_TR"))) ?? day.description
    }
}
