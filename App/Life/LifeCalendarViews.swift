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
                if model.goodStreak > 1 {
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
        FlowLayout(spacing: 12) { marks }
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

extension LifePilotState.EventRecord {
    var hoursText: String {
        guard let minute else { return "Tüm gün" }
        func time(_ t: Int) -> String { String(format: "%02d:%02d", (t / 60) % 24, t % 60) }
        guard let durationMinutes else { return time(minute) + " · Bitiş belirsiz" }
        let end = minute + durationMinutes
        let travel = travelMinutes ?? 0
        return time(minute) + "–" + time(end) + (end >= 1440 ? " (+1 gün)" : "")
            + (travel > 0 ? " · \(travel) dk yol" : "")
    }
}

private struct EventHours {
    var timed: Bool
    var endKnown: Bool
    var start: Date
    var end: Date
    var travel: Int
    var overnight = false

    init(_ event: LifePilotState.EventRecord? = nil) {
        let minute = event?.minute ?? 540
        func date(_ m: Int) -> Date {
            Calendar.current.date(bySettingHour: (m / 60) % 24, minute: m % 60, second: 0, of: Date()) ?? Date()
        }
        timed = event?.minute != nil
        endKnown = event?.durationMinutes != nil
        start = date(minute)
        end = date(minute + (event?.durationMinutes ?? 60))
        travel = event?.travelMinutes ?? 0
        overnight = minute + (event?.durationMinutes ?? 0) >= 1440
    }

    func minute(_ time: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    func apply(to event: inout LifePilotState.EventRecord) -> Bool {
        event.applyHours(start: timed ? minute(start) : nil, end: timed && endKnown ? minute(end) : nil,
                         overnight: timed && endKnown && overnight, travel: timed && endKnown ? travel : 0)
    }
}

private struct EventHoursFields: View {
    @Binding var hours: EventHours

    var body: some View {
        Toggle("Saat ekle", isOn: $hours.timed)
        if hours.timed {
            DatePicker("Başlangıç", selection: $hours.start, displayedComponents: .hourAndMinute)
                .onChange(of: hours.start) { previous, value in
                    let duration = (hours.minute(hours.end) - hours.minute(previous) + 1440) % 1440
                    hours.end = value.addingTimeInterval(Double(hours.endKnown && duration > 0 ? duration : 60) * 60)
                    hours.overnight = false
                }
            if hours.minute(hours.start) < LocalDay.planningRolloverMinutes {
                Text("Bu saat önceki günün planında görünür.").font(.footnote).foregroundStyle(Theme.muted)
            }
            Toggle("Bitiş saati", isOn: $hours.endKnown)
            if !hours.endKnown && hours.travel > 0 {
                Text("Bitiş olmadan gidiş süresi de kaldırılacak.").foregroundStyle(Theme.warning)
            }
            if hours.endKnown {
                DatePicker("Bitiş", selection: $hours.end, displayedComponents: .hourAndMinute)
                    .onChange(of: hours.end) { _, _ in hours.overnight = false }
                if hours.minute(hours.end) < hours.minute(hours.start) {
                    Toggle("Ertesi gün bitiyor", isOn: $hours.overnight)
                }
                Stepper("Gidiş süresi · \(hours.travel) dk", value: $hours.travel, in: 0...360, step: 5)
            }
        }
    }
}

struct EventTimeButton: View {
    @Bindable var model: LifePilotScreenModel
    let event: LifePilotState.EventRecord
    @State private var editing = false

    var body: some View {
        Button { editing = true } label: {
            Text(event.needsTiming ? "Kaçta biter, yola kaç dakika ayıralım?" : "Saatleri düzenle")
                .font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                .frame(minHeight: 40)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(event.title + ". " + event.hoursText + ". Saatleri düzenle")
        .sheet(isPresented: $editing) { EventTimeEditor(model: model, original: event) }
    }
}

private struct EventTimeEditor: View {
    @Bindable var model: LifePilotScreenModel
    @State private var original: LifePilotState.EventRecord
    @State private var hours: EventHours
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    init(model: LifePilotScreenModel, original: LifePilotState.EventRecord) {
        self.model = model
        _original = State(initialValue: original)
        _hours = State(initialValue: EventHours(original))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(original.title) { EventHoursFields(hours: $hours) }
                if let problem { Text(problem).foregroundStyle(Theme.warning) }
            }
            .themedList()
            .navigationTitle("Etkinliği düzenle")
            .onDisappear { model.eventPlanWarning = nil }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        var updated = original
                        guard let date = original.localDay, hours.apply(to: &updated) else {
                            problem = "Saatleri kontrol et. Geceyi aşan etkinlikte ertesi günü onayla."; return
                        }
                        if model.saveCalendarEdit(updated, on: date, original: original) {
                            original = updated
                            if let warning = model.eventPlanWarning {
                                problem = "Etkinlik kaydedildi. " + warning
                            } else { dismiss() }
                        }
                        else { problem = model.message ?? "Etkinlik kaydedilemedi." }
                    }
                }
            }
        }
    }
}


struct DaySheet: View {
    @Bindable var model: LifePilotScreenModel
    let day: LocalDay
    var prepareCoachPrompt: ((String) -> Void)? = nil
    @State private var title = ""
    @State private var hours = EventHours()
    @State private var remind = true
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss



    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    TextField("Etkinlik adı", text: $title)
                        .accessibilityLabel("Etkinlik adı")
                    EventHoursFields(hours: $hours)
                    Toggle("Önceki akşam 20.00’de hatırlat", isOn: $remind)
                    Button { add() } label: {
                        Label("Etkinliği ekle", systemImage: "plus.circle.fill").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(ThemePrimaryButtonStyle())
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: {
                    Text(Self.title(day)).font(.title2.bold()).textCase(nil).foregroundStyle(Theme.text)
                }
                if let problem { Section { Text(problem).foregroundStyle(Theme.warning) } }
                if let warning = model.eventPlanWarning { Section { Text(warning).foregroundStyle(Theme.warning) } }
                let list = model.events(on: day)
                if !list.isEmpty {
                Section("Etkinlikler") {
                    ForEach(list, id: \.id) { e in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(e.title)
                                Text(e.hoursText
                                     + (e.remindEveningBefore ? " · önceki akşam 20:00 hatırlatma" : ""))
                                    .font(.caption).foregroundStyle(Theme.muted)
                                EventTimeButton(model: model, event: e)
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
                }
                Section("Gün nasıl geçti?") {
                    let manual = model.state?.manualColor(on: day)
                    ChoiceChips(options: [QuickOption(title: "Otomatik", systemImage: "wand.and.stars")]
                                    + LifeCalendarCard.colourOptions,
                                selected: manual.map(LifeCalendarCard.name) ?? "Otomatik") { picked in
                        model.setDayColor(LifePilotState.DayColor.allCases.first { LifeCalendarCard.name($0) == picked }, on: day)
                    }
                    if let prepareCoachPrompt, let prompt = model.calendarCoachPrompt(on: day) {
                        Button { dismiss(); prepareCoachPrompt(prompt) } label: {
                            Label("Koçtan renk önerisi iste", systemImage: "sparkles")
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                    }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Günü düzenle")
            .onAppear { model.eventPlanWarning = nil }
            .onDisappear { model.eventPlanWarning = nil }
            .onChange(of: day) { _, _ in model.eventPlanWarning = nil }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Tamam") {
                if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { dismiss() }
                else { add(); if problem == nil && model.eventPlanWarning == nil { dismiss() } }
            } } }
            .interactiveDismissDisabled(!title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .environment(\.locale, Locale(identifier: "tr_TR"))
    }

    private func add() {
        var event = LifePilotState.EventRecord(day: day, title: title, remindEveningBefore: remind)
        guard hours.apply(to: &event) else { problem = "Saatleri kontrol et. Geceyi aşan etkinlikte ertesi günü onayla."; return }
        if model.saveCalendarEdit(event, on: day, original: nil) {
            title = ""; hours = EventHours(); problem = nil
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
