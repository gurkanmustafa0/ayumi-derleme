import SwiftUI
import Charts
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif



struct LifePilotView: View {
    @Bindable var model: LifePilotScreenModel
    var drumsRoutineGoal: Int? = nil
    var setDrumsGoal: (Int) -> String? = { _ in nil }
    var refresh: () async -> Void = {}
    var prepareCalendarCoachPrompt: ((String) -> Void)? = nil

    @State private var showExercises = false
    @State private var mealEditor: MealDraft?
    @State private var showFoodHistory = false
    @State private var showMeasurement = false
    @State private var confirmUndo = false
    @State private var layout = LifeLayout.load()
    @State private var showLayout = false
    @State private var editingCard: LifeCardKind?
    @State private var showTargets = false
    @State private var showRecipes = false
    @State private var showWaterEdit = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass


    private var smallColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: sizeClass == .regular ? 4 : 2)
    }
    private var mediumColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: sizeClass == .regular ? 2 : 1)
    }

    var body: some View {
        NavigationStack(path: $model.path) {
            Group {
                if let problem = model.loadProblem {
                    ContentUnavailableView("Veri okunamadı", systemImage: "exclamationmark.triangle",
                                           description: Text(problem))

                        .overlay(alignment: .topTrailing) { AppSettingsButton().padding(.horizontal, 8) }
                } else {
                    content
                }
            }
            .navigationTitle("Yaşam")
            .toolbar(model.loadProblem == nil ? .hidden : .automatic, for: .navigationBar)
            .modifier(LifeRootOpener(on: model.loadProblem == nil))
            .sheet(isPresented: $showLayout) { LifeLayoutSheet(layout: $layout) }
            .sheet(item: $editingCard) { kind in LifeCardEditorSheet(layout: $layout, kind: kind) }
            .sheet(isPresented: $showTargets) { NutritionTargetsSheet(model: model) }
            .sheet(isPresented: $showRecipes) { RecipesSheet(model: model) }
            .sheet(isPresented: $showExercises) { ExerciseSheet(model: model) }
            .sheet(item: $mealEditor) { draft in MealSheet(model: model, draft: draft) }
            .sheet(isPresented: $showFoodHistory) { LifeHistorySheet(model: model, kind: .nutrition) }
            .sheet(isPresented: $showMeasurement) { MeasurementSheet(model: model) }
            .sheet(isPresented: $showWaterEdit) { LifeAmountDetail(model: model, kind: .water) }
            .confirmationDialog(model.words("Bugünkü antrenman geri alınsın mı?", past: "O günün antrenmanı geri alınsın mı?"), isPresented: $confirmUndo, titleVisibility: .visible) {
                Button("Geri al", role: .destructive) { model.undoWorkout(on: model.screenDay) }
            } message: {
                Text(model.shownWorkout?.exercises.isEmpty ?? true ? "Yalnız o günün işareti kalkar." : "O gün not ettiğin hareketler de silinir.")
            }
            .onChange(of: scenePhase) { _, phase in if phase == .active { model.refreshClock() } }
            .onChange(of: layout) { _, new in new.save() }

            .onReceive(NotificationCenter.default.publisher(for: .coachSettingsChanged)) { note in
                guard (note.userInfo?["keys"] as? [String])?.contains(LifeLayout.key) == true else { return }
                let saved = LifeLayout.load()
                if saved != layout { layout = saved }
            }
            .task { model.syncEventNotifications(askPermission: false) }



            #if AYUMI_SHOTS
            .onAppear { ShotRoute.note("yaşam kök göründü, yol \(model.path.count), bekleyen \(model.pageRequests.waiting != nil)") }
            .onDisappear { ShotRoute.note("yaşam kök gitti, yol \(model.path.count)") }
            .onChange(of: model.path.count) { old, new in ShotRoute.note("yaşam yol \(old)→\(new)") }
            #endif
            .task(id: model.pageRequests.waiting?.id) {
                if let pages = model.pageRequests.take(model.pageRequests.waiting?.id), !pages.isEmpty { model.path = pages }
            }
        }
        .environment(\.locale, Locale(identifier: "tr_TR"))
    }



    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(kicker: DayKicker.text(model.screenDay), title: "Yaşam") { menu }
                PastDayBar(model: model)
                if let message = model.message {
                    LifeCard(tint: Theme.warning) { Text(message) }
                }
                VStack(spacing: 0) {
                    row(.food, "fork.knife", .food, nutritionText)
                    line
                    row(.workout, "figure.strengthtraining.traditional", .sport, workoutText) { workoutButton }
                    line
                    row(.drums, "music.note", .drums, drumsText) { drumsButton }
                    line
                    row(.sleep, "bed.double", .sleep, sleepText)
                    line
                    row(.body, "ruler", .accent, LifeBodyText.row(model.bodyReading))
                    line
                    row(.health, "heart", .accent, healthText)
                }
                .padding(.horizontal, 14).padding(.vertical, 6)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            }
            .padding(16)
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .refreshable { await refresh() }
        .background(Theme.background)
        .navigationDestination(for: LifePage.self) { page in
            destination(page).navigationTitle(page.title).tint(Theme.accent)
                .safeAreaInset(edge: .top, spacing: 0) { PastDayBar(model: model, inset: true) }
        }
    }

    private var line: some View { Divider().padding(.leading, 52) }

    private var menu: some View {
        Menu {
            Button("Su", systemImage: "drop") { model.path.append(.water) }
            Button("Hatırlatıcılar", systemImage: "bell") { model.path.append(.reminders) }
            Button("Geçmiş", systemImage: "clock.arrow.circlepath") { model.path.append(.history) }
            Button("Kartlarım", systemImage: "square.grid.2x2") { model.path.append(.cards) }
        } label: {
            Image(systemName: "ellipsis").font(.title3.weight(.semibold)).foregroundStyle(Theme.text).frame(width: 44, height: 44)
        }
        .accessibilityLabel("Yaşam menüsü")
    }

    private func row<Trailing: View>(_ page: LifePage, _ symbol: String, _ slot: ThemePalette.Slot, _ value: String,
                                     @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 8) {
            Button { model.path.append(page) } label: {
                MenuRow(title: page.title, subtitle: value, symbol: symbol, slot: slot)
            }
            .buttonStyle(.plain)
            trailing()
        }
        .padding(.vertical, 8)
    }

    private func row(_ page: LifePage, _ symbol: String, _ slot: ThemePalette.Slot, _ value: String) -> some View {
        row(page, symbol, slot, value) {
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted).accessibilityHidden(true)
        }
    }

    private func pill(_ title: String, _ slot: ThemePalette.Slot, filled: Bool) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).monospacedDigit()
            .foregroundStyle(Theme.areaText(slot))
            .padding(.horizontal, 16).frame(minHeight: 44)
            .background(Theme.area(slot).opacity(filled ? 0.28 : 0.14), in: Capsule())
    }



    private var workoutButton: some View {
        let done = model.shownWorkout != nil
        return Button {
            if !done { withAnimation(Theme.spring) { _ = model.quickWorkout(on: model.screenDay) } } else { confirmUndo = true }
        } label: { pill(done ? "Yapıldı ✓" : "Yaptım", .sport, filled: done) }
        .buttonStyle(.plain)
        .accessibilityLabel(done ? "Antrenman yapıldı, geri almak için dokun" : "Antrenman yaptım")
    }

    private var drumsButton: some View {
        Button { withAnimation(Theme.spring) { _ = model.quickTap(.drums, on: model.screenDay) } } label: { pill("+15 dk", .drums, filled: false) }
            .buttonStyle(.plain)
            .accessibilityLabel("15 dakika bateri ekle")
    }

    private var workoutText: String {
        (model.shownWorkout == nil ? "" : model.words("Bugün yapıldı · ", past: "Yapıldı · ")) + (model.shownWeek.map { model.words("bu hafta", past: "o hafta") + " \($0.completed)/\($0.target)" } ?? "kayıt okunamadı")
    }

    private var drumsText: String {
        let p = model.shownPractice(.drums)
        let now = p.map { $0.minutes > 0 ? "\($0.minutes) dk" : ($0.done ? "Yapıldı" : "Kayıt yok") } ?? "Kayıt yok"
        return now + (drumsRoutineGoal.map { " / \($0) dk" } ?? "")
    }

    @ViewBuilder private func destination(_ page: LifePage) -> some View {
        switch page {
        case .sleep: LifeSleepPage(model: model).themedList()
        case .health: LifeHealthPage(model: model, selected: model.isPast ? model.screenDay : nil).themedList()
        case .body: LifeBodyPage(model: model)
        case .metric(let metric): LifeMetricPage(model: model, metric: metric)
        case .drums: LifeDrumsPage(model: model, goal: drumsRoutineGoal, setGoal: setDrumsGoal)
        case .history:
            LifeHistoryHub(model: model, openSport: { model.path.append(.workout) }, openMeasurements: { model.path.append(.body) }).themedList()
        case .food: scroll { nutritionCard }
        case .workout: scroll { trainingCard }
        case .water:
            scroll {
                WaterCard(model: model)
                Button("Özel miktar / düzelt") { showWaterEdit = true }.frame(minHeight: 44)
            }
        case .reminders: scroll { RemindersCard(model: model) }
        case .cards: cardsPage
        }
    }

    private func scroll<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                if let message = model.message { LifeCard(tint: Theme.warning) { Text(message) } }
                content()
            }
            .padding(16).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(Theme.background)
    }


    private var cardsPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(Array(layout.segments.enumerated()), id: \.offset) { _, segment in
                    if segment.size == .large {
                        CardColumns(spacing: 20) { cards(segment.cards) }
                    } else {
                        LazyVGrid(columns: segment.size == .small ? smallColumns : mediumColumns, spacing: 12) { cards(segment.cards) }
                    }
                }
                if layout.segments.isEmpty { Text("Bütün kartlar gizli.").foregroundStyle(Theme.muted) }
            }
            .padding(16).frame(maxWidth: 1040).frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showLayout = true } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("Kartları düzenle")
            }
        }
    }


    private var bodyCard: some View {
        LifeCard {
            HStack {
                LifeSectionTitle("Vücut", systemImage: "ruler")
                Spacer()
                Button { showMeasurement = true } label: { Image(systemName: "plus").frame(width: 44, height: 44) }.accessibilityLabel("Ölçüm ekle")
            }
            Text(LifeBodyText.row(model.bodyReading)).foregroundStyle(Theme.muted)
            Button("Bütün ölçümler") { model.path.append(.body) }
        }
    }

    private var nutritionText: String {
        guard let n = model.shownNutrition, !model.shownMeals.isEmpty else { return model.words("Bugün öğün yok", past: "Öğün yok") }
        let targets = model.state?.nutritionTargets
        let kcal: String = Self.shortAmount(n.kilocalories.recorded, missing: n.kilocalories.mealsMissingValue,
                                            target: targets?.kcal, unit: "kcal")
        let protein: String = Self.shortAmount(n.protein.recorded, missing: n.protein.mealsMissingValue,
                                               target: targets?.protein, unit: "g protein")
        return kcal + " · " + protein
    }


    private static func shortAmount(_ value: Double?, missing: Int, target: Int?, unit: String) -> String {
        guard let value else { return "— " + unit }
        let recorded: String = (missing > 0 ? "en az " : "") + LifeNumber.format(value, digits: 0)
        return recorded + (target.map { "/\($0)" } ?? "") + " " + unit
    }

    private var sleepText: String {
        guard let night = model.shownSleep else { return "Kayıt yok" }
        let span: String = LifePilotScreenModel.clock(night.bed) + "–" + LifePilotScreenModel.clock(night.wake)
        return model.words("Dün gece ", past: "") + span + " · " + QuickSleepSection.length(night.minutes)
    }

    private var healthText: String {
        model.isPast ? "O günü görmek için aç" : HealthLink.shared.readStatus(on: model.day, now: model.now).summary
    }

    private func cards(_ list: [LifeCardSetting]) -> some View {
        ForEach(list) { card in
            cardView(card).contextMenu {
                Button("Kartı düzenle", systemImage: "slider.horizontal.3") { editingCard = card.kind }
            }
        }
    }


    @ViewBuilder private func cardView(_ card: LifeCardSetting) -> some View {
        if card.size == .large {
            largeCard(card.kind)
        } else {
            LifeTile(model: model, setting: card, addMeal: { mealEditor = MealDraft() },
                     measure: { showMeasurement = true })
        }
    }

    @ViewBuilder private func largeCard(_ kind: LifeCardKind) -> some View {
        switch kind {
        case .calendar: LifeCalendarCard(model: model, prepareCoachPrompt: prepareCalendarCoachPrompt)
        case .training: trainingCard
        case .drums: PracticeCard(model: model)
        case .nutrition: nutritionCard
        case .water: WaterCard(model: model)
        case .body: bodyCard
        case .reminders: RemindersCard(model: model)
        case .protein: ProteinGoalCard(model: model, addMeal: { mealEditor = MealDraft() }, setGoals: { showTargets = true })
        case .weightChart: WeightChartCard(model: model, measure: { showMeasurement = true })
        }
    }



    private var trainingTitle: some View { LifeSectionTitle("Antrenman", systemImage: "figure.strengthtraining.traditional") }

    @ViewBuilder private var trainingTarget: some View {
        if let state = model.state {
            Menu {
                Picker("Haftalık hedef", selection: Binding(get: { state.weeklyWorkoutTarget },
                                                           set: { model.setWeeklyTarget($0) })) {
                    ForEach(Array(LifePilotState.targetRange), id: \.self) { Text("Haftada \($0)").tag($0) }
                }
            } label: {
                Label("Hedef: haftada \(state.weeklyWorkoutTarget)", systemImage: "slider.horizontal.3")
                    .font(.subheadline)
            }
        }
    }

    private var trainingCard: some View {
        LifeCard {

            ViewThatFits(in: .horizontal) {
                HStack {
                    trainingTitle.fixedSize()
                    Spacer()
                    trainingTarget.fixedSize()
                }
                VStack(alignment: .leading, spacing: 8) { trainingTitle; trainingTarget }
            }
            if let week = model.shownWeek {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(week.completed)").font(.system(size: 44, weight: .bold, design: .rounded))
                    Text("/ \(week.target) " + model.words("bu hafta", past: "o hafta")).font(.title3).foregroundStyle(Theme.muted)
                }
                WeekDots(done: week.completed, target: week.target)
            }
            TrainingCalendar(cells: model.trainingCalendar)
            if let workout = model.shownWorkout {
                Label(model.words("Bugün antrenman yapıldı", past: "Antrenman yapıldı"), systemImage: "checkmark.circle.fill")
                    .font(.headline).foregroundStyle(Theme.completed)
                if !workout.exercises.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(workout.exercises.indices, id: \.self) { i in
                            Text(Self.exerciseLine(workout.exercises[i])).font(.subheadline)
                        }
                    }
                }
                exerciseButton(hasAny: !workout.exercises.isEmpty)
                undoButton
            } else {
                Button { model.markWorkoutDone(on: model.screenDay) } label: {
                    Label(model.words("Bugün antrenman yaptım", past: "O gün antrenman yaptım"), systemImage: "checkmark.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ThemePrimaryButtonStyle()).controlSize(.large)
            }
        }
    }

    private func exerciseButton(hasAny: Bool) -> some View {
        Button { showExercises = true } label: {
            Label(hasAny ? "Hareketleri düzenle" : "Hareket ekle (isteğe bağlı)", systemImage: "list.bullet")
        }
        .buttonStyle(.bordered)
    }

    private var undoButton: some View {
        Button(role: .destructive) {
            if model.shownWorkout?.exercises.isEmpty ?? true { model.undoWorkout(on: model.screenDay) } else { confirmUndo = true }
        } label: {
            Label("Geri al", systemImage: "arrow.uturn.backward")
        }
        .buttonStyle(.bordered)
    }

    static func exerciseLine(_ e: LifePilotState.ExerciseRecord) -> String {
        let sets = e.sets.map { s in s.kg.map { "\(s.reps)×\(LifeNumber.format($0)) kg" } ?? "\(s.reps) tekrar" }
        return "\(e.name): " + sets.joined(separator: ", ")
    }



    private var nutritionCard: some View {
        LifeCard {
            HStack {
                LifeSectionTitle("Beslenme", systemImage: "fork.knife")
                Spacer()
                Button { showTargets = true } label: {
                    Image(systemName: "target").font(.title3).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Beslenme hedefleri")
                Button { showRecipes = true } label: {
                    Image(systemName: "book.closed").font(.title3).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Tariflerim")
            }
            Button { mealEditor = MealDraft() } label: {
                Label("Öğün ekle", systemImage: "plus")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(ThemePrimaryButtonStyle())
            if let progress = model.shownProgress {
                NutritionProgressView(progress: progress, nutrition: model.shownNutrition)
            } else {
                Button { showTargets = true } label: {
                    Label("Günlük hedef koy (kalori, protein, karbonhidrat, yağ)", systemImage: "target")
                }
                .buttonStyle(.borderless).font(.subheadline)
            }
            if let n = model.shownNutrition {
                HStack(spacing: 12) {
                    LifeStat(title: "Protein", value: n.protein.recorded.map { "\(LifeNumber.format($0, digits: 0)) g" } ?? "—",
                             note: n.protein.mealsMissingValue > 0 ? "\(n.protein.mealsMissingValue) öğünde bilinmiyor" : nil)
                    LifeStat(title: "Kalori", value: n.kilocalories.recorded.map { "\(LifeNumber.format($0, digits: 0)) kcal" } ?? "—",
                             note: n.kilocalories.mealsMissingValue > 0 ? "\(n.kilocalories.mealsMissingValue) öğünde bilinmiyor" : nil)
                }
            }
            if model.shownMeals.isEmpty {
                Text(model.words("Bugün öğün eklenmedi.", past: "O gün öğün eklenmedi."))
                    .font(.subheadline).foregroundStyle(Theme.muted)
            } else {
                VStack(spacing: 0) {
                    ForEach(model.shownMeals, id: \.id) { meal in
                        mealRow(meal)
                        if meal.id != model.shownMeals.last?.id { Divider() }
                    }
                }
                nutritionMark
            }
            Button { showFoodHistory = true } label: {
                Label("Son 2 hafta: gün gün", systemImage: "calendar").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    private func mealRow(_ meal: LifePilotState.MealRecord) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(meal.title.isEmpty ? "Öğün" : meal.title).font(.body)
                Text(Self.mealDetail(meal)).font(.subheadline).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Menu {
                Button { mealEditor = MealDraft(meal) } label: { Label("Düzenle", systemImage: "pencil") }
                Button(role: .destructive) { model.removeMeal(meal.id) } label: { Label("Sil", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3)
            }
            .accessibilityLabel("Öğün seçenekleri")
        }
        .padding(.vertical, 8)
    }

    static func mealDetail(_ m: LifePilotState.MealRecord) -> String {
        let p = m.proteinGrams.map { "\(LifeNumber.format($0, digits: 0)) g protein" } ?? "protein bilinmiyor"
        let k = m.kilocalories.map { "\(LifeNumber.format($0, digits: 0)) kcal" } ?? "kalori bilinmiyor"
        var parts = [p, k]
        if let c = m.carbsGrams { parts.append("K \(LifeNumber.format(c, digits: 0)) g") }
        if let f = m.fatGrams { parts.append("Y \(LifeNumber.format(f, digits: 0)) g") }
        if m.isEstimate { parts.append("tahmini") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var nutritionMark: some View {
        if let n = model.shownNutrition {
            if n.markedComplete {
                HStack {
                    Label(model.words("Bugünkü kayıt tamam", past: "O günün kaydı tamam"), systemImage: "checkmark.seal.fill").foregroundStyle(Theme.completed)
                    Spacer()
                    Button("Kaldır") { model.clearNutritionMark(on: model.screenDay) }.buttonStyle(.borderless)
                }
            } else {
                if n.markOutdated {
                    Text("Tamam işaretinden sonra öğünler değişti; gün yeniden kısmi sayılıyor.")
                        .font(.caption).foregroundStyle(Theme.warning)
                }
                Button { model.markNutritionComplete(on: model.screenDay) } label: {
                    Label(model.words("Bugünkü kayıt tamam", past: "O günün kaydı tamam"), systemImage: "checkmark.seal")
                }
                .buttonStyle(.bordered)
            }
        }
    }



    static func when(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(Locale(identifier: "tr_TR")))
    }

    static func trendText(_ trend: WeightTrendResult) -> String {
        switch trend.status {
        case .sufficient(let s):
            let change = LifeNumber.format(s.changePercent, digits: 1)
            var text = "7 günlük ortalama \(LifeNumber.format(s.currentAverageKg)) kg; önceki 7 gün \(LifeNumber.format(s.previousAverageKg)) kg (%\(change))."
            if s.rapidLossWarning { text += " Kayıp haftalık eşiğin üstünde; dikkat et." }
            return text
        case .insufficient(let reason):
            switch reason {
            case .tooFewDays:
                return "Eğilim için son iki haftanın her birinde en az 3 gün sabah kilosu gerekli."
            case .mixedConditions:
                return "Eğilim için ölçümlerin aynı koşulda (ör. sabah) olması gerekli."
            case .conflictingRevisions, .nonFiniteResult:
                return "Eğilim şu an hesaplanamıyor."
            }
        }
    }
}



struct MealDraft: Identifiable {
    let id = UUID()
    var mealID: UUID?
    var title = ""
    var protein: Double?
    var kcal: Double?
    var carbs: Double?
    var fat: Double?
    var estimate = false


    var timed = true
    var time = Date()
    var openedTimed = true
    var openedMinute: Int?

    init() {}

    init(_ meal: LifePilotState.MealRecord) {
        timed = meal.eatenMinute != nil
        openedTimed = timed
        openedMinute = meal.eatenMinute
        mealID = meal.id
        title = meal.title
        protein = meal.proteinGrams
        kcal = meal.kilocalories
        carbs = meal.carbsGrams
        fat = meal.fatGrams
        estimate = meal.isEstimate
    }


    mutating func fill(_ meal: LifePilotState.MealRecord) {
        title = meal.title
        protein = meal.proteinGrams
        kcal = meal.kilocalories
        carbs = meal.carbsGrams
        fat = meal.fatGrams
        estimate = meal.isEstimate
    }
}

struct MealSheet: View {
    @Bindable var model: LifePilotScreenModel
    @State var draft: MealDraft
    @State private var problem: String?
    @State private var portions = 1.0

    @State private var selectedRecipeID: UUID?

    @State private var openedNow = 0

    @State private var day: LocalDay?


    @State private var mealNamesOpen = false
    @Environment(\.dismiss) private var dismiss

    static let meals: [String] = ["Kahvaltı", "Öğle", "Akşam", "Ara öğün", "Protein içeceği"]

    var body: some View {
        NavigationStack {
            Form { Group {
                let recent = draft.mealID == nil ? model.recentMeals() : []
                if !recent.isEmpty {
                    Section {
                        FlowLayout(spacing: 8) {
                            ForEach(recent) { t in
                                Button {
                                    selectedRecipeID = nil
                                    draft.title = t.title; draft.protein = t.protein
                                    draft.kcal = t.kcal; draft.estimate = t.estimate
                                    draft.carbs = t.carbs; draft.fat = t.fat
                                } label: { Text(t.label).lineLimit(1) }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 4)
                    } header: {
                        Text("Son yediklerin")
                    }
                }
                if draft.mealID == nil, !model.recipes.isEmpty {
                    recipeSection
                }
                Section {
                    Button { withAnimation { mealNamesOpen.toggle() } } label: {
                        HStack(spacing: 8) {
                            Text("Hangi öğün?").foregroundStyle(Theme.text)
                            Spacer(minLength: 8)
                            let name = draft.title.trimmingCharacters(in: .whitespaces)
                            Text(name.isEmpty ? "Seç" : name).foregroundStyle(Theme.muted).lineLimit(1)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                                .rotationEffect(.degrees(mealNamesOpen ? 90 : 0))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("meal-name-row")
                    .accessibilityValue(mealNamesOpen ? "açık" : "kapalı")
                    if mealNamesOpen {
                        ChoiceChips(options: Self.meals.map { QuickOption(title: $0) }, selected: draft.title) {
                            draft.title = $0
                            withAnimation { mealNamesOpen = false }
                        }
                        OptionalTextEntry(title: "Kendi adını yaz", prompt: "Örn. Tavuklu salata", text: $draft.title)
                    }
                }
                Section {
                    AmountField(title: "Protein", unit: "g", value: $draft.protein,
                                range: 0...MealLog.maximumProteinGrams)
                    AmountField(title: "Kalori", unit: "kcal", value: $draft.kcal,
                                range: 0...MealLog.maximumKilocalories)
                    AmountField(title: "Karbonhidrat", unit: "g", value: $draft.carbs,
                                range: 0...MealLog.maximumCarbsGrams)
                    AmountField(title: "Yağ", unit: "g", value: $draft.fat,
                                range: 0...MealLog.maximumFatGrams)
                    Toggle("Tahmini değer", isOn: $draft.estimate)
                }
                Section {
                    Toggle("Yeme saati belli", isOn: $draft.timed)
                    if draft.timed {
                        DatePicker("Saat", selection: $draft.time, displayedComponents: .hourAndMinute)
                    }
                }
                if let problem { Section { Text(problem).foregroundStyle(Theme.warning) } }
            }.listRowBackground(Theme.card) }
            .themedList()
            .onAppear {

                if draft.mealID == nil, model.isPast { draft.timed = false; draft.openedTimed = false }
                day = model.isPast ? model.screenDay : nil
                draft.time = draft.openedMinute.map(model.date(atMinute:)) ?? Date()
                openedNow = model.minute(of: draft.time)
            }
            .navigationTitle(draft.mealID == nil ? "Öğün ekle" : "Öğünü düzenle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Kaydet", action: save).fontWeight(.semibold) }
            }
        }
    }


    private var recipeSection: some View {
        Section {
            Picker("Porsiyon", selection: $portions) {
                ForEach(LifePilotState.portionChoices, id: \.self) { Text("×" + LifePilotState.portionText($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            FlowLayout(spacing: 8) {
                ForEach(model.recipes) { recipe in
                    Button {
                        selectedRecipeID = recipe.id
                        fill(recipe)
                    } label: {
                        Label(recipe.name, systemImage: selectedRecipeID == recipe.id ? "checkmark" : "fork.knife")
                            .lineLimit(1)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Tariflerim")
        }
        .onChange(of: portions) { _, _ in
            if let id = selectedRecipeID, let recipe = model.recipes.first(where: { $0.id == id }) { fill(recipe) }
        }
    }


    private func fill(_ recipe: LifePilotState.RecipeRecord) {
        if let d = day ?? model.screenDay, let meal = try? LifePilotState.recipeMeal(recipe, portions: portions, day: d) {
            draft.fill(meal)
        }
    }

    private func save() {
        guard draft.protein != nil || draft.kcal != nil || draft.carbs != nil || draft.fat != nil
                || !draft.title.trimmingCharacters(in: .whitespaces).isEmpty else {
            problem = "Bir öğün seç ya da bir değer gir."
            return
        }

        let shown = draft.timed ? model.minute(of: draft.time) : nil
        let opened = draft.openedTimed ? (draft.openedMinute ?? openedNow) : nil
        let ownTime: Int?? = shown == opened ? nil : .some(shown)
        if model.saveMeal(id: draft.mealID, title: draft.title, protein: draft.protein, kcal: draft.kcal,
                          carbs: draft.carbs, fat: draft.fat, estimate: draft.estimate, byHand: true, ownTime: ownTime,
                          on: day) {
            dismiss()
        } else {
            problem = model.message
        }
    }
}



struct MeasurementSheet: View {
    @Bindable var model: LifePilotScreenModel
    @State private var values: [LifePilotState.Metric: Double] = [:]

    @State private var unread: Set<String> = []
    @State private var fat: Double?
    @State private var fatUnit: LifePilotState.FatUnit = .percent
    @State private var takenDate = Date()
    @State private var dated = false
    @State private var problem: String?
    @State private var askConfirm = false
    @Environment(\.dismiss) private var dismiss

    private var entries: [LifePilotState.MeasurementEntry] {
        LifePilotState.Metric.allCases.compactMap { m in values[m].map { .init(m, $0) } }
    }

    private var fatProblem: String? {
        guard let fat else { return nil }
        guard let weight = values[.weight] else { return "Yağ kiloyla birlikte kaydedilir, kilonu da yaz." }
        let fits = (try? LifePilotState.checkFat(fat, unit: fatUnit, weightKg: weight, metric: .weight)) != nil
        return fits ? nil : FatInput.rangeHint(fatUnit, weightKg: weight)
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    ForEach(LifePilotState.Metric.allCases, id: \.self) { metric in
                        AmountField(title: metric.title, unit: metric.unitText,
                                    value: Binding(get: { values[metric] }, set: { values[metric] = $0 }),
                                    range: 1...300, fractionDigits: 1, isValid: reads(metric.rawValue))
                        if metric == .weight { fatRows }
                    }
                }
                Section {
                    DatePicker("Gün", selection: $takenDate, in: ...Date(), displayedComponents: .date)
                }
                if let problem { Section { Text(problem).foregroundStyle(Theme.warning) } }
            }.listRowBackground(Theme.card) }
            .themedList()
            .onAppear {
                if !dated, model.isPast, let d = model.screenDay, let start = try? d.start(in: model.timeZone) { takenDate = start }
                dated = true
            }
            .navigationTitle("Ölçüm ekle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { save(confirmed: false) }
                        .fontWeight(.semibold)
                        .disabled(entries.isEmpty || !unread.isEmpty || fatProblem != nil)
                }
            }
            .alert("Bu değer alışılmışın dışında", isPresented: $askConfirm) {
                Button("Yine de kaydet") { save(confirmed: true) }
                Button("Düzelt", role: .cancel) {}
            } message: {
                Text(entries.filter(\.isUnusual).map { "\($0.metric.title) \(LifeNumber.format($0.value)) \($0.metric.unitText)" }
                    .joined(separator: ", ") + ". Doğruysa yine de kaydedebilirsin.")
            }
        }
    }


    @ViewBuilder private var fatRows: some View {
        AmountField(title: "Yağ", unit: fatUnit == .percent ? "%" : "kg", value: $fat,
                    range: 0.1...300, fractionDigits: 1, isValid: reads("fat"))
        if let fat {
            HStack(spacing: 12) {
                Group {
                    if let fatProblem { Text(fatProblem).foregroundStyle(Theme.warning) }
                    else if let weight = values[.weight] {
                        Text(FatInput.other(fat, unit: fatUnit, weightKg: weight)).foregroundStyle(Theme.muted).monospacedDigit()
                    }
                }
                .font(.footnote)
                Spacer(minLength: 8)
                Picker("Yağ birimi", selection: $fatUnit) {
                    Text("%").tag(LifePilotState.FatUnit.percent)
                    Text("kg").tag(LifePilotState.FatUnit.kg)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 110)
            }
        }
    }

    private func reads(_ key: String) -> Binding<Bool> {
        Binding(get: { !unread.contains(key) }, set: { if $0 { unread.remove(key) } else { unread.insert(key) } })
    }

    private func save(confirmed: Bool) {
        switch model.addMeasurements(entries, condition: .morning, confirmed: confirmed, takenAt: takenDate, fat: fat, fatUnit: fatUnit) {
        case .saved: dismiss()
        case .needsConfirmation: askConfirm = true
        case .failed: problem = model.message
        }
    }
}

struct ExerciseSheet: View {
    @Bindable var model: LifePilotScreenModel
    @State private var rows: [ExerciseDraft] = []
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    static let common: [String] = ["Squat", "Bench press", "Deadlift", "Omuz press", "Barfiks", "Row", "Şınav", "Lunge", "Plank", "Koşu"]

    struct ExerciseDraft: Identifiable {
        let id = UUID()
        var name = ""
        var sets: [SetDraft] = [SetDraft()]
    }

    struct SetDraft: Identifiable {
        let id = UUID()
        var reps = 10
        var kg: Double?
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                ForEach($rows) { $row in
                    Section {
                        ChoiceChips(options: Self.common.map { QuickOption(title: $0) }, selected: row.name) { picked in
                            row.name = picked
                            if let last = model.lastExercise(named: picked), row.sets.count == 1, row.sets[0].kg == nil {
                                row.sets = last.sets.map { SetDraft(reps: $0.reps, kg: $0.kg) }
                            }
                        }
                        OptionalTextEntry(title: "Kendi hareketini yaz", prompt: "Örn. Leg press", text: $row.name)
                        ForEach($row.sets) { $set in
                            let number = (row.sets.firstIndex { $0.id == set.id } ?? 0) + 1
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Set \(number)").font(.subheadline.weight(.semibold))
                                    Spacer()
                                    if row.sets.count > 1 {
                                        Button(role: .destructive) { row.sets.removeAll { $0.id == set.id } } label: {
                                            Image(systemName: "minus.circle").frame(minWidth: 44, minHeight: 44)
                                        }
                                        .buttonStyle(.borderless)
                                        .accessibilityLabel("Set \(number) kaldır")
                                    }
                                }
                                NumberField(title: "Tekrar", unit: "", value: $set.reps, range: LifePilotState.repsRange)
                                AmountField(title: "Ağırlık", unit: "kg", value: $set.kg,
                                            range: LifePilotState.loadRangeKg, fractionDigits: 1)
                            }
                            .padding(.vertical, 4)
                        }
                        if row.sets.count < LifePilotState.maximumSets {
                            Button { row.sets.append(SetDraft(reps: row.sets.last?.reps ?? 10, kg: row.sets.last?.kg)) } label: {
                                Label("Set ekle (aynısı)", systemImage: "plus")
                            }
                        }
                        Button(role: .destructive) { rows.removeAll { $0.id == row.id } } label: {
                            Label("Hareketi kaldır", systemImage: "trash")
                        }
                    } header: {
                        Text(row.name.isEmpty ? "Hareket seç" : row.name)
                    }
                }
                if rows.count < LifePilotState.maximumExercises {
                    Section {
                        Button { rows.append(ExerciseDraft()) } label: { Label("Hareket ekle", systemImage: "plus.circle.fill") }
                    } footer: {
                        Text("İsteğe bağlı; en fazla \(LifePilotState.maximumExercises) hareket. Ağırlık boş kalabilir (vücut ağırlığı).")
                    }
                }
                if let problem { Section { Text(problem).foregroundStyle(Theme.warning) } }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle(model.words("Bugünkü hareketler", past: "O günün hareketleri"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Kaydet", action: save).fontWeight(.semibold) }
            }
            .onAppear {
                rows = (model.shownWorkout?.exercises ?? []).map { e in
                    ExerciseDraft(name: e.name, sets: e.sets.map { SetDraft(reps: $0.reps, kg: $0.kg) })
                }
                if rows.isEmpty { rows = [ExerciseDraft()] }
            }
        }
    }

    private func save() {
        let result = rows.compactMap { row -> LifePilotState.ExerciseRecord? in
            let name = row.name.trimmingCharacters(in: .whitespaces)
            if name.isEmpty { return nil }
            return LifePilotState.ExerciseRecord(name: name, sets: row.sets.map { LifePilotState.SetRecord(reps: $0.reps, kg: $0.kg) })
        }
        if model.setExercises(result, on: model.screenDay) { dismiss() } else { problem = model.message }
    }
}




struct LifeTextField: View {
    let title: String
    let prompt: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            TextField(title, text: $text, prompt: Text(prompt))
                .padding(10)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.4)))
        }
    }
}



struct CardColumns: Layout {
    var spacing: CGFloat = 20


    var narrowest: CGFloat = 320

    private func frames(_ width: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], height: CGFloat) {
        let count = min(max(Int((width + spacing) / (narrowest + spacing)), 1), max(subviews.count, 1), 3)
        let column = (width - spacing * CGFloat(count - 1)) / CGFloat(count)
        var ends = [CGFloat](repeating: 0, count: count), out: [CGRect] = []
        for view in subviews {
            let at = ends.indices.min { (ends[$0], $0) < (ends[$1], $1) } ?? 0
            let height = view.sizeThatFits(ProposedViewSize(width: column, height: nil)).height
            let top = ends[at] > 0 ? ends[at] + spacing : 0
            out.append(CGRect(x: CGFloat(at) * (column + spacing), y: top, width: column, height: height))
            ends[at] = top + height
        }
        return (out, ends.max() ?? 0)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.map { $0.isFinite ? $0 : narrowest } ?? narrowest
        return CGSize(width: width, height: frames(width, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, f) in zip(subviews, frames(bounds.width, subviews).frames) {
            view.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(f.size))
        }
    }
}

struct LifeCard<Content: View>: View {
    var tint: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.surface)
                    .overlay { if let tint { RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(tint.opacity(0.10)) } }
            }
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
    }
}

struct LifeSectionTitle: View {
    let text: String
    let systemImage: String
    init(_ text: String, systemImage: String) { self.text = text; self.systemImage = systemImage }
    var body: some View {
        Label(text, systemImage: systemImage).font(.title3.weight(.bold)).symbolRenderingMode(.hierarchical)
    }
}

struct LifeStat: View {
    let title: String
    let value: String
    var note: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Theme.muted)
            Text(value).font(.title2.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)

                .fixedSize(horizontal: false, vertical: true)
            if let note { Text(note).font(.caption).foregroundStyle(Theme.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 12))
    }
}


struct TrainingCalendar: View {
    let cells: [LifePilotScreenModel.TrainingCell]
    var showMinutes = false
    private static let names = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]

    var body: some View {
        if !cells.isEmpty {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(Self.names, id: \.self) { name in
                        Text(name).font(.caption2).lineLimit(1).minimumScaleFactor(0.6).fixedSize(horizontal: false, vertical: true).foregroundStyle(Theme.muted).frame(maxWidth: .infinity)
                    }
                }
                ForEach(0..<(cells.count + 6) / 7, id: \.self) { row in
                    HStack(spacing: 6) {
                        ForEach(cells.dropFirst(row * 7).prefix(7)) { cell in
                            VStack(spacing: 0) {
                                Text("\(cell.day.day)")
                                    .font(.subheadline.weight(cell.done ? .bold : .regular))
                                if showMinutes {
                                    Text(cell.minutes > 0 ? "\(cell.minutes) dk" : (cell.done ? "✓" : " "))
                                        .font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                                }
                            }
                                .foregroundStyle(cell.done ? Theme.onCompleted : (cell.isFuture ? Color.secondary.opacity(0.5) : Color.primary))
                                .frame(maxWidth: .infinity, minHeight: showMinutes ? 44 : 34)
                                .background(RoundedRectangle(cornerRadius: 8)
                                    .fill(cell.done ? Theme.completed : Color.secondary.opacity(0.15)))
                                .overlay(RoundedRectangle(cornerRadius: 8)
                                    .stroke(cell.isToday ? Theme.accent : Color.clear, lineWidth: 2))
                                .accessibilityLabel("\(cell.day.day). gün, " + (showMinutes ? (cell.minutes > 0 ? "\(cell.minutes) dakika" : (cell.done ? "yapıldı" : "yok")) : (cell.done ? "antrenman yapıldı" : "antrenman yok")))
                        }
                    }
                }
            }
        }
    }
}

struct WeekDots: View {
    let done: Int
    let target: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<max(target, done), id: \.self) { i in
                Capsule().fill(i < done ? Theme.completed : Color.secondary.opacity(0.25)).frame(height: 8)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(done) / \(target) antrenman")
    }
}



struct WaterCard: View {
    @Bindable var model: LifePilotScreenModel
    @State private var showHistory = false

    private static let targets = Array(stride(from: 1000, through: 5000, by: 250))

    var body: some View {
        let ml = model.shownWater
        let target = model.state?.waterTarget ?? LifePilotState.defaultWaterTarget
        let reached = ml >= target
        LifeCard {
            HStack {
                LifeSectionTitle("Su", systemImage: "drop.fill")
                Spacer()
                Menu {
                    Picker("Günlük hedef", selection: Binding(get: { target }, set: { model.setWaterTarget($0) })) {
                        ForEach(Self.targets, id: \.self) { Text(LifePilotScreenModel.litres($0)).tag($0) }
                    }
                } label: {
                    Label("Hedef: " + LifePilotScreenModel.litres(target), systemImage: "slider.horizontal.3")
                        .font(.subheadline)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(ml > 0 ? LifePilotScreenModel.litres(ml) : "Kayıt yok").font(.title.weight(.bold).monospacedDigit())
                Text("/ " + LifePilotScreenModel.litres(target)).font(.title3).foregroundStyle(Theme.muted)
                Spacer()
                if reached { Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(Theme.completed) }
            }
            if ml > 0 {
                ProgressView(value: min(Double(ml) / Double(max(target, 1)), 1))
                    .tint(reached ? Theme.completed : Theme.accent)
            }
            HStack(spacing: 10) {
                Button { model.changeWater(by: 250, on: model.screenDay) } label: {
                    Text("+250 ml").frame(maxWidth: .infinity)
                }
                .buttonStyle(ThemePrimaryButtonStyle()).tint(Theme.accent).controlSize(.large)

                Button { model.changeWater(by: -min(250, ml), on: model.screenDay) } label: {
                    Image(systemName: "minus").frame(width: 44)
                }
                .buttonStyle(.bordered).controlSize(.large)
                .disabled(ml <= 0)
                .accessibilityLabel(ml < 250 ? "Suyu sıfırla" : "250 ml geri al")
            }
            Button { showHistory = true } label: {
                Label("Son 2 hafta: gün gün", systemImage: "calendar").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .sheet(isPresented: $showHistory) { LifeHistorySheet(model: model, kind: .water) }
    }
}



struct WeightChart: View {
    let points: [(date: Date, value: Double)]
    var label = "Kilo"
    var unit = "kg"


    var fat: [(date: Date, percent: Double, kg: Double)] = []

    private struct Point: Identifiable {
        let id: Int
        let date: Date
        let value: Double
    }

    var body: some View {
        let items = points.enumerated().map { Point(id: $0.offset, date: $0.element.date, value: $0.element.value) }
        if let scale = FatChartScale(weights: items.map(\.value), fatPercents: fat.map(\.percent)) {
            withFat(items, scale: scale)
        } else {
            let low = (items.map(\.value).min() ?? 0) - 1
            let high = (items.map(\.value).max() ?? 0) + 1
            Chart(items) { p in
                LineMark(x: .value("Tarih", p.date), y: .value(label, p.value))
                    .interpolationMethod(.catmullRom)
                PointMark(x: .value("Tarih", p.date), y: .value(label, p.value))
                    .symbolSize(30)
            }
            .chartYScale(domain: low...high)
            .frame(height: 160)
            .accessibilityLabel("\(label) grafiği, son 60 gün, birim \(unit)")
        }
    }



    private func withFat(_ items: [Point], scale: FatChartScale) -> some View {
        let fatItems = fat.enumerated().map { Point(id: $0.offset, date: $0.element.date, value: scale.plotted($0.element.percent)) }
        return VStack(alignment: .leading, spacing: 6) {
            Chart {
                ForEach(items) { p in
                    LineMark(x: .value("Tarih", p.date), y: .value("Değer", p.value), series: .value("Seri", "Kilo"))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(Theme.accent)
                    PointMark(x: .value("Tarih", p.date), y: .value("Değer", p.value))
                        .symbolSize(30)
                        .foregroundStyle(Theme.accent)
                }
                ForEach(fatItems) { p in
                    LineMark(x: .value("Tarih", p.date), y: .value("Değer", p.value), series: .value("Seri", "Yağ"))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(Theme.warning)
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 3]))
                    PointMark(x: .value("Tarih", p.date), y: .value("Değer", p.value))
                        .symbolSize(24)
                        .symbol(.diamond)
                        .foregroundStyle(Theme.warning)
                }
            }
            .chartYScale(domain: scale.weight)
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let v = value.as(Double.self) { Text(LifeNumber.format(v)) }
                    }
                }

                AxisMarks(position: .trailing, values: scale.ticks(maxCount: 5)) { value in
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text("%" + LifeNumber.format(scale.percent(at: v).rounded(), digits: 0))
                        }
                    }
                }
            }
            .frame(height: 170)
            HStack(spacing: 14) {
                Label("Kilo (kg, solda)", systemImage: "circle.fill").foregroundStyle(Theme.accent)
                Label("Yağ (%, sağda)", systemImage: "diamond.fill").foregroundStyle(Theme.warning)
            }
            .font(.caption)
            .labelStyle(.titleAndIcon)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.fatSummary(fat) ?? "Kilo ve yağ grafiği, son 60 gün")
    }


    static func fatSummary(_ fat: [(date: Date, percent: Double, kg: Double)]) -> String? {
        guard let first = fat.first, let last = fat.last else { return nil }
        return "Kilo ve yağ grafiği, son 60 gün; yağ %\(LifeNumber.format(first.percent)) → %\(LifeNumber.format(last.percent))"
    }
}



struct LifeAmountDetail: View {
    enum Kind: Hashable, Identifiable {
        case water, drums
        var id: Self { self }
    }
    @Bindable var model: LifePilotScreenModel
    let kind: Kind
    @State private var amount = ""
    @State private var correction = false
    @State private var problem: String?
    @State private var shownDay: LocalDay?

    @State private var shownPast: LocalDay?
    @State private var shownValue = 0
    @State private var shownPractice: LifePilotState.PracticeRecord?
    @State private var seeded = false
    @Environment(\.dismiss) private var dismiss

    private var current: Int { kind == .water ? model.shownWater : (model.shownPractice(.drums)?.minutes ?? 0) }
    private var unit: String { kind == .water ? "ml" : "dk" }
    private var parsed: Int? {
        guard let n = Int(amount.trimmingCharacters(in: .whitespacesAndNewlines)),
              n >= (correction ? 0 : 1), n <= (kind == .water ? 10000 : 1440) else { return nil }
        return n
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                Section(model.words("Bugünkü kayıt", past: model.pastDayName ?? "")) {
                    Text(shownValue > 0 ? "\(shownValue) \(unit)" : "Kayıtlı miktar / süre yok")
                    Toggle(model.words("Bugünkü toplamı düzelt", past: "O günün toplamını düzelt"), isOn: $correction)
                    TextField(correction ? "Doğru toplam (\(unit))" : "Eklenecek (\(unit))", text: $amount)
                        .keyboardType(.numberPad)
                    if let problem { Text(problem).foregroundStyle(Theme.warning) }
                }
                Section {
                    Button(correction ? "Toplamı güncelle" : "Ekle") { save() }
                        .disabled(parsed == nil || !seeded)
                } footer: {
                    Text(model.words("Yalnızca bugünkü kaydı değiştirir. Geçmiş kayıtlar saklanır.", past: "Yalnızca o günün kaydını değiştirir."))
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle(kind == .water ? "Su miktarı" : "Bateri süresi")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
            }
            .onAppear {
                guard !seeded else { return }
                model.refreshClock()
                shownDay = model.screenDay; shownPast = model.isPast ? shownDay : nil; shownValue = current; shownPractice = model.shownPractice(.drums); seeded = true
            }
        }
    }

    private func save() {
        guard let n = parsed, let shownDay else { return }
        let saved = model.saveCustomAmount(n, correction: correction, water: kind == .water, on: shownPast,
            expectedDay: shownDay, expectedWater: shownValue, expectedPractice: shownPractice)
        if saved { dismiss() } else { problem = model.message ?? "Kaydedilemedi." }
    }
}


private struct LifeRootOpener: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.sidebarOpener() } else { content }
    }
}
