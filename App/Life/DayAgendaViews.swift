import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif










struct DayAgendaSheet: View {
    @Bindable var life: LifePilotScreenModel

    var plans: TodayScreenModel? = nil
    @State var day: LocalDay

    var openMonth: (() -> Void)? = nil
    var prepareCoachPrompt: ((String) -> Void)? = nil

    @State private var apple: [DayAgenda.Entry] = []
    @State private var openedEvent: OpenedEvent?
    @State private var info: DayAgenda.Item?
    @State private var crowd: DayAgenda.Overflow?


    @State private var pickedInCrowd: DayAgenda.Item?
    @State private var editing = false
    @ScaledMetric(relativeTo: .footnote) private var hourHeight: CGFloat = 56
    @Environment(\.dismiss) private var dismiss
    #if canImport(EventKit)
    @Environment(CalendarLink.self) private var link: CalendarLink?
    #endif


    struct OpenedEvent: Identifiable { let id: UUID; let date: LocalDay }

    private static let gutter: CGFloat = 54
    private static let weekdays: [String] = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]

    private var agenda: DayAgenda {
        DayAgenda(entries: (life.state?.agendaEntries(on: day) ?? []) + fixedEntries + apple)
    }

    var body: some View {
        NavigationStack {
            let shown: DayAgenda = agenda
            VStack(spacing: 0) {
                header
                weekStrip.padding(.horizontal, 12).padding(.bottom, 8)
                colourLine.padding(.horizontal, 16).padding(.bottom, 8)
                allDayRow(shown)
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        if shown.isEmpty {
                            Text("Bu günde etkinlik yok.").font(.footnote).foregroundStyle(Theme.muted)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.top, 10)
                        }
                        grid(shown).padding(.top, 12).padding(.bottom, 24).padding(.trailing, 12)
                    }
                    .onAppear { scroll(proxy) }
                    .onChange(of: day) { _, _ in scroll(proxy) }
                }
            }
            .background(Theme.background)
            .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { value in
                let across: CGFloat = value.translation.width, down: CGFloat = value.translation.height
                guard abs(across) > 70, abs(across) > abs(down) * 2 else { return }
                step(across < 0 ? 1 : -1)
            })
            .navigationTitle("Takvim")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    if let openMonth {
                        Button { dismiss(); openMonth() } label: { Image(systemName: "calendar") }
                            .accessibilityLabel("Ay görünümü")
                    }
                    Button { editing = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Etkinlik ekle")
                }
            }
            .task(id: day) { apple = appleEntries(day) }
            .sheet(isPresented: $editing) { EventEditorSheet(model: life, day: day) }
            .sheet(item: $openedEvent) { opened in


                if let event = life.state?.events.first(where: { $0.id == opened.id }), let own = event.localDay {
                    EventEditorSheet(model: life, day: own, event: event, occurrence: opened.date)
                }
            }
            .sheet(item: $crowd, onDismiss: {
                if let item = pickedInCrowd { pickedInCrowd = nil; open(item) }
            }) { more in crowdSheet(more) }
            .alert(info?.title ?? "", isPresented: Binding(get: { info != nil }, set: { if !$0 { info = nil } }), presenting: info) { _ in
                Button("Tamam", role: .cancel) {}
            } message: { item in
                Text(Self.hours(item) + "\n" + (item.kind == .fixed
                    ? "Sabit iş. Bugün ekranından ya da Ayarlar’daki sabit saatlerden değişir."
                    : "Apple Takvim’den okunur; burada değişmez."))
            }
        }
        .environment(\.locale, Locale(identifier: "tr_TR"))
    }


    private var coachPrompt: ((String) -> Void)? {
        guard let prepare = prepareCoachPrompt else { return nil }
        return { prompt in
            dismiss()
            prepare(prompt)
        }
    }



    private var header: some View {
        HStack {
            Button { step(-1) } label: { Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44) }
                .accessibilityLabel("Önceki gün")
            Spacer(minLength: 0)
            VStack(spacing: 2) {
                Text(DaySheet.title(day)).font(.headline).foregroundStyle(Theme.text)
                if let today = realToday, today != day {
                    Button("Bugüne dön") { day = today }.font(.caption.weight(.semibold))
                }

                if let plan = life.day, let today = realToday, plan != today, day == plan || day == today {
                    Text(day == today ? "Takvimde bugün · Bugün ekranı 05:00’e kadar \(plan.day) \(Self.month(plan))’ı gösterir"
                                      : "Bugün ekranındaki gün · takvimde bugün \(today.day) \(Self.month(today))")
                        .font(.caption2).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                }
            }
            Spacer(minLength: 0)
            Button { step(1) } label: { Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44) }
                .accessibilityLabel("Sonraki gün")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 8)
    }

    private var weekStrip: some View {
        let first: LocalDay = day.startOfISOWeek
        let days: [LocalDay] = (0..<7).compactMap { try? first.adding(days: $0) }
        return HStack(spacing: 4) {
            ForEach(days, id: \.description) { d in weekCell(d) }
        }
    }

    private func weekCell(_ d: LocalDay) -> some View {
        let isShown: Bool = d == day
        let isToday: Bool = d == realToday
        let hasEvent: Bool = !life.events(on: d).isEmpty
        let ink: Color = isShown ? Theme.onAccent : Theme.text
        let dot: Color = hasEvent ? (isShown ? Theme.onAccent : Theme.accent) : Color.clear
        return Button { day = d } label: {
            VStack(spacing: 3) {
                Text(Self.weekdays[d.isoWeekday - 1]).font(.caption2.weight(.semibold))
                    .foregroundStyle(isShown ? Theme.onAccent : Theme.muted)
                Text("\(d.day)").font(.callout.weight(isToday || isShown ? .bold : .regular)).foregroundStyle(ink)
                Circle().fill(dot).frame(width: 5, height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(isShown ? Theme.accent : Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(isToday && !isShown ? Theme.accent : Color.clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(DaySheet.title(d) + (hasEvent ? ", etkinlik var" : "") + (isToday ? ", bugün" : ""))
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }



    private var colourLine: some View {
        let colour: LifePilotState.DayColor? = life.color(on: day)
        let manual: LifePilotState.DayColor? = life.state?.manualColor(on: day)
        let text: String = colour.map { "Gün: " + LifeCalendarCard.name($0) + (manual != nil ? " (elle)" : "") } ?? "Günün rengi"
        let why: String? = manual == nil && colour != nil ? life.signals(on: day).map(DaySheet.explain) : nil
        let draft: String? = life.calendarCoachPrompt(on: day)
        return Menu {
            Section(why ?? "Günün rengi") {
                Button { life.setDayColor(nil, on: day) } label: {
                    Label("Otomatik", systemImage: manual == nil ? "checkmark" : "wand.and.stars")
                }
                ForEach(LifePilotState.DayColor.allCases, id: \.self) { c in
                    Button { life.setDayColor(c, on: day) } label: {
                        Label(LifeCalendarCard.name(c), systemImage: manual == c ? "checkmark" : "circle.fill")
                    }
                }
            }
            if let coachPrompt, let draft {
                Button { coachPrompt(draft) } label: { Label("Koçtan renk önerisi iste", systemImage: "sparkles") }
            }
        } label: {
            HStack(spacing: 8) {
                if let colour { Circle().fill(LifeCalendarCard.fill(colour)).frame(width: 12, height: 12) }
                Text(text).font(.subheadline).foregroundStyle(Theme.text)
                Spacer(minLength: 0)
                Text("Değiştir").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
            }
            .padding(.horizontal, 12).frame(minHeight: 44)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .accessibilityLabel(text + ", değiştir")
        .accessibilityIdentifier("gun-rengi")
    }

    @ViewBuilder private func allDayRow(_ shown: DayAgenda) -> some View {
        if !shown.allDay.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(shown.allDay) { item in
                    let tint: Color = Self.tint(item.kind)
                    Button {
                        if item.kind == .event, let id = DayAgenda.eventID(item.id) { openedEvent = OpenedEvent(id: id, date: day) }
                    } label: {
                        Text("Tüm gün · " + item.title).font(.footnote.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1)
                            .padding(.horizontal, 10).frame(minHeight: 32)
                            .background(tint.opacity(0.22), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.bottom, 8)
        }
    }



    private func grid(_ shown: DayAgenda) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(0..<24, id: \.self) { hour in
                    HStack(alignment: .top, spacing: 8) {
                        Text(String(format: "%02d:00", hour)).font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                            .frame(width: Self.gutter - 8, alignment: .trailing).offset(y: -7)
                            .accessibilityHidden(true)
                        Rectangle().fill(Theme.separator).frame(height: 1)
                    }
                    .frame(height: hourHeight, alignment: .top)
                    .id(hour)
                }
            }
            GeometryReader { geo in
                let width: CGFloat = max(geo.size.width - Self.gutter, 60)
                ZStack(alignment: .topLeading) {
                    ForEach(shown.timed) { item in placed(item, width: width) }
                    ForEach(shown.overflow) { more in placed(more, width: width) }
                    if let minute = nowMinute { nowLine(minute, width: width) }
                }
            }
        }
        .frame(height: hourHeight * 24)
    }



    private func frame(column: Int, columns: Int, from: Int, to: Int, width: CGFloat) -> CGRect {
        let gap: CGFloat = 3
        let w: CGFloat = max((width - CGFloat(columns - 1) * gap) / CGFloat(max(columns, 1)), 12)
        let h: CGFloat = CGFloat(to - from) / 60 * hourHeight - 2
        return CGRect(x: Self.gutter + CGFloat(column) * (w + gap), y: CGFloat(from) / 60 * hourHeight + 1, width: w, height: h)
    }

    private func placed(_ item: DayAgenda.Item, width: CGFloat) -> some View {
        let r: CGRect = frame(column: item.column, columns: item.columns, from: item.drawStart, to: item.drawEnd, width: width)
        return block(item, height: r.height).frame(width: r.width, height: r.height, alignment: .topLeading).offset(x: r.minX, y: r.minY)
    }


    private func placed(_ more: DayAgenda.Overflow, width: CGFloat) -> some View {
        let r: CGRect = frame(column: more.column, columns: more.columns, from: more.drawStart, to: more.drawEnd, width: width)
        return Button { crowd = more } label: {
            Text("+\(more.items.count)").font(.footnote.weight(.bold)).foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.muted.opacity(0.22))
                .background(Theme.card)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .frame(width: r.width, height: r.height)
        .offset(x: r.minX, y: r.minY)
        .accessibilityLabel("Aynı saatte \(more.items.count) kayıt daha")
        .accessibilityHint("Listeyi açar")
    }

    private func crowdSheet(_ more: DayAgenda.Overflow) -> some View {
        NavigationStack {
            List {
                ForEach(more.items) { item in
                    Button { pickedInCrowd = item; crowd = nil } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).strikethrough(item.struck).foregroundStyle(Theme.text)
                            Text(Self.hours(item)).font(.caption).foregroundStyle(Theme.muted)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .themedList()
            .navigationTitle("Aynı saatte")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Tamam") { crowd = nil } } }
        }
        .presentationDetents([.medium, .large])
    }



    private func hoursText(_ item: DayAgenda.Item) -> String {
        guard item.kind == .event, !item.fromDayBefore, !item.intoNextDay, let id = DayAgenda.eventID(item.id),
              let event = life.state?.events.first(where: { $0.id == id }) else { return Self.hours(item) }
        return event.hoursText
    }

    private func block(_ item: DayAgenda.Item, height: CGFloat) -> some View {
        let tint: Color = Self.tint(item.kind)
        let hours: String = hoursText(item)
        let hint: String = item.kind == .event ? "Etkinliği açar" : "Ayrıntıyı gösterir"
        return Button { open(item) } label: {
            HStack(spacing: 0) {
                Rectangle().fill(tint).frame(width: 4)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(.footnote.weight(.semibold)).strikethrough(item.struck)
                        .foregroundStyle(Theme.text).lineLimit(height > hourHeight ? 2 : 1)
                    if height >= hourHeight * 0.7 {
                        Text(hours).font(.caption2).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                }
                .padding(.horizontal, 6).padding(.vertical, 3)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(tint.opacity(0.22))
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title + ", " + hours + (item.struck ? ", gitmedin" : ""))
        .accessibilityHint(hint)
    }

    private func nowLine(_ minute: Int, width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Circle().fill(Theme.bad).frame(width: 8, height: 8)
            Rectangle().fill(Theme.bad).frame(height: 1.5)
        }
        .frame(width: width + 4)
        .offset(x: Self.gutter - 4, y: CGFloat(minute) / 60 * hourHeight - 4)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }



    private var realToday: LocalDay? { DayAgenda.clock(at: life.now, in: life.timeZone)?.day }


    private var nowMinute: Int? {
        guard let clock = DayAgenda.clock(at: life.now, in: life.timeZone), clock.day == day else { return nil }
        return clock.minute
    }

    private static func month(_ d: LocalDay) -> String {
        let names: [String] = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]
        return names[d.month - 1]
    }

    static func tint(_ kind: DayAgenda.Kind) -> Color {
        switch kind {
        case .event: return Theme.accent
        case .calendar: return Theme.muted
        case .fixed: return Theme.area(.drums)
        }
    }

    static func hours(_ item: DayAgenda.Item) -> String {
        if let text = item.hoursText { return text }
        func clock(_ minute: Int) -> String { String(format: "%02d:%02d", (minute / 60) % 24, minute % 60) }
        let start: String = item.fromDayBefore ? "dünden" : clock(item.start)
        guard item.endKnown else { return start + " · bitiş belirsiz" }
        return start + "–" + (item.intoNextDay ? "ertesi gün" : clock(item.end))
    }





    private var fixedEntries: [DayAgenda.Entry] {
        guard let state = plans?.state else { return [] }


        func entries(of planDay: LocalDay, carried: Bool) -> [DayAgenda.Entry] {
            let blocks: [CoachPilotState.BlockRecord] = state.weeklyFixed(on: planDay) + state.record(for: planDay).fixed
            return blocks.filter { $0.kind != "sleepRest" }.compactMap { b in
                DayAgenda.fixedEntry(id: "fixed-" + b.id.uuidString, title: b.title, start: b.start, end: b.end,
                                     struck: state.fixedMark(b.id, on: planDay) == .skipped, fromPlanDayBefore: carried)
            }
        }
        let before: [DayAgenda.Entry] = (try? day.adding(days: -1)).map { entries(of: $0, carried: true) } ?? []
        return before + entries(of: day, carried: false)
    }

    private func appleEntries(_ day: LocalDay) -> [DayAgenda.Entry] {
        #if canImport(EventKit)
        guard let link else { return [] }
        var result: [DayAgenda.Entry] = []
        for (index, event) in link.busyEvents(on: day, withFree: true).enumerated() {
            let title: String = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if let entry = DayAgenda.calendarEntry(id: "apple-\(index)", title: title.isEmpty ? "Takvim" : title, start: event.start,
                                                   end: event.end, isAllDay: event.isAllDay, on: day, in: life.timeZone) {
                result.append(entry)
            }
        }
        return result
        #else
        return []
        #endif
    }

    private func open(_ item: DayAgenda.Item) {
        guard item.kind == .event, let id = DayAgenda.eventID(item.id) else { info = item; return }

        let date: LocalDay = item.fromDayBefore ? ((try? day.adding(days: -1)) ?? day) : day
        openedEvent = OpenedEvent(id: id, date: date)
    }

    private func step(_ days: Int) {
        if let next = try? day.adding(days: days) { day = next }
    }



    private func scroll(_ proxy: ScrollViewProxy) {
        let own: DayAgenda = DayAgenda(entries: (life.state?.agendaEntries(on: day) ?? []) + fixedEntries)
        let minute: Int = own.firstStart ?? nowMinute ?? 9 * 60
        proxy.scrollTo(max(minute / 60 - 1, 0), anchor: .top)
    }
}
