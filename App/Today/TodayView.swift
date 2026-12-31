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




struct TodayView: View {
    @Bindable var model: TodayScreenModel
    @Bindable var study: StudyPilotScreenModel

    var activeTaskID: RecordID?

    var rings: [DayRing] = []

    var dayShare: Double?

    var schoolAcademicLine: String? = nil

    var eventModel: LifePilotScreenModel? = nil
    var submitPlan: ((String, UUID, LocalDay) -> String?)? = nil
    var openPlanChat: () -> Void = {}
    @State private var planQueued = false
    var notice: String? = nil

    var dayEvents: [LifePilotState.PlanningDayEvent] = []


    var enableNotifications: (() -> Void)? = nil
    var openStudy: (() -> Void)? = nil
    var openArea: ((ThemePalette.Slot) -> Void)? = nil
    var openCalendar: (() -> Void)? = nil

    var openThoughts: (() -> Void)? = nil

    var thoughtDoubles = 0
    var refresh: () async -> Void = {}

    var studyStart: ((String) -> TodayStudyStart)? = nil

    var startStudy: ((TodayStudyStart) -> String?)? = nil

    @AppStorage(NotificationSwitch.key) private var notificationsOn = false


    @AppStorage("today.notificationCardDismissedAt") private var notificationCardDismissedAt = 0.0

    @State private var showPreview = false
    @State private var showMorning = false
    @AppStorage("today.morningAutoOfferedPlanningDay") private var morningOfferedDay = ""
    @State private var showTasks = false
    @State private var showSettings = false
    @State private var showDaySettings = false
    @State private var showAway = false
    @AppStorage("today.layout") private var layoutText = ""
    @State private var showLayout = false
    @State private var showHabits = false
    @State private var showWake = false
    @State private var showCalendarExport = false

    @State private var agendaDay: LifeCalendarCard.SelectedDay?
    @State private var deleting: Deleting?
    @State private var fixTarget: FixTimeSheet.Target?


    @State private var earlyTick: EarlyTick?
    private struct EarlyTick { let block: CoachPilotState.BlockRecord; let clock: String; let day: LocalDay; var title: String { block.title } }
    @State private var doneTarget: DoneTarget?

    @State private var postponing: [UUID]?

    @State private var studyStartProblem: String?
    @State private var wasTiming = false
    @State private var visit = 0
    @Environment(\.scenePhase) private var scenePhase

    @Environment(\.appSettings) private var appSettings


    private var settingsOpen: Bool { showSettings || (appSettings?.isPresented ?? false) }

    var body: some View {
        NavigationStack {
            Group {
                if let problem = model.loadProblem {
                    ContentUnavailableView("Veri okunamadı", systemImage: "exclamationmark.triangle",
                                           description: Text(problem))

                        .overlay(alignment: .topTrailing) { AppSettingsButton().padding(.horizontal, 8) }
                } else {
                    VStack(spacing: 0) {
                        if let day = model.day {
                            DayHistoryNavigationView(today: day, selectedDay: $model.historyDay, state: model.state, model: model)
                        }
                        if model.historyDay == nil { content }
                    }
                }
            }
            .background(Theme.background)



            .toolbar(.hidden, for: .navigationBar)
            .sidebarOpener()
            .sheet(isPresented: $showLayout) { HomeLayoutSheet(text: $layoutText) }
            .sheet(isPresented: $showHabits) { HabitsPage(model: model) }
            #if AYUMI_SHOTS
            .task { if ShotRoute.name == "aliskanlik" { try? await Task.sleep(nanoseconds: 800_000_000); showHabits = true } }
            #endif
            #if canImport(EventKit)
            .sheet(isPresented: $showCalendarExport) {
                VStack(spacing: 16) { CalendarPlanExportButton(items: model.calendarPlanItems) }.padding(24).presentationDetents([.height(220)])
            }
            #endif
            .sheet(isPresented: $showAway) { AwaySheet(model: model) }
            .sheet(item: $agendaDay) { shown in
                if let eventModel { DayAgendaSheet(life: eventModel, plans: model, day: shown.day, openMonth: openCalendar) }
            }
            .sheet(isPresented: $showWake) { WakeSheet(model: model) }
            .sheet(item: $fixTarget) { FixTimeSheet(model: model, target: $0) }
            .sheet(isPresented: $showDaySettings) {
                NavigationStack {
                    Form { Group { Section { dayPickerLayout } }.listRowBackground(Theme.card) }
                    .themedList()
                        .navigationTitle("Günün ayarları").navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Tamam") { showDaySettings = false } } }
                }
                .presentationDetents([.medium])
            }
            .sheet(isPresented: $showMorning, onDismiss: {
                if planQueued { planQueued = false; openPlanChat() }
            }) {
                MorningCheckInView(model: model, events: dayEvents, submit: submitPlan) { planQueued = true }
            }
            .task(id: MorningKey(day: model.day, nightOver: (model.carriedEnd ?? 0) <= model.nowMinute, timing: timing, visit: visit)) {


                if timing { wasTiming = true; return }
                if wasTiming { wasTiming = false; return }
                guard model.historyDay == nil, let day = model.day, morningOfferedDay != day.description,
                      model.acceptedPlan == nil || (model.carriedEnd ?? .max) <= model.nowMinute, model.loadProblem == nil, model.awayToday == nil,
                      model.nowMinute < 18 * 60 else { return }
                guard !showPreview && !showTasks && !settingsOpen && doneTarget == nil
                        && postponing == nil && activeTaskID == nil && !timing else { return }
                morningOfferedDay = day.description
                showMorning = true
            }
            .sheet(isPresented: $showPreview) { PlanPreviewView(model: model) }
            .sheet(isPresented: $showTasks) { TaskListView(model: model) }
            .sheet(isPresented: $showSettings) { CoachSettingsView(model: model) }
            .alert("TUS", isPresented: Binding(get: { studyStartProblem != nil }, set: { if !$0 { studyStartProblem = nil } }),
                   presenting: studyStartProblem) { _ in
                Button("TUS'a geç") { studyStartProblem = nil; openStudy?() }
                Button("Tamam", role: .cancel) { studyStartProblem = nil }
            } message: { Text($0) }
            .modifier(StartProblemAlert(model: model))

            .modifier(AheadDoneQuestions(model: model))
            .sheet(item: $doneTarget) { target in MarkDoneView(model: model, item: target.item) }



            .onChange(of: model.previewRequested) { _, requested in
                guard requested else { return }
                model.previewRequested = false
                if model.historyDay == nil && !showTasks && !settingsOpen && doneTarget == nil { showPreview = true }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    visit += 1
                    model.refreshClock()
                    model.nextQuote()
                    model.syncPlanNotifications(askPermission: false)
                }
            }

            .onAppear {
                guard model.previewRequested else { return }
                model.previewRequested = false
                if model.historyDay == nil && !showTasks && !settingsOpen && doneTarget == nil { showPreview = true }
            }
            .task {
                model.nextQuote()
                model.syncPlanNotifications(askPermission: false)
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    guard !Task.isCancelled else { break }
                    model.refreshClock()
                }
            }
        }
        .environment(\.locale, Locale(identifier: "tr_TR"))
    }



    private var layout: HomeLayout { HomeLayout.read(layoutText) }

    private var content: some View {
        let board = model.board(activeTaskID: activeTaskID)
        let parts = layout.shown(sessionOpen: study.openTimer.map { $0.status != .finished } ?? false,
                                 planOpen: board.map { !$0.items.isEmpty } ?? false)
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                OtherDeviceTimerBanner()
                if model.nowMinute >= 1440, let notice, let day = model.day, let next = try? day.adding(days: 1) {
                    Label(notice.replacingOccurrences(of: "Yarın:", with: TodayText.recordDay(next.description) + " ·"),
                          systemImage: "calendar").font(.subheadline)
                }
                notices(board)

                if !parts.contains(.plan) { eventLines(dayEvents) }
                ForEach(parts, id: \.self) { part in partView(part, board: board) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)


            .padding(.bottom, 96)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await refresh() }
    }

    @ViewBuilder private func partView(_ part: HomeLayout.Part, board: TodayBoard?) -> some View {
        switch part {
        case .timer: StudyClockCard(study: study)
        case .rings:
            VStack(alignment: .leading, spacing: 8) {
                DayRingsRow(rings: rings, day: dayShare)
                if let schoolAcademicLine {
                    Text(schoolAcademicLine).font(.subheadline).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        case .plan: planSection(board)
        case .habits: HabitsCard(model: model)
        case .notes: notesSection
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 4) {
            Text("Bugün").font(.largeTitle.bold()).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if model.canUndo { headerIcon("arrow.uturn.backward", "Planı geri al") { model.undo() } }
            if let openThoughts { headerIcon("lightbulb", "Aklıma geldi", action: openThoughts) }


            if let openCalendar {
                headerIcon("calendar", "Takvim") {
                    if eventModel != nil, let day = model.day { agendaDay = LifeCalendarCard.SelectedDay(day: day) } else { openCalendar() }
                }
            }
            Menu {
                Button("Ana ekranı düzenle", systemImage: "square.grid.2x2") { showLayout = true }
                Button("Günün ayarları", systemImage: "slider.horizontal.3") { showDaySettings = true }
                Button("Bugünün işleri", systemImage: "list.bullet") { showTasks = true }
                Button("Alışkanlıklar", systemImage: "checkmark.seal") { showHabits = true }
                Button("Kalkış saati", systemImage: "sunrise") { showWake = true }
                Button(model.awayToday == nil ? "Tatil / şehir dışı" : "Tatildesin", systemImage: "airplane") { showAway = true }
                #if canImport(EventKit)
                if model.acceptedPlan != nil { Button("Planı takvime yaz", systemImage: "calendar.badge.plus") { showCalendarExport = true } }
                #endif
            } label: { Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 44, height: 44) }
            .foregroundStyle(Theme.muted)
            .accessibilityLabel("Bugün menüsü")
            AppSettingsButton(fallback: { showSettings = true })
        }
    }


    @ViewBuilder private func notices(_ board: TodayBoard?) -> some View {
        if let away = model.awayToday {
            Label("Tatildesin" + (away.note.map { " · \($0)" } ?? ""), systemImage: "airplane").font(.subheadline).foregroundStyle(Theme.muted)
        }
        if let openThoughts, thoughtDoubles > 0 {
            Button(action: openThoughts) { Label("Aklıma geldi: \(thoughtDoubles) not iki ayrı şeye çevrilmiş, bak", systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(Theme.warning) }
                .buttonStyle(.plain)
        }
        if let openThoughts, let n = model.state?.openThoughts.count, n > 0 {
            Button(action: openThoughts) { Label("Aklıma geldi: \(n) not bekliyor", systemImage: "lightbulb").font(.subheadline).foregroundStyle(Theme.muted) }
                .buttonStyle(.plain)
        }

        if let message = model.message, message != model.localConflict { Card(tint: Theme.warning) { Text(message) } }

        if let offer = model.lessonOffer {
            Card(tint: Theme.accent) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(offer.text)
                    HStack(spacing: 8) {
                        Button("Başlat") { model.acceptLessonOffer() }.buttonStyle(ThemePrimaryButtonStyle())
                        Button("Hayır") { model.refuseLessonOffer() }.buttonStyle(.bordered)
                    }
                }
            }
        }
        if let issue = model.localConflict {
            Card(tint: Theme.warning) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(issue)
                    Button("Plana bak") { showPreview = true }.buttonStyle(.bordered)
                }
            }
        } else if let changes = model.listChanges {
            Card(tint: Theme.accent) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(TodayScreenModel.listChangeLine(changes))
                    Button("Planı güncelle") { showPreview = true }.buttonStyle(ThemePrimaryButtonStyle())
                }
            }
        } else if let board, model.shouldAskAboutPassed(board) { passedQuestion(board) }
        if enableNotifications != nil && !notificationsOn
            && !NotificationSwitch.offCardHidden(dismissedAt: notificationCardDismissedAt) { notificationCard }
        if notificationsOn && NotificationPermissionState.shared.denied { NotificationDeniedCard() }
    }

    @ViewBuilder private var notesSection: some View {
        let lines = [model.nowMinute >= 1440 ? nil : notice, model.dailyLine.map { "“\($0)”" }].compactMap { $0 }
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(lines, id: \.self) { Text($0).font(.subheadline).foregroundStyle(Theme.muted) }
            }
        }
    }




    private var showsTimes: Bool { model.day.flatMap { model.state?.planForm(on: $0) }?.showsTimes ?? true }

    @ViewBuilder private func planSection(_ board: TodayBoard?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Bugünün planı").font(.title3.weight(.bold)).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Spacer()
                if board != nil && model.carriedEnd == nil {
                    Button { showMorning = true } label: {
                        Image(systemName: "square.and.pencil").frame(width: 44, height: 44)
                    }.accessibilityLabel("Günümü planla")
                }
            }
            eventLines(model.appleCalendar.missing(dayEvents, title: \.title, minute: \.minute))
            if let board {
                if board.needsAttention {
                    Button { showPreview = true } label: { Label("Bir çakışma kararını bekliyor", systemImage: "exclamationmark.circle") }
                        .foregroundStyle(Theme.warning)
                }
                allDayLine
                let rows = Self.rows(board, calendar: model.appleCalendar.entries, fixed: fixedTimeline)
                    .filter { $0.isDone || !model.leftTheList($0.id) }
                if rows.isEmpty && dayEvents.isEmpty { Text("Planda iş yok.").foregroundStyle(Theme.muted) }
                VStack(spacing: 0) {
                    ForEach(rows) { row in planRow(row, current: board.current) }
                }
                leftOutLines
                UntimedJobs(model: model, start: model.carriedEnd == nil ? startFromPlan : nil)
                OverflowJobs(model: model, start: startFromPlan)

                if model.carriedEnd != nil {
                    Button { showMorning = true } label: { Text("Günümü planla").frame(maxWidth: .infinity) }.buttonStyle(ThemePrimaryButtonStyle()).padding(.top, 6)
                }
            } else {
                emptyPlan
            }
        }
        .confirmationDialog(deleting.map { "“\($0.title)” silinsin mi?" } ?? "", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { target in
            Button("Sil", role: .destructive) { delete(target) }
        } message: { target in
            Text(target.everyDay ? "Yalnız bugünden kalkar; öbür günlerde kalır." : "Tamamlanmış kayıtların değişmez.")
        }
        .alert(earlyTick.map { "“\($0.title)” şimdiden yapıldı mı?" } ?? "", isPresented: Binding(
            get: { earlyTick != nil }, set: { if !$0 { earlyTick = nil } }), presenting: earlyTick) { tick in
            Button("Evet, yapıldı") {
                withAnimation(Theme.spring) { _ = model.confirmEarlyFixed(tick.block, askedOn: tick.day) }
            }
            Button("Vazgeç", role: .cancel) {}
        } message: { tick in
            Text("Saati \(tick.clock), henüz gelmedi. Yapıldı dersen bugünün kaydına da yazılır.")
        }
    }


    private func eventTime(_ e: LifePilotState.PlanningDayEvent) -> String {
        guard let minute = e.event.minute else { return "Saat yok" }
        return (e.isNextDate ? MyappPilotApp.shortDay(e.event.day) + " " : "") + TodayText.clock(minute % 1440)
    }




    @ViewBuilder private func eventLines(_ events: [LifePilotState.PlanningDayEvent]) -> some View {
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Etkinlikler").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                ForEach(events) { event in

                    Button { agendaDay = event.event.localDay.map { LifeCalendarCard.SelectedDay(day: $0) } } label: {
                        HStack(spacing: 10) {
                            Text(eventTime(event))
                                .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.muted)
                            Image(systemName: "calendar.badge.clock").foregroundStyle(Theme.accent)
                                .accessibilityHidden(true)
                            Text(event.title).font(.subheadline).foregroundStyle(Theme.text)
                            if let start = event.event.minute, let length = event.event.durationMinutes {
                                Text("– " + TodayText.clock((start + length) % 1440)).font(.subheadline).foregroundStyle(Theme.muted)
                            }
                            Spacer(minLength: 0)
                            if eventModel != nil {
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(eventModel == nil)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("Takvimde bu günü açar")
                    if let eventModel, event.event.minute != nil {
                        EventTimeButton(model: eventModel, event: event.event)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        }
    }

    @ViewBuilder private var emptyPlan: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { showMorning = true } label: { Text("Günümü planla").frame(maxWidth: .infinity) }.buttonStyle(ThemePrimaryButtonStyle())
            let timed = model.tasks.filter { $0.untimed != true }.count
            if timed > 0 { Button("Listedeki \(timed) işten plan çıkar") { showPreview = true } }
            UntimedJobs(model: model)
            leftOutLines
            let entries = model.appleCalendar.entries
            if !entries.isEmpty || !model.appleCalendar.allDay.isEmpty {
                allDayLine
                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in fixedRow(entry, id: nil, area: .accent) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }


    private func area(_ title: String, _ id: RecordID?) -> ThemePalette.Slot {
        if let id, model.isStudyTask(id) { return .tus }
        if CoachPilotState.isTraining(title) { return .sport }
        let words = TaskShaping.matchKey(title)
        if words.contains("bateri") || words.contains("davul") { return .drums }
        if ["kahvalti", "yemek", "yemegi", "ogle", "smoothie", "bar", "ara ogun"].contains(where: words.contains) { return .food }
        if words.contains("uyku") || words.contains("yatis") { return .sleep }
        return .accent
    }

    @ViewBuilder private func planRow(_ row: Row, current: TodayItem?) -> some View {
        if let entry = row.calendar { fixedRow(entry, id: nil, area: .accent) }
        else if let entry = row.fixed { fixedRow(entry, id: row.id, area: area(entry.title, nil)) }
        else { taskRow(row, current: current) }
    }

    private func taskRow(_ row: Row, current: TodayItem?) -> some View {
        let title = displayPlanTitle(row.id), slot = area(title, row.id)
        let now = !row.isDone && row.item != nil && row.item?.taskID == current?.taskID
        let passed = row.item?.state == .timePassed && !row.isDone && showsTimes
        let fromRecord = row.isDone && model.autoTickedIDs.contains(row.id.rawValue)
        let range = row.isDone ? (row.doneRange ?? row.item?.range) : row.item?.range
        let said = model.saidMinutes[row.id.rawValue]
        let length = said ?? range.map { $0.end - $0.start }

        let meal = !row.isDone && model.mealIDs.contains(row.id.rawValue)
        let clock: String? = showsTimes && !fromRecord && said == nil && !meal ? range.map { TodayText.clock($0.start) } : nil
        let state = row.isDone ? "yapıldı" : now && showsTimes ? row.item.map { remainingText($0.range) } : passed ? "saati geçti" : meal ? "acıkınca" : nil
        let isStudy = model.isStudyTask(row.id)
        return SwipeRow(actions: taskActions(row, title: title), tap: isStudy ? openStudy : slot == .accent ? nil : { openArea?(slot) }) {
            PlanRow(clock: clock, showsClock: showsTimes, title: title, detail: [length.map { TodayText.duration($0) }, state].compactMap { $0 }.joined(separator: " · "),
                    slot: slot, isDone: row.isDone, isNow: now && showsTimes, warns: passed, isLocked: row.item?.isLocked == true) {
                if let item = row.item, !row.isDone {
                    if isStudy, study.openTimer.map({ $0.status == .finished }) ?? true {
                        rowButton("play.circle.fill", "Başlat: \(title)", slot) { startFromPlan(row.id) }
                    } else if !isStudy, !meal, showsTimes, !now {
                        rowButton("play.circle.fill", "Şimdi başla: \(title)", slot) { withAnimation(Theme.spring) { _ = model.startNow(row.id.rawValue) } }
                    }
                    rowButton("circle", "Tamamla: \(title)", slot) { withAnimation(Theme.spring) { model.markDoneAsPlanned(item) } }
                } else {
                    rowButton("checkmark.circle.fill", "Geri al: \(title)", .food) { withAnimation(Theme.spring) { model.unmarkDone(row.id) } }
                }
            }
        }
        .sensoryFeedback(.success, trigger: row.isDone)
        .contextMenu { taskMenu(row, title: title) }
    }

    private func rowButton(_ symbol: String, _ label: String, _ slot: ThemePalette.Slot, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Theme.areaText(slot)).frame(width: 40, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func editTime(_ row: Row, title: String) {
        let r = row.isDone ? (row.doneRange ?? row.item?.range) : row.item?.range
        let start = r?.start ?? model.nowMinute, end = r?.end ?? min(model.nowMinute + 30, 25 * 60)
        fixTarget = row.isDone ? .done(row.id, title: title, start: start, end: end) : .move(row.id, title: title, start: start, end: end)
    }

    private func taskActions(_ row: Row, title: String) -> [SwipeAction] {
        let edit = SwipeAction(title: "Düzenle", systemImage: "pencil", tint: Theme.accent) { editTime(row, title: title) }
        guard !row.isDone else { return [edit] }
        return [edit, SwipeAction(title: "Sil", systemImage: "trash", tint: Theme.warning) {
            deleting = Deleting(id: row.id, title: title, fixed: false, everyDay: model.isRoutineTask(row.id.rawValue))
        }]
    }

    @ViewBuilder private func taskMenu(_ row: Row, title: String) -> some View {
        if let item = row.item, !row.isDone {
            Button("Tamamlandı, süresini gireyim", systemImage: "clock") { doneTarget = DoneTarget(item: item) }
            Button("Saatini değiştir", systemImage: "clock.arrow.circlepath") { editTime(row, title: title) }

            if item.isLocked || !model.mealIDs.contains(row.id.rawValue) {
                Button(item.isLocked ? "Kilidi aç" : "Bu saate kilitle", systemImage: item.isLocked ? "lock.open" : "lock") {
                    model.setLocked(item.taskID, !item.isLocked)
                }
            }
            Button("Saatsiz yap", systemImage: "clock.badge.xmark") { model.setUntimed(model.undoneParts(row.id.rawValue), true) }
            #if canImport(EventKit)
            if !model.mealIDs.contains(row.id.rawValue) { CalendarMenuButtons(item: model.calendarItem(for: item)) }
            #endif
            Button("Sil", systemImage: "trash", role: .destructive) {
                deleting = Deleting(id: row.id, title: title, fixed: false, everyDay: model.isRoutineTask(row.id.rawValue))
            }
        } else if row.isDone {
            Button("Saatini düzelt", systemImage: "clock.arrow.circlepath") { editTime(row, title: title) }
            Button("Geri al", systemImage: "arrow.uturn.backward") { model.unmarkDone(row.id) }
        }
    }


    @ViewBuilder private func fixedRow(_ entry: CalendarBusy.Entry, id: RecordID?, area slot: ThemePalette.Slot) -> some View {
        let mark = id.flatMap { model.fixedMark($0) }
        let now = entry.start <= model.nowMinute && model.nowMinute < entry.end && mark == nil
        let note = id == nil ? "takvim" : mark == .done ? "yapıldı" : mark == .skipped ? "gitmedin" : nil
        let line = PlanRow(clock: TodayText.clock(entry.start), showsClock: true, title: entry.title,
                           detail: [TodayText.duration(entry.end - entry.start), note].compactMap { $0 }.joined(separator: " · "),
                           slot: slot, isDone: mark != nil, isNow: now, warns: false, isLocked: false) {
            if let id {
                rowButton(mark == .done ? "checkmark.circle.fill" : "circle", (mark == nil ? "Tamamla: " : "Geri al: ") + entry.title,
                          mark == .done ? .food : slot) {
                    if mark == nil, entry.start > model.nowMinute, let day = model.day, let block = model.fixedBlock(id)?.block {
                        earlyTick = EarlyTick(block: block, clock: TodayText.clock(entry.start), day: day)
                    } else {
                        withAnimation(Theme.spring) { _ = model.markFixed(id, mark == nil ? .done : nil) }
                    }
                }
            }
        }
        if let id, let block = model.fixedBlock(id) {
            let target = Deleting(id: id, title: entry.title, fixed: true, everyDay: block.everyDay)
            SwipeRow(actions: [
                SwipeAction(title: "Düzenle", systemImage: "pencil", tint: Theme.accent) { fixTarget = .fixed(block.block, everyDay: block.everyDay) },
                SwipeAction(title: "Sil", systemImage: "trash", tint: Theme.warning) { deleting = target },
            ], tap: slot == .accent ? nil : { openArea?(slot) }) { line }
            .contextMenu {
                if mark != .skipped { Button("Gitmedim / yapmadım", systemImage: "xmark.circle") { model.markFixed(id, .skipped) } }
                if mark != nil { Button("İşareti kaldır", systemImage: "arrow.uturn.backward") { model.markFixed(id, nil) } }
                Button("Düzenle", systemImage: "pencil") { fixTarget = .fixed(block.block, everyDay: block.everyDay) }
                Button("Sil", systemImage: "trash", role: .destructive) { deleting = target }
            }
        } else {
            line
        }
    }

    private struct Deleting { let id: RecordID; let title: String; let fixed: Bool; let everyDay: Bool }

    private func delete(_ target: Deleting) {
        if target.fixed {
            if let f = model.fixedBlock(target.id), let problem = model.removeFixedToday(f) { model.message = problem }
        } else {
            model.removeTask(target.id)
        }
    }



    private func startFromPlan(_ id: RecordID) {
        let before = study.openTimer?.sessionID
        defer { if let now = study.openTimer?.sessionID, now != before { model.linkTimer(now.rawValue, to: id) } }
        guard let title = model.studyTaskTitle(id), let choice = studyStart?(title), case .start = choice, let startStudy else {
            study.startFree()
            return
        }
        studyStartProblem = startStudy(choice)
    }



    private func headerIcon(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.medium)).frame(width: 44, height: 44)
        }
        .foregroundStyle(Theme.muted)
        .accessibilityLabel(label)
    }

    private var dayPickerLayout: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { dayPickers }
            VStack(alignment: .leading, spacing: 12) { dayPickers }
        }
    }
    @ViewBuilder private var dayPickers: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Enerji").font(.caption).foregroundStyle(Theme.muted)
            Picker("Gün tipi", selection: Binding(get: { model.dayType },
                                                  set: { model.setDay(type: $0, level: nil) })) {
                ForEach(Self.dayTypes(current: model.dayType), id: \.self) {
                    Text(TodayText.dayType($0)).tag($0)
                }
            }
            .pickerStyle(.segmented)
        }
        studyDayPicker
        untilPicker
    }


    private var untilPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Bu gece kaça kadar", selection: Binding(get: { model.until }, set: { model.setUntil($0) })) {
                Text("Her zamanki gibi").tag(Int?.none)
                ForEach(Self.nightEnds(model.until), id: \.self) { Text(TodayText.clock($0 % (24 * 60))).tag(Int?.some($0)) }
            }

        }
    }

    private var timing: Bool { study.openTimer.map { $0.status != .finished } ?? false }



    private struct MorningKey: Equatable { let day: LocalDay?; let nightOver, timing: Bool; let visit: Int }

    private static func nightEnds(_ chosen: Int?) -> [Int] {
        let hours = [26, 27, 28, 29].map { $0 * 60 }
        return hours.contains(chosen ?? hours[0]) ? hours : hours + [chosen ?? 0]
    }



    private var studyDayPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.studyDay.map { "Gün · " + $0.referenceText + " (hedef değil)" } ?? "Gün")
                .font(.caption).foregroundStyle(Theme.muted)
            Picker("Gün", selection: Binding(get: { model.studyDay }, set: { model.setStudyDay($0) })) {
                Text("Seçilmedi").tag(StudyDayKind?.none)
                ForEach(StudyDayKind.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
            }
            .pickerStyle(.segmented)
        }
    }


    private var notificationCard: some View {
        Card(tint: Theme.warning) {
            VStack(alignment: .leading, spacing: 10) {
                Label("Hatırlatmalar kapalı. Tekrar ve plan bildirimleri için aç.", systemImage: "bell.slash")
                    .font(.headline)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { notificationButtons }
                    VStack(alignment: .leading, spacing: 10) { notificationButtons }
                }
            }
        }
    }

    @ViewBuilder private var notificationButtons: some View {
        Button {
            notificationsOn = true
            _ = NotificationSwitch.bump()
            enableNotifications?()
        } label: {
            Label("Bildirimleri aç", systemImage: "bell.badge")
        }
        .buttonStyle(ThemePrimaryButtonStyle())
        Button("Gösterme") { notificationCardDismissedAt = Date().timeIntervalSince1970 }
            .buttonStyle(.bordered)
    }


    private func passedQuestion(_ board: TodayBoard) -> some View {
        Card(tint: Theme.warning) {
            VStack(alignment: .leading, spacing: 12) {
                Label(board.timePassed.count == 1
                      ? "“\(displayPlanTitle(board.timePassed[0].taskID))” işinin saati geçti."
                      : "\(board.timePassed.count) işin saati geçti.",
                      systemImage: "clock.badge.exclamationmark")
                    .font(.headline)
                Text("Günün kalanını şu andan itibaren yeniden düzenleyeyim mi?")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { passedButtons }
                    VStack(alignment: .leading, spacing: 10) { passedButtons }
                }
            }
        }
        .confirmationDialog("Neden?", isPresented: Binding(get: { postponing != nil },
                                                           set: { if !$0 { postponing = nil } }),
                            titleVisibility: .visible) {


            if let ids = postponing {
                ForEach(PostponeReason.allCases, id: \.self) { reason in
                    Button(reason.title) { model.leavePassedForTomorrow(reason: reason, taskIDs: ids) }
                }
                Button("Sebep yazmadan bırak") { model.leavePassedForTomorrow() }
                Button("Vazgeç", role: .cancel) {}
            }
        } message: {
            Text("İstersen bir sebep seç; haftalık özette görünür.")
        }
    }

    @ViewBuilder private var passedButtons: some View {
        Button { showPreview = true } label: {
            Label("Evet, yeniden düzenle", systemImage: "arrow.clockwise")
        }
        .buttonStyle(ThemePrimaryButtonStyle())
        Button { postponing = model.passedTaskIDs } label: {
            Label("Hayır, böyle kalsın", systemImage: "moon")
        }
        .buttonStyle(.bordered)
    }





    struct Row: Identifiable {
        let id: RecordID
        let item: TodayItem?
        let doneRange: MinuteRange?
        let isDone: Bool
        var calendar: CalendarBusy.Entry? = nil
        var fixed: CalendarBusy.Entry? = nil
        var sortKey: Int { item?.range.start ?? doneRange?.start ?? calendar?.start ?? fixed?.start ?? -1 }
    }




    static func rows(_ board: TodayBoard, calendar: [CalendarBusy.Entry] = [],
                     fixed: [(id: RecordID, entry: CalendarBusy.Entry)] = []) -> [Row] {
        let doneIDs = Set(board.done.map(\.taskID))
        let itemIDs = Set(board.items.map(\.taskID))
        var rows = board.items.map { item in
            Row(id: item.taskID, item: item,
                doneRange: board.done.first { $0.taskID == item.taskID }?.recordedRange,
                isDone: doneIDs.contains(item.taskID) || item.state == .done)
        }
        for d in board.done where !itemIDs.contains(d.taskID) {
            rows.append(Row(id: d.taskID, item: nil, doneRange: d.recordedRange, isDone: true))
        }
        for (index, entry) in calendar.enumerated() {
            let id = UUID(uuidString: String(format: "CA1E0DA5-0000-4000-9000-%012X", index)) ?? UUID()
            rows.append(Row(id: RecordID(id), item: nil, doneRange: nil, isDone: false, calendar: entry))
        }
        for block in fixed {
            rows.append(Row(id: block.id, item: nil, doneRange: nil, isDone: false, fixed: block.entry))
        }
        return rows.sorted { $0.sortKey < $1.sortKey }
    }

    private var fixedTimeline: [(id: RecordID, entry: CalendarBusy.Entry)] {
        guard let plan = model.acceptedPlan, let day = model.day, let state = model.state else { return [] }
        let record = state.record(for: day)
        let names = Dictionary((state.settings.everyDay + record.fixed + (record.accepted.last?.input.fixed ?? []))
                                .map { ($0.id, $0.title) }, uniquingKeysWith: { _, b in b })
        var seen = Set<RecordID>()
        let result: [(id: RecordID, entry: CalendarBusy.Entry)] = plan.blocks.compactMap { b in


            guard b.kind != .completed, !CalendarBusy.isCalendarBlock(b.id.rawValue),
                  state.fixedMark(b.id.rawValue, on: day) != .skipped,
                  seen.insert(b.id).inserted else { return nil }
            return (b.id, .init(title: names[b.id.rawValue] ?? "Korunan zaman",
                                start: b.range.start, end: b.range.end))
        }
        return result
    }






    private var leftOutFixed: [(id: RecordID, title: String)] {
        guard let day = model.day, let state = model.state else { return [] }
        let record = state.record(for: day)
        let own = record.fixed.filter { state.fixedMark($0.id, on: day) == nil }
        var seen = Set<UUID>()
        return (state.settings.fixed(on: day) + record.fixed).compactMap { b in
            guard state.fixedMark(b.id, on: day) == .skipped, seen.insert(b.id).inserted,
                  !(record.fixed.allSatisfy { $0.id != b.id } && own.contains { CoachPilotState.sameFixedName($0.title, b.title) })
            else { return nil }
            return (RecordID(b.id), b.title)
        }
    }

    @ViewBuilder private var leftOutLines: some View {


        let shownDay = model.day
        ForEach(leftOutFixed, id: \.id) { left in
            HStack(spacing: 8) {
                Text("“\(left.title)” bugünden çıkarıldı").font(.footnote).foregroundStyle(Theme.muted)
                Spacer(minLength: 4)


                Button("Geri al") {
                    guard let shown = shownDay else { return }
                    withAnimation(Theme.spring) {
                        _ = model.markFixed(left.id, nil, shownOn: shown) { s, today in s.fixedMark(left.id.rawValue, on: today) == .skipped }
                    }
                }
                    .font(.footnote.weight(.semibold))
            }
            .accessibilityElement(children: .contain)
        }
    }

    private func displayPlanTitle(_ id: RecordID) -> String { model.dashboardTitle(id) }


    @ViewBuilder private var allDayLine: some View {
        let names = model.appleCalendar.allDay
        if !names.isEmpty {
            Button { agendaDay = model.day.map { LifeCalendarCard.SelectedDay(day: $0) } } label: {
                Label("Tüm gün: " + names.joined(separator: " · "), systemImage: "calendar")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(eventModel == nil)
            .accessibilityHint("Takvimde bu günü açar")
            .padding(.bottom, 8)
        }
    }






    static func dayTypes(current: DayType) -> [DayType] {
        current == .shift ? [.normal, .shift, .lowEnergy] : [.normal, .lowEnergy]
    }


    private func remainingText(_ r: MinuteRange) -> String {
        let left = max(r.end - model.nowMinute, 0)
        return left == 0 ? "planlanan süre doldu" : "\(TodayText.duration(left)) kaldı"
    }
}



private struct Card<Content: View>: View {
    var tint: Color?
    var prominent = false
    let content: Content

    init(tint: Color? = nil, prominent: Bool = false, @ViewBuilder content: () -> Content) {
        self.tint = tint
        self.prominent = prominent
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(prominent ? 20 : 16)
            .background {

                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(Theme.card)
                    .overlay {
                        if let tint {
                            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                                .fill(tint.opacity(prominent ? 0.14 : 0.09))
                        }
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(tint?.opacity(0.35) ?? Theme.separator, lineWidth: 0.5)
            }
    }
}

struct DoneTarget: Identifiable {
    let item: TodayItem
    var id: RecordID { item.taskID }
}






private struct MorningCheckInView: View {
    @Bindable var model: TodayScreenModel
    @Environment(\.dismiss) private var dismiss
    let events: [LifePilotState.PlanningDayEvent]
    let submit: ((String, UUID, LocalDay) -> String?)?
    let queued: () -> Void
    @State private var text = ""
    @State private var writing = true
    @State private var date: LocalDay?
    @State private var tap = UUID()
    @State private var discard = false
    @FocusState private var focused: Bool
    @State private var studyMinutes: Int
    @State private var targetChosen: Bool

    @State private var noStudy = false
    @State private var tired: Bool
    @State private var preparation: Int
    @State private var extras: [Extra] = []
    @State private var flexible: [Flexible] = []
    @State private var routineRecommendations: [MorningRoutineTimingRecommendation] = []
    @State private var routineChoices: [UUID: Int] = [:]
    @State private var shown: TodayScreenModel.DayProposal?
    @State private var error: String?
    @State private var saving = false

    private struct Extra: Identifiable {
        let id = UUID()
        var title = ""
        var start = ""
        var end = ""
    }

    private struct Flexible: Identifiable {
        let id = UUID()
        var title: String
        var minutes: Int
        var must = false

        var fixedStart: Int? = nil
    }

    init(model: TodayScreenModel, events: [LifePilotState.PlanningDayEvent],
         submit: ((String, UUID, LocalDay) -> String?)?, queued: @escaping () -> Void) {
        self.model = model
        self.events = events
        self.submit = submit
        self.queued = queued
        _date = State(initialValue: model.day)




        let known = model.morningStudyPrefill


        _studyMinutes = State(initialValue: known ?? model.morningStudyProposal ?? 60)
        _targetChosen = State(initialValue: known != nil)
        _tired = State(initialValue: model.dayType == .lowEnergy)
        _preparation = State(initialValue: model.state?.settings.timeRules?.wakeBufferMinutes ?? 0)
        _routineRecommendations = State(initialValue: model.day.flatMap { day in
            model.state?.morningRoutineTimingRecommendations(on: day, nowMinute: model.nowMinute)
        } ?? [])
    }

    var body: some View {
        NavigationStack {
            Group {
                if writing && shown == nil { editor }
                else { details }
            }
            .navigationTitle(shown != nil ? "Plan önizlemesi" : writing ? "Günümü planla" : "Plan ayarları")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {


                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Tamam") {
                        _ = UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button(shown != nil ? "Düzenle" : writing ? "Kapat" : "Geri") {
                        if shown != nil { shown = nil; error = nil }
                        else if !writing { writing = true; error = nil }
                        else if !clean.isEmpty { discard = true }
                        else { dismiss() }
                    }
                }
                if writing && shown == nil {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button("Plan ayarları", systemImage: "slider.horizontal.3") { writing = false; error = nil }
                        } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Diğer seçenekler")
                    }
                }
            }
            .interactiveDismissDisabled(!clean.isEmpty || saving)
            .confirmationDialog("Yazdığın plan silinsin mi?", isPresented: $discard, titleVisibility: .visible) {
                Button("Taslağı sil", role: .destructive) { dismiss() }
                Button("Yazmaya devam et", role: .cancel) {}
            }
        }
    }

    private var clean: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var editor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let date { Text(TodayText.dayName(date)).font(.title2.bold()).foregroundStyle(Theme.text) }
                ForEach(events) { row in
                    HStack {
                        Image(systemName: "calendar.badge.clock").foregroundStyle(Theme.accent)
                        Text(row.title).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text((row.isNextDate ? MyappPilotApp.shortDay(row.event.day) + " " : "") + row.event.hoursText)
                            .font(.footnote).foregroundStyle(Theme.muted)
                    }.padding(14).background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
                }
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $text)
                        .scrollContentBackground(.hidden).focused($focused)
                        .foregroundStyle(Theme.text)
                        .frame(minHeight: 200, idealHeight: 244)
                        .accessibilityLabel("Gün planın")
                    if text.isEmpty {
                        Text("Bugün neler yapacaksın?").foregroundStyle(Theme.muted)
                            .padding(.horizontal, 5).padding(.top, 8).allowsHitTesting(false)
                    }
                }
                .padding(14)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(focused ? Theme.accent : Theme.separator, lineWidth: 1))
                .onChange(of: text) { _, _ in error = nil }
                if let error { Text(error).foregroundStyle(Theme.warning).font(.subheadline) }
                if let date, model.planningDay(of: Date()) != date {
                    Button("Yeni güne geçir") { self.date = model.planningDay(of: Date()); error = nil }
                }
                if submit != nil {
                    Button { sendPlan() } label: {
                        Label("Koç’a gönder", systemImage: "arrow.up.circle.fill").frame(maxWidth: .infinity)
                    }.buttonStyle(ThemePrimaryButtonStyle()).disabled(clean.isEmpty || saving)
                }
                Button { previewText() } label: {
                    Label("Saatli planı önizle", systemImage: "clock").frame(maxWidth: .infinity, minHeight: 46)
                }.foregroundStyle(Theme.accent).disabled(clean.isEmpty || saving)
            }
            .padding(20).frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .background(Theme.background).scrollDismissesKeyboard(.interactively)
    }

    private func sendPlan() {
        guard !saving, !clean.isEmpty, let submit, let date else { return }
        guard model.planningDay(of: Date()) == date else { error = "Gün değişti. Tarihi kontrol et."; return }
        saving = true
        if let problem = submit(clean, tap, date) { error = problem; saving = false; return }
        focused = false
        queued()
        dismiss()
    }

    private func previewText() {
        guard let date, model.planningDay(of: Date()) == date else { self.error = "Gün değişti. Tarihi kontrol et."; return }
        do {
            guard let p = try model.previewWritten(clean, for: date) else {
                self.error = "Saatler çakışıyor veya mevcut bir iş değişiyor. Planı kontrol et."; return
            }
            self.error = nil
            shown = p
        } catch let conflict as TodayScreenModel.WrittenReservationConflict {
            self.error = conflict.reason
        } catch WrittenPlan.Problem.line(let n) {
            self.error = "\(n). satır okunamadı. Her satır saatle başlasın, örneğin: 09:00–10:00 TUS. Bir TUS bloğu 5–150 dk olabilir."
        } catch WrittenPlan.Problem.overlap(let n) {
            self.error = "\(n). satır başka bir işle çakışıyor."
        } catch WrittenPlan.Problem.past(let n) {
            self.error = "\(n). satırın başlangıcı geçmiş."
        } catch { self.error = "Her satıra saat aralığı ve iş adı yaz." }
    }

    private var details: some View {
        Form { Group {
                if let shown {
                    preview(shown)
                } else {

                    Section {
                        studyTargetRows
                    } header: { Text("Bugünkü ders süresi") }
                    Section {


                        let ahead: [AheadPlan.Row] = model.aheadKnown
                        if !ahead.isEmpty {
                            Text("Önceden girdiklerin").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                            ForEach(ahead, id: \.id) { row in
                                LabeledContent(row.title, value: aheadValue(row))
                            }
                        }
                        if let day = model.day, let state = model.state {
                            let fixed = (state.settings.fixed(on: day) + state.record(for: day).fixed)
                                .filter { !DayIntent.isAheadTaskID($0.id) }
                            ForEach(fixed, id: \.id) { b in
                                LabeledContent(b.title, value: "\(TodayText.clock(b.start))–\(TodayText.clock(b.end))")
                            }
                        }
                        ForEach(Array(model.calendarLines(showTitles: true).enumerated()), id: \.offset) { _, line in Text(line) }
                        if !model.tasks.isEmpty {
                            DisclosureGroup("Listendeki \(model.tasks.count) iş korunur") {
                                ForEach(model.tasks, id: \.id) { t in
                                    LabeledContent(t.title, value: TodayText.duration(t.minutes))
                                }
                            }
                        }
                    } header: { Text("Bugün zaten belli olanlar") }
                    if !routineRecommendations.isEmpty {
                        Section("Rutin süre önerileri") {
                            ForEach(routineRecommendations) { recommendation in
                                VStack(alignment: .leading, spacing: 8) {
                                    LabeledContent(recommendation.task.title,
                                                   value: TodayText.duration(recommendation.task.minutes))
                                    Text("Son 28 günde \(recommendation.evidence.distinctDayCount) ölçülmüş gün: ort. \(recommendation.evidence.learnedDurationMinutes ?? recommendation.suggestedMinutes) dk.")
                                        .font(.footnote).foregroundStyle(Theme.muted)
                                    Toggle("Bugünkü süreyi değiştir", isOn: Binding(
                                        get: { routineChoices[recommendation.id] != nil },
                                        set: { selected in
                                            routineChoices[recommendation.id] = selected ? recommendation.suggestedMinutes : nil
                                        }))
                                    if routineChoices[recommendation.id] != nil {
                                        DurationField(title: "Bugün",
                                                      minutes: Binding(
                                                          get: { routineChoices[recommendation.id] ?? recommendation.suggestedMinutes },
                                                          set: { routineChoices[recommendation.id] = $0 }),
                                                      range: 5...360)
                                    }
                                }
                            }
                        }

                    }
                    Section("Hazırlık") {
                        Toggle("Bugün yorgunum", isOn: $tired)
                        HStack {
                            ForEach([0, 15, 30], id: \.self) { minutes in
                                Button("\(minutes) dk") { preparation = minutes }
                                    .buttonStyle(.bordered)
                                    .tint(preparation == minutes ? Theme.accent : .secondary)
                                    .accessibilityAddTraits(preparation == minutes ? .isSelected : [])
                            }
                        }
                        DurationField(title: "Derse kadar", minutes: $preparation, range: 0...180)

                    }
                    Section {
                        Button("Planı gör") { makePreview() }
                            .disabled(!targetChosen)
                    }
                }
                if let error { Section { Text(error).foregroundStyle(Theme.warning) } }
            }.listRowBackground(Theme.card) }
            .themedList()
    }



    @ViewBuilder private var studyTargetRows: some View {


        let reference: String = model.studyDay.map { $0.referenceText }
            ?? StudyDayKind.allCases.map { $0.referenceText }.joined(separator: " · ")
        Text(reference + ". Bugünün koşullarına göre sen seç; bu bir hedef değil.")
            .font(.footnote).foregroundStyle(Theme.muted)
        if !targetChosen {
            if let proposal = model.morningStudyProposal {

                Text("Önceden \(TodayText.duration(proposal)) planlamıştın; henüz seçilmedi.")
                    .font(.footnote).foregroundStyle(Theme.muted)
                Button("\(TodayText.duration(proposal)) ile devam") {
                    studyMinutes = proposal; noStudy = false; targetChosen = true
                }
            }
            Button("Süreyi seç") { noStudy = false; targetChosen = true }
            Button("Bugün TUS yok (0)") { noStudy = true; targetChosen = true }
        } else if noStudy {
            LabeledContent("Ders süresi", value: "0 · bugün TUS yok")
            Button("Süreyi seç") { noStudy = false }
        } else {
            DurationField(title: "Ders süresi", minutes: $studyMinutes, range: 5...900, startsOpen: true)
            Button("Bugün TUS yok (0)") { noStudy = true }
        }
    }

    private struct Line: Identifiable {
        let id: String
        let start: Int
        let range: MinuteRange
        let title: String
        var loose = false
    }

    private func planTitle(_ id: RecordID, _ p: TodayScreenModel.DayProposal) -> String {
        guard let task = p.input.tasks.first(where: { $0.id == id.rawValue }) else { return "Kayıtlı iş" }

        if DayIntent.isAheadTaskID(task.id) { return task.title + " · önceden girdin" }
        return task.module == "study" ? "TUS çalışması" : task.title
    }


    private func aheadValue(_ row: AheadPlan.Row) -> String {
        var text: String
        if let start = row.start {
            text = row.fixed ? "\(TodayText.clock(start))–\(TodayText.clock(start + row.minutes))"
                             : "\(TodayText.clock(start)) · \(TodayText.duration(row.minutes))"
        } else {
            text = TodayText.duration(row.minutes)
        }
        if row.isStudy && model.acceptedPlan == nil { text += " · öneri" }
        return text
    }

    private func timeline(_ p: TodayScreenModel.DayProposal) -> [Line] {
        let names = Dictionary(p.input.fixed.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        let meals = CoachPilotState.mealIDs(in: p.input)
        let tasks = p.plan.items.map { item in
            Line(id: "task-\(item.taskID.rawValue)", start: item.range.start, range: item.range, title: planTitle(item.taskID, p),
                 loose: meals.contains(item.taskID.rawValue))
        }
        let fixed = p.plan.blocks.enumerated().map { index, b in
            Line(id: "fixed-\(index)-\(b.id.rawValue)", start: b.range.start, range: b.range,
                 title: names[b.id.rawValue] ?? (b.kind == .completed ? "Tamamlanan zaman" : "Korunan sabit zaman"))
        }
        return (tasks + fixed).sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    private var recordedStudy: Int? {
        guard let day = model.day, let minutes = model.studyTickRecords(day)?.minutes, minutes > 0 else { return nil }
        return minutes
    }

    @ViewBuilder private func preview(_ p: TodayScreenModel.DayProposal) -> some View {
        Section("Saat saat") {
            ForEach(timeline(p)) { line in
                LabeledContent(line.title, value: line.loose ? "acıkınca · " + TodayText.duration(line.range.duration) : TodayText.range(line.range))
            }
        }
        Section("TUS süresi") {
            if !writing { LabeledContent("Seçtiğin süre", value: noStudy ? "0 · bugün TUS yok" : TodayText.duration(studyMinutes)) }
            LabeledContent("Plana giren", value: TodayText.duration(p.fittedStudy ?? p.studyMinutes))

            if !writing, !noStudy, let done = recordedStudy, (p.fittedStudy ?? p.studyMinutes) < studyMinutes {
                Text("Bugün \(TodayText.duration(done)) çalıştın, seçtiğin süreden düşüldü. Kalan: \(TodayText.duration(max(0, studyMinutes - done))).")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
            if let line = p.shortfallLine {
                Text(line).font(.footnote).foregroundStyle(Theme.muted)
            }
        }
        if !p.draft.assumptions.isEmpty || !p.draft.notes.isEmpty || !p.draft.changes.isEmpty {
            Section("Neler değişecek?") {
                ForEach(Array((p.draft.assumptions + p.draft.notes + p.draft.changes).enumerated()), id: \.offset) { _, line in Text(line) }
            }
        }
        if !p.plan.overflow.isEmpty {
            Section("Sığmayanlar") {
                ForEach(p.plan.overflow, id: \.taskID) { item in
                    LabeledContent(planTitle(item.taskID, p), value: TodayText.overflow(item.reason))
                }
            }
        }
        if !p.plan.conflicts.isEmpty {
            Section("Çakışmalar") {
                ForEach(Array(p.plan.conflicts.enumerated()), id: \.offset) { _, c in
                    Text(TodayText.conflict(c, title: { planTitle($0, p) }))
                }
            }
        }
        Section {
            Button("Planı uygula") {
                guard !saving else { return }
                guard model.planningDay(of: Date()) == p.day else {
                    shown = nil; error = "Yeni gün başladı; planı yeniden hazırla."; return
                }
                saving = true
                if model.confirm(p) { dismiss() }
                else { shown = nil; error = model.message ?? "Plan değişti; yeniden önizle." }
                saving = false
            }.disabled(saving)
        }
    }

    private func makePreview() {
        do {
            guard (extras.map(\.title) + flexible.map(\.title)).allSatisfy({
                !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }) else {
                error = "Ek sabit zamanların adını ve saatini tamamla."; return
            }
            let now = Date()
            let existingTaskKeys = Set(model.tasks.map { TodayScreenModel.matchKey($0.title) })
            let newKeys = (extras.map(\.title) + flexible.map(\.title)).map(TodayScreenModel.matchKey)
            guard !newKeys.contains(where: { existingTaskKeys.contains($0) }),
                  Set(newKeys).count == newKeys.count else {
                error = "Aynı adlı iş zaten listede. İki kez eklememek için önce mevcut işi kullan."; return
            }


            var fixedTimes: [DayIntent.Fixed] = []
            for e in extras {
                guard let s = TodayText.typedClock(e.start), let f = TodayText.typedClock(e.end) else {
                    error = "\"\(e.title)\" için saati 15:45, 15.45, 1545 ya da 15 gibi yaz."; return
                }
                fixedTimes.append(DayIntent.Fixed(title: e.title, start: s, end: f))
            }
            for t in flexible { if let start = t.fixedStart {
                fixedTimes.append(DayIntent.Fixed(title: t.title, start: TodayText.clock(start),
                                                  end: TodayText.clock(min(start + t.minutes, 25 * 60))))
            } }
            let answers = MorningCoachAnswers(startMinute: model.minute(of: now), preparationMinutes: preparation,
                                              studyMinutes: noStudy ? 0 : studyMinutes, tired: tired, additionalFixed: fixedTimes,
                                              additionalTasks: flexible.filter { $0.fixedStart == nil }.map {
                DayIntent.Task(title: $0.title, minutes: $0.minutes, area: "yasam", must: $0.must)
            })
            let selected = try answers.intent()
            let choices = routineRecommendations.compactMap { recommendation in
                routineChoices[recommendation.id].map {
                    MorningRoutineTimingChoice(recommendation: recommendation, minutes: $0)
                }
            }
            guard let proposal = model.previewDay(selected.day, madeAt: now, ownerText: selected.ownerText,
                                                   morningRoutineChoices: choices) else {
                error = "Plan hazırlanamadı. Saatleri, mevcut planı ve günü kontrol et."; return
            }
            shown = proposal; error = nil
        } catch {
            self.error = "Saatler HH:MM biçiminde olmalı. Bitiş başlangıçtan sonra ve süre geçerli olmalı."
        }
    }
}



extension TodayScreenModel {
    func dashboardTitle(_ id: RecordID) -> String {
        guard let known = knownTask(id) else { return "Kayıtlı iş" }
        return known.module == "study" ? "TUS çalışması" : known.title
    }



    func overflowGroups(_ ids: [RecordID]) -> [(title: String, minutes: Int)] {
        var order: [String] = []
        var minutes: [String: Int] = [:]
        for id in ids {
            let title = dashboardTitle(id)
            if minutes[title] == nil { order.append(title) }
            minutes[title, default: 0] += knownTask(id)?.minutes ?? 0
        }
        return order.map { ($0, minutes[$0] ?? 0) }
    }


    func isStudyTask(_ id: RecordID) -> Bool { knownTask(id)?.module == "study" }



    func studyTaskTitle(_ id: RecordID) -> String? {
        guard let task = knownTask(id), task.module == "study" else { return nil }
        return task.title
    }

    private func knownTask(_ id: RecordID) -> CoachPilotState.TaskRecord? {
        let record = day.flatMap { state?.record(for: $0) }
        return tasks.first(where: { $0.id == id.rawValue })
            ?? record?.accepted.reversed().compactMap { $0.input.tasks.first(where: { $0.id == id.rawValue }) }.first
    }
}







private struct StartProblemAlert: ViewModifier {
    @Bindable var model: TodayScreenModel
    func body(content: Content) -> some View {
        content.alert("Başlatılamadı", isPresented: Binding(get: { model.startProblem != nil }, set: { if !$0 { model.startProblem = nil } }),
                      presenting: model.startProblem) { _ in
            Button("Tamam", role: .cancel) { model.startProblem = nil }
        } message: { Text($0) }
    }
}

private struct AheadDoneQuestions: ViewModifier {
    @Bindable var model: TodayScreenModel
    @State private var minutesText = ""
    @State private var studyText = ""

    func body(content: Content) -> some View {
        content
            .alert("Ne kadar sürdü?", isPresented: Binding(get: { model.aheadTimeAsk != nil },
                                                          set: { if !$0 { model.aheadTimeAsk = nil } }),
                   presenting: model.aheadTimeAsk) { ask in
                TextField("Dakika", text: $minutesText).keyboardType(.numberPad)
                Button("Yaşam'a yaz") {
                    let typed = minutesText.trimmingCharacters(in: .whitespaces)
                    minutesText = ""
                    if let minutes = Int(typed) { model.confirmAheadTime(ask, minutes: minutes) }
                }
                Button("Yazma", role: .cancel) { minutesText = ""; model.aheadTimeAsk = nil }
            } message: { ask in
                Text(Self.timeQuestion(ask))
            }


            .alert("Ne kadar çalıştın?", isPresented: Binding(get: { model.studyTimeAsk != nil }, set: { _ in }),
                   presenting: model.studyTimeAsk) { ask in
                TextField("Dakika", text: $studyText).keyboardType(.numberPad)
                Button("Yazdığım süreyi kaydet") {
                    let typed = studyText.trimmingCharacters(in: .whitespaces)
                    studyText = ""
                    model.answerStudyTime(ask, minutes: Int(typed), typed: true)
                }
                if StudyTick.minuteRange.contains(ask.minutes) {
                    Button((ask.said ? "Kaydet: " : "Planlanan kadar: ") + TodayText.duration(ask.minutes)) {
                        studyText = ""
                        model.answerStudyTime(ask, minutes: ask.minutes)
                    }
                }
                Button("Süre yazma", role: .cancel) { studyText = ""; model.answerStudyTime(ask, minutes: nil) }
            } message: { ask in
                Text(Self.studyQuestion(ask))
            }
    }

    static func studyQuestion(_ ask: TodayScreenModel.StudyTimeAsk) -> String {
        let text = "“\(ask.title)” bitti. Süre TUS toplamına yazılır."
        guard ask.recorded > 0 else { return text }
        return text + " Bugün \(TodayText.duration(ask.recorded)) kayıtlı; bu iş onun içindeyse “Süre yazma”yı seç."
    }

    static func timeQuestion(_ ask: TodayScreenModel.AheadTimeAsk) -> String {
        let hint = TodayText.duration(ask.hint)
        return "“\(ask.title)” gerçekte kaç dakika sürdü? Yaşam'a bateri olarak yazdığın süre gider; planlanan \(hint) yalnız ipucu. Yazmazsan yalnız işaretli kalır."
    }
}
