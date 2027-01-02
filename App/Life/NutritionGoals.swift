import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif






struct NutritionProgressView: View {
    let progress: NutritionProgress
    var nutrition: DailyNutrition? = nil

    private func hasRecorded(_ item: MacroProgress) -> Bool {
        guard let nutrition else { return false }
        switch item.nutrient {
        case .kcal: return nutrition.kilocalories.recorded != nil
        case .protein: return nutrition.protein.recorded != nil
        case .carbs: return nutrition.carbs.recorded != nil
        case .fat: return nutrition.fat.recorded != nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if progress.items.allSatisfy({ hasRecorded($0) && $0.mealsMissingValue == 0 }), let line = progress.summaryLine {
                Text(line).font(.headline).monospacedDigit().fixedSize(horizontal: false, vertical: true)
            }
            ForEach(progress.items, id: \.nutrient) { item in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(item.nutrient.title).font(.caption).foregroundStyle(Theme.muted)
                        Spacer()
                        Text(hasRecorded(item) ? ((item.mealsMissingValue > 0 ? "En az " : "") + Self.amount(item)) : "Kayıt yok / \(item.target) \(item.nutrient.unit)").font(.caption).monospacedDigit().foregroundStyle(Theme.muted)
                    }
                    if hasRecorded(item) { ProgressView(value: item.fraction).tint(Self.tint(item)) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.nutrient.title): " + (hasRecorded(item) ? (item.mealsMissingValue > 0 ? "En az " : "") + Self.amount(item) : "Kayıt yok"))
            }
            if progress.items.allSatisfy({ hasRecorded($0) && $0.mealsMissingValue == 0 }), let remaining = progress.remainingLine {
                Text(remaining).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            let missing = progress.items.filter { $0.mealsMissingValue > 0 }.map(\.nutrient.title)
            if !missing.isEmpty {
                Text("Bazı öğünlerde " + missing.joined(separator: ", ").lowercased(with: Locale(identifier: "tr_TR"))
                     + " girilmemiş; bu toplamlar en az gösterilen kadar.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }

    static func amount(_ item: MacroProgress) -> String {
        "\(LifeNumber.format(item.eaten, digits: 0)) / \(item.target) \(item.nutrient.unit)"
    }


    static func tint(_ item: MacroProgress) -> Color {
        if item.nutrient != .protein, item.over > 0 { return Theme.warning }
        return item.reached ? Theme.completed : Theme.accent
    }
}



struct NutritionTargetsSheet: View {
    @Bindable var model: LifePilotScreenModel
    @State private var kcal: Double?
    @State private var protein: Double?
    @State private var carbs: Double?
    @State private var fat: Double?
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    private static let suggested = LifePilotState.suggestedTargets

    static func suggestionText(_ t: LifePilotState.NutritionTargets) -> String {
        "Önerilen: \(t.kcal ?? 0) kcal · P \(t.protein ?? 0) g · K \(t.carbs ?? 0) g · Y \(t.fat ?? 0) g"
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    Button {
                        kcal = Self.suggested.kcal.map { Double($0) }
                        protein = Self.suggested.protein.map { Double($0) }
                        carbs = Self.suggested.carbs.map { Double($0) }
                        fat = Self.suggested.fat.map { Double($0) }
                    } label: {
                        Label(Self.suggestionText(Self.suggested), systemImage: "wand.and.stars")
                    }
                } footer: {
                    Text("Dokununca değerler aşağıya dolar; \"Kaydet\" ile onaylarsın.")
                }
                Section {
                    AmountField(title: "Kalori", unit: "kcal", value: $kcal,
                                range: Self.range(LifePilotState.kcalTargetRange))
                    AmountField(title: "Protein", unit: "g", value: $protein,
                                range: Self.range(LifePilotState.proteinTargetRange))
                    AmountField(title: "Karbonhidrat", unit: "g", value: $carbs,
                                range: Self.range(LifePilotState.carbsTargetRange))
                    AmountField(title: "Yağ", unit: "g", value: $fat,
                                range: Self.range(LifePilotState.fatTargetRange))
                } header: {
                    Text("Günlük hedefler")
                } footer: {
                    Text("Boş bıraktığın besin için hedef olmaz ve kartta gösterilmez.")
                }
                if let problem { Section { Text(problem).foregroundStyle(Theme.warning) } }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Beslenme hedefleri")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Kaydet", action: save).fontWeight(.semibold) }
            }
            .onAppear {
                let t = model.state?.nutritionTargets ?? .init()
                kcal = t.kcal.map { Double($0) }
                protein = t.protein.map { Double($0) }
                carbs = t.carbs.map { Double($0) }
                fat = t.fat.map { Double($0) }
            }
        }
    }

    static func range(_ r: ClosedRange<Int>) -> ClosedRange<Double> { Double(r.lowerBound)...Double(r.upperBound) }

    private func save() {
        func whole(_ v: Double?) -> Int? { v.map { Int($0.rounded()) } }
        let t = LifePilotState.NutritionTargets(kcal: whole(kcal), protein: whole(protein), carbs: whole(carbs), fat: whole(fat))
        if model.setNutritionTargets(t) { dismiss() } else { problem = model.message }
    }
}




struct RecipesSheet: View {
    @Bindable var model: LifePilotScreenModel
    @State private var editing: RecipeDraft?
    @State private var removing: LifePilotState.RecipeRecord?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List { Group {
                if let quick = model.lastQuick, quick.isFresh {
                    Section {
                        HStack {
                            Label(quick.text, systemImage: "checkmark.circle.fill").foregroundStyle(Theme.completed)
                            Spacer()
                            Button("Geri al") { model.undoQuick() }.buttonStyle(.bordered)
                        }
                    }
                }
                if let message = model.message {
                    Section { Text(message).foregroundStyle(Theme.warning) }
                }
                Section {
                    if model.recipes.isEmpty {
                        Text("Henüz tarif yok. Sık yaptığın bir yemeği bir kez gir; sonra tek dokunuşla öğün olarak eklersin.")
                            .foregroundStyle(Theme.muted)
                    }
                    ForEach(model.recipes) { recipe in
                        RecipeRow(recipe: recipe, addGrams: { _ = model.addRecipeMeal(recipe, grams: $0, on: model.screenDay) }) { portions in _ = model.addRecipeMeal(recipe, portions: portions, on: model.screenDay) }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { removing = recipe } label: { Label("Sil", systemImage: "trash") }
                                Button { editing = RecipeDraft(recipe) } label: { Label("Düzenle", systemImage: "pencil") }
                            }
                            .contextMenu {
                                Button { editing = RecipeDraft(recipe) } label: { Label("Düzenle", systemImage: "pencil") }
                                Button(role: .destructive) { removing = recipe } label: { Label("Sil", systemImage: "trash") }
                            }
                    }
                } footer: {
                    Text("Değerler 1 porsiyon içindir; ×0,5 / ×1 / ×1,5 / ×2 \(model.words("bugüne", past: "o güne")) öğün ekler; ağırlığını yazdığın tarif \"g\" ile gramla eklenir. Koç da tariflerini bilir: \"2 porsiyon bizim köfte yedim\" tariften hesaplanır. \(model.recipes.count)/\(LifePilotState.maximumRecipes) tarif.")
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Tariflerim")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { editing = RecipeDraft() } label: { Label("Yeni tarif", systemImage: "plus") }
                        .disabled(model.recipes.count >= LifePilotState.maximumRecipes)
                }
            }
            .sheet(item: $editing) { draft in RecipeEditSheet(model: model, draft: draft) }
            .confirmationDialog("Tarif silinsin mi?", isPresented: Binding(get: { removing != nil },
                                                                         set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible, presenting: removing) { recipe in
                Button("Sil", role: .destructive) { model.removeRecipe(recipe.id) }
            } message: { recipe in
                Text("\"\(recipe.name)\" silinir; ondan eklenmiş öğünler kalır.")
            }
        }
    }
}

struct RecipeRow: View {
    let recipe: LifePilotState.RecipeRecord
    var addGrams: ((Double) -> Void)? = nil
    let add: (Double) -> Void
    @State private var weighing = false
    @State private var grams: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(recipe.name).font(.body.weight(.semibold))
            Text(Self.detail(recipe)).font(.subheadline).foregroundStyle(Theme.muted).monospacedDigit()
            if let note = recipe.note { Text(note).font(.caption).foregroundStyle(Theme.muted) }
            HStack(spacing: 8) {
                ForEach(LifePilotState.portionChoices, id: \.self) { portions in
                    Button { add(portions) } label: {
                        Text("×" + LifePilotState.portionText(portions)).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("\(LifePilotState.portionText(portions)) porsiyon ekle")
                }
                if addGrams != nil, let one = recipe.portionGrams {
                    Button { grams = grams ?? one; weighing.toggle() } label: { Text("g").frame(maxWidth: .infinity) }.buttonStyle(.bordered)
                        .accessibilityLabel("Gramla ekle")
                }
            }
            if weighing, let addGrams, let one = recipe.portionGrams {
                AmountField(title: "Yediğin", unit: "g", value: $grams, range: 1...one * 10, allowsUnknown: false)
                Button("Ekle") { if let grams { addGrams(grams); weighing = false } }.buttonStyle(ThemePrimaryButtonStyle())
            }
        }
        .padding(.vertical, 4)
    }


    static func detail(_ r: LifePilotState.RecipeRecord) -> String {
        var parts: [String] = []
        if let v = r.kilocalories { parts.append(LifeNumber.format(v, digits: 0) + " kcal") }
        if let v = r.proteinGrams { parts.append("P " + LifeNumber.format(v) + " g") }
        if let v = r.carbsGrams { parts.append("K " + LifeNumber.format(v) + " g") }
        if let v = r.fatGrams { parts.append("Y " + LifeNumber.format(v) + " g") }
        var head = "1 porsiyon"
        if let g = r.portionGrams { head += " (" + LifeNumber.format(g, digits: 0) + " g)" }
        return head + ": " + (parts.isEmpty ? "değer girilmemiş" : parts.joined(separator: " · "))
    }
}

struct RecipeDraft: Identifiable {
    let id = UUID()
    var recipeID: UUID?
    var name = ""
    var kcal: Double?
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    var note = ""
    var grams: Double?

    init() {}

    init(_ r: LifePilotState.RecipeRecord) {
        recipeID = r.id
        name = r.name
        kcal = r.kilocalories
        protein = r.proteinGrams
        carbs = r.carbsGrams
        fat = r.fatGrams
        note = r.note ?? ""
        grams = r.portionGrams
    }
}

struct RecipeEditSheet: View {
    @Bindable var model: LifePilotScreenModel
    @State var draft: RecipeDraft
    @State private var problem: String?

    @State private var wholePot = false
    @State private var potPortions = 4
    @State private var potShown: LifePilotState.RecipeRecord?

    @State private var potOne: LifePilotState.RecipeRecord?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    LifeTextField(title: "Tarif adı", prompt: "Örn. Bizim köfte", text: $draft.name)
                    Text("\(draft.name.count)/\(LifePilotState.maximumTextLength) karakter")
                        .font(.caption)
                        .foregroundStyle(draft.name.count > LifePilotState.maximumTextLength ? Theme.warning : Color.secondary)
                }
                Section {
                    Picker("Değerler neyin?", selection: $wholePot) { Text("1 porsiyonun").tag(false); Text("Tamamının").tag(true) }.pickerStyle(.segmented)
                        .onChange(of: wholePot) { _, whole in potChosen(whole) }
                    if wholePot, let one = LifePilotState.perPortion(record, portions: Double(potPortions)) {
                        Text("Kaydedilecek: " + RecipeRow.detail(one)).font(.footnote).foregroundStyle(Theme.muted)
                    }
                    if wholePot { NumberField(title: "Kaç porsiyon çıkıyor", unit: "", value: $potPortions, range: 1...40)

                        .onChange(of: potPortions) { was, now in if draft.recipeID != nil, potUntouchedNow() { scalePot(from: was, to: now) } } }
                    AmountField(title: "Kalori", unit: "kcal", value: $draft.kcal,
                                range: 0...potScale(MealLog.maximumKilocalories))
                    AmountField(title: "Protein", unit: "g", value: $draft.protein,
                                range: 0...potScale(MealLog.maximumProteinGrams))
                    AmountField(title: "Karbonhidrat", unit: "g", value: $draft.carbs,
                                range: 0...potScale(MealLog.maximumCarbsGrams))
                    AmountField(title: "Yağ", unit: "g", value: $draft.fat,
                                range: 0...potScale(MealLog.maximumFatGrams))
                    AmountField(title: "Ağırlık (pişmiş)", unit: "g", value: $draft.grams,
                                range: 1...potScale(LifePilotState.portionGramsRange.upperBound))
                } header: {
                    Text("Değerler")
                } footer: {
                    Text("Ağırlığı yazarsan yemeği gramla da ekleyebilirsin. Bilmediğin değeri boş bırak; sıfır sayılmaz.")
                }
                Section {
                    LifeTextField(title: "Not (isteğe bağlı)", prompt: "Örn. 4 porsiyon çıkar", text: $draft.note)
                    let noteCount = draft.note.trimmingCharacters(in: .whitespacesAndNewlines).count
                    Text("\(noteCount)/\(LifePilotState.maximumRecipeNoteLength) karakter")
                        .font(.caption)
                        .foregroundStyle(noteCount > LifePilotState.maximumRecipeNoteLength ? Theme.warning : Color.secondary)
                }
                if let problem { Section { Text(problem).foregroundStyle(Theme.warning) } }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle(draft.recipeID == nil ? "Yeni tarif" : "Tarifi düzenle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Kaydet", action: save).fontWeight(.semibold) }
            }
        }
    }



    private func potChosen(_ whole: Bool) {
        guard draft.recipeID != nil else { return }
        if whole { potOne = record }
        scaleDraft(whole ? Double(potPortions) : 1 / Double(potPortions))
        potShown = whole ? record : nil
    }


    private func potUntouchedNow() -> Bool {
        guard let p = potShown else { return false }
        return p.kilocalories == draft.kcal && p.proteinGrams == draft.protein && p.carbsGrams == draft.carbs && p.fatGrams == draft.fat && p.portionGrams == draft.grams
    }



    private func scalePot(from was: Int, to now: Int) {
        guard let one = potOne else { return scaleDraft(Double(now) / Double(was)) }
        draft.kcal = one.kilocalories; draft.protein = one.proteinGrams; draft.carbs = one.carbsGrams; draft.fat = one.fatGrams; draft.grams = one.portionGrams
        scaleDraft(Double(now))
    }

    private func scaleDraft(_ by: Double) {
        defer { if wholePot { potShown = record } }
        func turn(_ v: Double?) -> Double? { v.map { ($0 * by * 10).rounded() / 10 } }
        draft.kcal = turn(draft.kcal); draft.protein = turn(draft.protein); draft.carbs = turn(draft.carbs); draft.fat = turn(draft.fat); draft.grams = turn(draft.grams)
    }

    private var record: LifePilotState.RecipeRecord {
        let note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
        return LifePilotState.RecipeRecord(id: draft.recipeID ?? draft.id, name: draft.name, kilocalories: draft.kcal, proteinGrams: draft.protein,
                                           carbsGrams: draft.carbs, fatGrams: draft.fat, note: note.isEmpty ? nil : note, portionGrams: draft.grams)
    }

    private func potScale(_ one: Double) -> Double { wholePot ? one * Double(potPortions) : one }

    private func save() {
        var recipe = record
        if wholePot {
            guard let one = LifePilotState.perPortion(recipe, portions: Double(potPortions)) else { problem = "Porsiyon sayısını kontrol et."; return }
            recipe = one
        }
        if model.saveRecipe(recipe) { dismiss() } else { problem = model.message }
    }
}




struct ProteinGoalCard: View {
    @Bindable var model: LifePilotScreenModel
    let addMeal: () -> Void
    let setGoals: () -> Void


    static func left(_ p: MacroProgress) -> String {
        if p.over > 0 { return LifeNumber.format(p.over, digits: 0) + " g fazla" }
        if p.reached { return "Hedef tamam" }
        return "Kalan " + LifeNumber.format(p.remaining, digits: 0) + " g"
    }

    var body: some View {
        LifeCard {
            LifeSectionTitle("Protein hedefi", systemImage: "bolt.heart")
            if let p = model.shownProgress?.item(.protein), model.shownNutrition?.protein.recorded != nil {
                HStack(spacing: 16) {
                    LifeRing(fraction: p.fraction, reached: p.reached, size: 84)
                    VStack(alignment: .leading, spacing: 4) {
                        Text((p.mealsMissingValue > 0 ? "En az " : "") + "\(LifeNumber.format(p.eaten, digits: 0)) / \(p.target) g")
                            .font(.system(size: 32, weight: .bold, design: .rounded)).monospacedDigit()
                        Text(p.mealsMissingValue > 0 ? "Eksik öğün değerleri var; toplam en az bu kadar." : Self.left(p)).font(.subheadline).foregroundStyle(Theme.muted)
                    }
                }
            } else if model.shownProgress?.item(.protein) != nil {
                Text("Protein kaydı yok.").foregroundStyle(Theme.muted)
            } else {
                Text("Protein hedefi yok.").foregroundStyle(Theme.muted)
                Button("Hedef koy", action: setGoals).buttonStyle(.bordered)
            }
            Button(action: addMeal) { Label("Öğün ekle", systemImage: "plus").frame(maxWidth: .infinity) }
                .buttonStyle(ThemePrimaryButtonStyle())
        }
    }
}


struct WeightChartCard: View {
    @Bindable var model: LifePilotScreenModel
    let measure: () -> Void

    var body: some View {
        LifeCard {
            HStack {
                LifeSectionTitle("Kilo grafiği", systemImage: "chart.xyaxis.line")
                Spacer()
                Button(action: measure) { Label("Ölçüm ekle", systemImage: "plus") }.buttonStyle(.bordered)
            }
            let series = model.weightSeries()
            if series.count >= 2 {
                WeightChart(points: series, label: "Kilo", unit: "kg", fat: model.fatSeries())
            } else {
                Text("Grafik için son 60 günde en az 2 kilo ölçümü gerekli.").foregroundStyle(Theme.muted)
            }
            if let trend = model.weightTrend {
                Text(LifePilotView.trendText(trend)).font(.subheadline).foregroundStyle(Theme.muted)
            }
        }
    }
}
