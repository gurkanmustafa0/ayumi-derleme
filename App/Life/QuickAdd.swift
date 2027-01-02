import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif










struct QuickAddOverlay: ViewModifier {
    @Bindable var life: LifePilotScreenModel

    var openStudy: (() -> Void)?


    var hidden = false

    var addTask: (() -> Void)?

    var askCoach: ((String) -> Void)?
    @State private var showSheet = false
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content

            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !hidden {
                    VStack(spacing: 10) {
                        if !showSheet { QuickUndoBanner(model: life) }
                        Button { showSheet = true } label: {
                            Label("Ekle", systemImage: "plus")
                                .font(.headline)
                                .padding(.horizontal, 26)
                                .frame(minHeight: 48)
                                .foregroundStyle(Theme.onAccent)
                                .background(Theme.accent, in: Capsule())
                                .shadow(color: Theme.accent.opacity(0.3), radius: 10, y: 4)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Su, yemek, spor, kilo, TUS, bateri, uyku ya da iş ekle")
                    }
                    .padding(.bottom, 14)


                    .padding(.top, typeSize.isAccessibilitySize ? 10 : 0)
                    .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil)
                    .background(typeSize.isAccessibilitySize ? Theme.background : Color.clear)
                }
            }
            .onChange(of: life.browsedDay) { _, _ in showSheet = false }
            .onChange(of: hidden) { (_: Bool, isHidden: Bool) in
                if isHidden { showSheet = false }
            }
            .sheet(isPresented: $showSheet) {
                QuickAddSheet(model: life, openStudy: openStudy.map { open in { showSheet = false; open() } },
                              addTask: life.isPast ? nil : addTask.map { open in { showSheet = false; open() } },

                              askCoach: life.isPast ? nil : askCoach.map { ask in { text in showSheet = false; ask(text) } })
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sensoryFeedback(.success, trigger: life.quickSaves)
    }
}

extension View {
    func quickAdd(life: LifePilotScreenModel, openStudy: (() -> Void)? = nil, hidden: Bool = false,
                  addTask: (() -> Void)? = nil, askCoach: ((String) -> Void)? = nil) -> some View {
        modifier(QuickAddOverlay(life: life, openStudy: openStudy, hidden: hidden, addTask: addTask, askCoach: askCoach))
    }
}


struct QuickUndoBanner: View {
    @Bindable var model: LifePilotScreenModel

    var body: some View {
        if let q = model.lastQuick, q.isFresh {
            HStack(spacing: 12) {
                Label(q.text, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Theme.completed)
                    .lineLimit(2)
                Button("Geri al") { model.undoQuick() }
                    .fontWeight(.semibold)
            }
            .font(.subheadline)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: q.id) {
                try? await Task.sleep(for: .seconds(6))
                guard !Task.isCancelled else { return }
                if model.lastQuick?.id == q.id { withAnimation { model.lastQuick = nil } }
            }
        }
    }
}

struct QuickAddSheet: View {
    @Bindable var model: LifePilotScreenModel
    var openStudy: (() -> Void)?
    var addTask: (() -> Void)?
    var askCoach: ((String) -> Void)?
    @State private var coachText = ""


    enum Page: Hashable { case meal, weight, drums, sleep }

    @State private var weightText = ""
    @FocusState private var weightFieldFocused: Bool

    @State private var fatText = ""
    @State private var fatUnit: LifePilotState.FatUnit = .percent
    @State private var mealEditor: MealDraft?
    @State private var askWeight = false


    @State private var order: [QuickRecordKind] = []
    @State private var favourite: LifePilotScreenModel.MealTemplate?
    @State private var path: [Page] = []
    @Environment(\.dismiss) private var dismiss

    private static let drumMinutes = [15, 30, 45, 60]

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                        tiles
                    }
                    if let askCoach {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles").foregroundStyle(Theme.accent)
                            TextField("ya da yaz: “2 bardak su, öğlen tavuk pilav”", text: $coachText)
                                .submitLabel(.send)
                                .onSubmit { send(askCoach) }
                            if !coachText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Button { send(askCoach) } label: {
                                    Image(systemName: "arrow.up.circle.fill").font(.title2).foregroundStyle(Theme.accent)
                                }
                                .accessibilityLabel("Koça gönder")
                            }
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 46)
                        .background(Theme.card, in: Capsule())
                        Text("Yazdığını koç kaydeder; yanlışsa “Geri al”.")
                            .font(.caption).foregroundStyle(Theme.muted)
                    }
                    if let message = model.message {
                        Label(message, systemImage: "info.circle").font(.footnote).foregroundStyle(Theme.warning)
                    }
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle(model.pastDayName.map { $0 + " gününe ekle" } ?? "Ne ekleyelim?")
            .navigationDestination(for: Page.self) { page in
                Group {
                    switch page {
                    case .meal: Form { Group { mealSection }.listRowBackground(Theme.card) }
                    .themedList().navigationTitle("Yemek")
                    case .weight: Form { Group { weightSection }.listRowBackground(Theme.card) }
                    .themedList().navigationTitle("Kilo")
                    case .drums: Form { Group { drumsSection }.listRowBackground(Theme.card) }
                    .themedList().navigationTitle("Bateri")
                    case .sleep: Form { Group { QuickSleepSection(model: model) }.listRowBackground(Theme.card) }
                    .themedList().navigationTitle("Uyku")
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .modifier(pageChrome)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() }.fontWeight(.semibold) }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Tamam") { weightFieldFocused = false }
                }
            }
            .safeAreaInset(edge: .bottom) {
                QuickUndoBanner(model: model).padding(.bottom, 8)
            }
            .animation(.default, value: model.lastQuick?.id)
            .onAppear {
                model.refreshClock()
                if order.isEmpty {
                    favourite = model.recentMeals(limit: 1).first
                    order = model.quickOrder(availableKinds)
                }
            }
        }
        .environment(\.locale, Locale(identifier: "tr_TR"))
    }



    private var pageChrome: PageChrome {
        PageChrome(model: model, mealEditor: $mealEditor, askWeight: $askWeight,
                   closeKeyboard: { weightFieldFocused = false }, confirmWeight: {
                       if let weight = weightToSave, model.quickWeight(weight, confirmed: true, fat: fatToSave.value, fatUnit: fatUnit, on: model.screenDay) == .saved {
                           weightText = ""
                           fatText = ""
                       }
                   })
    }

    struct PageChrome: ViewModifier {
        @Bindable var model: LifePilotScreenModel
        @Binding var mealEditor: MealDraft?
        @Binding var askWeight: Bool
        let closeKeyboard: () -> Void
        let confirmWeight: () -> Void

        func body(content: Content) -> some View {
            content
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 6) {
                        if let message = model.message {
                            Label(message, systemImage: "info.circle").font(.footnote).foregroundStyle(Theme.warning)
                                .padding(.horizontal)
                        }
                        QuickUndoBanner(model: model)
                    }
                    .padding(.bottom, 8)
                }
                .animation(.default, value: model.lastQuick?.id)
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("Tamam") { closeKeyboard() }
                    }
                }
                .sheet(item: $mealEditor) { MealSheet(model: model, draft: $0) }
                .alert("Bu değer alışılmışın dışında", isPresented: $askWeight) {
                    Button("Yine de kaydet") { confirmWeight() }
                    Button("Düzelt", role: .cancel) {}
                } message: {
                    Text("Yanlış seçilmiş olabilir. Doğruysa yine de kaydedebilirsin.")
                }
        }
    }

    private func send(_ ask: (String) -> Void) {
        let text = coachText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        coachText = ""
        ask(text)
    }




    private var availableKinds: [QuickRecordKind] {
        var kinds: [QuickRecordKind] = [.water, .drums, .workout, .meal, .weight, .sleep]
        if favourite != nil { kinds.append(.favouriteMeal) }
        if openStudy != nil { kinds.append(.study) }
        if addTask != nil { kinds.append(.task) }
        return kinds
    }


    @ViewBuilder private var tiles: some View {
        ForEach(order, id: \.self) { kind in
            tile(kind)
        }
    }

    @ViewBuilder private func tile(_ kind: QuickRecordKind) -> some View {
        switch kind {
        case .water: waterTile
        case .drums: drumsTile
        case .favouriteMeal: favouriteTile
        case .study: studyTile
        case .workout: workoutTile
        case .meal: mealTile
        case .weight: weightTile
        case .sleep: sleepTile
        case .task: taskTile
        }
    }


    private var waterTile: some View {
        let today: String = model.shownWater > 0 ? " · " + LifePilotScreenModel.litres(model.shownWater) : ""
        return Button { model.quickTap(.water, on: model.screenDay) } label: {
            QuickTile(symbol: "drop.fill", tint: Theme.accent, title: "Su", detail: "+250 ml" + today)
        }
        .accessibilityHint("Her dokunuş 250 ml ekler")
    }


    private var drumsTile: some View {
        let record = model.shownPractice(.drums)
        let today: String = record.map { $0.minutes > 0 ? model.words(" · bugün ", past: " · o gün ") + "\($0.minutes) dk" : " · yapıldı" } ?? ""
        return Button { model.quickTap(.drums, on: model.screenDay) } label: {
            QuickTile(symbol: "music.note", tint: Theme.accent, title: "Bateri", detail: "+15 dk" + today)
        }
        .contextMenu {
            Button { path.append(.drums) } label: { Label("Başka süre…", systemImage: "clock") }
        }
        .accessibilityHint("Her dokunuş 15 dakika ekler")
        .accessibilityAction(named: "Başka süre") { path.append(.drums) }
    }


    @ViewBuilder private var favouriteTile: some View {
        if let favourite {
            Button { model.quickMeal(favourite, on: model.screenDay) } label: {
                QuickTile(symbol: "arrow.clockwise", tint: Theme.accent, title: "Sık öğün", detail: favourite.label)
            }
            .accessibilityHint(model.words("Dokununca bu öğün bugüne eklenir", past: "Dokununca bu öğün o güne eklenir"))
        }
    }

    @ViewBuilder private var studyTile: some View {
        if let openStudy {
            Button { openStudy() } label: {
                QuickTile(symbol: "book.fill", tint: Theme.accent, title: "TUS", detail: "oturum gir")
            }
        }
    }


    private var workoutTile: some View {
        let done: Bool = model.shownWorkout != nil
        return Button { model.quickWorkout(on: model.screenDay) } label: {
            QuickTile(symbol: done ? "checkmark.circle.fill" : "figure.strengthtraining.traditional",
                      tint: Theme.accent, title: "Spor", detail: done ? model.words("bugün yapıldı", past: "yapıldı") : "dokun: yaptım", done: done)
        }
        .disabled(done)
    }

    private var mealTile: some View {
        NavigationLink(value: Page.meal) {
            QuickTile(symbol: "fork.knife", tint: Theme.accent, title: "Yemek",
                      detail: model.recentMeals(limit: 1).first.map { "son: " + $0.title } ?? "öğün ekle")
        }
    }

    private var weightTile: some View {
        NavigationLink(value: Page.weight) {
            QuickTile(symbol: "scalemass.fill", tint: Theme.accent, title: "Kilo",
                      detail: model.lastWeight.map { "son: " + LifeNumber.format($0.value) } ?? "ilk tartı",
                      done: model.shownWeighed)
        }
    }

    private var sleepTile: some View {
        NavigationLink(value: Page.sleep) {
            QuickTile(symbol: "bed.double.fill", tint: Theme.accent, title: "Uyku",
                      detail: model.shownSleep.map { QuickSleepSection.length($0.minutes) } ?? model.words("dün gece", past: "o gece"),
                      done: model.shownSleep != nil)
        }
    }

    @ViewBuilder private var taskTile: some View {
        if let addTask {
            Button { addTask() } label: {
                QuickTile(symbol: "checklist", tint: Theme.accent, title: "İş", detail: "plana ekle")
            }
        }
    }

    private var drumsSection: some View {
        Section {
            HStack(spacing: 8) {
                ForEach(Self.drumMinutes, id: \.self) { m in
                    Button("+\(m) dk") { model.quickPractice(m, .drums, on: model.screenDay) }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                }
            }
        } footer: {
            Text((model.shownPractice(.drums).map { $0.minutes > 0 ? model.words("Bugün: ", past: "O gün: ") + "\($0.minutes) dk" : "Yapıldı, süre bilinmiyor" } ?? model.words("Bugün kayıt yok", past: "Kayıt yok"))
                 + ". Dokunduğun an eklenir.")
        }
    }

    @ViewBuilder private var mealSection: some View {
        if !model.recipes.isEmpty {
            Section("Tariflerim · dokun, 1 porsiyon eklensin") {
                FlowLayout(spacing: 8) {
                    ForEach((model.day.flatMap { model.state?.frequentRecipes(on: $0) } ?? model.recipes).prefix(12)) { recipe in
                        Button { model.addRecipeMeal(recipe, portions: 1, on: model.screenDay) } label: { Text(recipe.name).lineLimit(1) }.buttonStyle(.bordered)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        Section {
            let recent = model.recentMeals()
            if !recent.isEmpty {
                FlowLayout(spacing: 8) {
                    ForEach(recent) { t in
                        Button { model.quickMeal(t, on: model.screenDay) } label: { Text(t.label).lineLimit(1) }
                            .buttonStyle(.bordered)
                    }
                }
                .padding(.vertical, 4)
            }
            Button { mealEditor = MealDraft() } label: { Label("Başka öğün…", systemImage: "fork.knife") }
        } header: {
            Text(model.recentMeals().isEmpty ? "Öğün" : "Son yediklerin · dokun, eklensin")
        }
    }


    static let weightRange: ClosedRange<Double> = 30...250



    private var typedWeight: Double?? {
        guard !weightText.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        guard case .some(.some(let v)) = LifeNumber.parse(weightText), Self.weightRange.contains(v) else { return .some(nil) }
        return .some(.some((v * 10).rounded() / 10))
    }


    private var weightToSave: Double? {
        typedWeight.flatMap { $0 }
    }

    private var fatToSave: FatInput {
        FatInput.read(fatText, unit: fatUnit, weightKg: weightToSave ?? 70)
    }

    private var weightSection: some View {
        Section {
            HStack {
                Text("Kilo")
                TextField("Örn. 72,5", text: $weightText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused($weightFieldFocused)
                Text("kg").foregroundStyle(Theme.muted)
            }
            if case .some(.none) = typedWeight {
                Text("30 ile 250 kg arasında bir sayı yaz (72,5 ya da 72.5).")
                    .font(.footnote).foregroundStyle(Theme.warning)
            }
            if let weight = weightToSave {
                FatEntry(text: $fatText, unit: $fatUnit, weightKg: weight)
            }
            Button {
                guard let value = weightToSave, fatToSave != .invalid else { return }
                weightFieldFocused = false
                switch model.quickWeight(value, confirmed: false, fat: fatToSave.value, fatUnit: fatUnit, on: model.screenDay) {
                case .needsConfirmation: askWeight = true
                case .saved:
                    weightText = ""
                    fatText = ""
                case .failed: break
                }
            } label: {
                Text("Kaydet").frame(maxWidth: .infinity)
            }
            .buttonStyle(ThemePrimaryButtonStyle())
            .disabled(weightToSave == nil || fatToSave == .invalid)
        } footer: {
            if let past = model.pastDayName {
                Text(past + " gününe yazılır.")
            } else if model.weighedToday, let w = model.lastWeight {
                Text("Bugün girildi: \(LifeNumber.format(w.value)) kg" + (LifePilotScreenModel.fatText(w).map { ", \($0)" } ?? "")
                     + ". Yeniden kaydedersen ikinci ölçüm olur.")
            } else if let w = model.lastWeight {
                Text("Son ölçüm \(LifeNumber.format(w.value)) kg. " + LifePilotScreenModel.quickWeightWhen())
            } else {
                Text("İlk ölçümün: kilonu yaz, sonra kaydet. " + LifePilotScreenModel.quickWeightWhen())
            }
        }
    }
}





struct QuickSleepSection: View {
    @Bindable var model: LifePilotScreenModel
    @State private var editing = false
    @State private var bed = QuickSleepSection.date(minute: 30)
    @State private var wake = QuickSleepSection.date(minute: 7 * 60 + 30)


    @State private var didSeed = false

    var body: some View {
        Section {
            if let saved = model.shownSleep, !editing {
                LabeledContent(model.words("Dün gece", past: "O gece")) {
                    Text("\(LifePilotScreenModel.clock(saved.bed))–\(LifePilotScreenModel.clock(saved.wake)) · \(Self.length(saved.minutes))")
                        .monospacedDigit()
                }
                Button { start(from: saved.bed, saved.wake) } label: { Label("Düzenle", systemImage: "pencil") }
            } else {
                DatePicker("Yattım", selection: $bed, displayedComponents: .hourAndMinute)
                DatePicker("Kalktım", selection: $wake, displayedComponents: .hourAndMinute)
                Button {
                    if model.setSleep(bed: Self.minute(of: bed), wake: Self.minute(of: wake), on: model.screenDay) { editing = false }
                } label: {
                    Label(model.shownSleep == nil ? "Uykuyu kaydet" : "Değişikliği kaydet", systemImage: "bed.double.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ThemePrimaryButtonStyle())
                .tint(Theme.area(.tus))
                if editing {
                    Button("Vazgeç", role: .cancel) { editing = false }
                }
            }
        } header: {
            Text("Uyku")
        } footer: {
            if let past = model.pastDayName {
                Text(past + " sabahı biten gece.")
            } else if let note = model.sleepNote {
                Text(note)
            } else if model.shownSleep == nil {
                Text("Bu sabah biten gece. Saatleri değiştirip kaydet; " + Self.length(Self.span(bed: Self.minute(of: bed), wake: Self.minute(of: wake))) + ".")
            }
        }
        .onAppear {

            guard !didSeed else { return }
            didSeed = true
            if let last = model.lastSleep { bed = Self.date(minute: last.bed); wake = Self.date(minute: last.wake) }
        }
    }

    private func start(from bedMinute: Int, _ wakeMinute: Int) {
        bed = Self.date(minute: bedMinute)
        wake = Self.date(minute: wakeMinute)
        editing = true
    }


    static func span(bed: Int, wake: Int) -> Int { bed < wake ? wake - bed : 1440 - bed + wake }

    static func length(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h) sa" : "\(h) sa \(m) dk"
    }


    static func date(minute: Int) -> Date {
        let now = Date()
        return Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: now) ?? now
    }

    static func minute(of date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}


struct QuickTile: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    var done = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: symbol).font(.title2).foregroundStyle(done ? Theme.completed : tint)
                .frame(height: 30)
            Text(title).font(.headline).foregroundStyle(Theme.text)
            Text(detail).font(.caption).foregroundStyle(Theme.muted).lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(done ? Theme.completedSurface : Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}



struct PastDayBar: View {
    let model: LifePilotScreenModel

    var inset = false

    var body: some View {
        if let name = model.pastDayName {
            HStack(spacing: 10) {
                Label(name, systemImage: "calendar").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                Button("Bugüne dön") { model.showToday() }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).buttonStyle(.plain)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 14)
            .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: inset ? 0 : 14, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("past-day-bar")
        }
    }
}
