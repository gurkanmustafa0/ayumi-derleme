import Foundation
import SharedKernel





extension LifePilotState {
    public static let kcalTargetRange = 800...6000
    public static let carbsTargetRange = 10...1000
    public static let fatTargetRange = 10...400


    public struct NutritionTargets: Equatable, Sendable {
        public var kcal: Int?
        public var protein: Int?
        public var carbs: Int?
        public var fat: Int?

        public init(kcal: Int? = nil, protein: Int? = nil, carbs: Int? = nil, fat: Int? = nil) {
            self.kcal = kcal
            self.protein = protein
            self.carbs = carbs
            self.fat = fat
        }

        public var isEmpty: Bool { kcal == nil && protein == nil && carbs == nil && fat == nil }
    }



    public static let suggestedTargets = NutritionTargets(kcal: 1900, protein: 190, carbs: 150, fat: 60)

    public var nutritionTargets: NutritionTargets {
        NutritionTargets(kcal: kcalTarget, protein: proteinTarget, carbs: carbsTarget, fat: fatTarget)
    }

    static func checkTargets(_ t: NutritionTargets) -> Bool {
        func ok(_ v: Int?, _ r: ClosedRange<Int>) -> Bool { v.map(r.contains) ?? true }
        return ok(t.kcal, kcalTargetRange) && ok(t.protein, proteinTargetRange)
            && ok(t.carbs, carbsTargetRange) && ok(t.fat, fatTargetRange)
    }

    func validateNutritionTargets() throws {
        guard Self.checkTargets(nutritionTargets) else { throw LifePilotError.invalidRecord("nutritionTargets") }
    }


    public mutating func setNutritionTargets(_ t: NutritionTargets, operationID: OperationID) throws -> Bool {
        guard Self.checkTargets(t) else { throw LifePilotError.invalidInput("nutritionTargets") }
        return try once(operationID) { s in
            s.kcalTarget = t.kcal
            s.proteinTarget = t.protein
            s.carbsTarget = t.carbs
            s.fatTarget = t.fat
        }
    }


    public func nutritionProgress(on day: LocalDay) throws -> NutritionProgress {
        NutritionProgress(try nutrition(on: day), targets: nutritionTargets)
    }



    public static let maximumRecipes = 100
    public static let maximumRecipeNoteLength = 200

    public static let portionChoices: [Double] = [0.5, 1, 1.5, 2]
    public static let portionRange = 0.25...10.0
    public static let portionGramsRange = 1.0...2000.0



    public static func perPortion(_ whole: RecipeRecord, portions: Double) -> RecipeRecord? {
        guard portions.isFinite, portions >= 1, portions <= 100 else { return nil }
        var r = whole
        func part(_ v: Double?) -> Double? { v.map { ($0 / portions * 10).rounded() / 10 } }
        r.kilocalories = part(r.kilocalories); r.proteinGrams = part(r.proteinGrams); r.carbsGrams = part(r.carbsGrams); r.fatGrams = part(r.fatGrams)
        r.portionGrams = part(r.portionGrams)
        return r
    }



    public static func portions(of recipe: RecipeRecord, grams: Double) -> Double? {
        guard let one = recipe.portionGrams, one > 0, grams.isFinite, portionRange.contains(grams / one) else { return nil }
        return grams / one
    }


    public struct RecipeRecord: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID
        public var name: String
        public var kilocalories: Double?
        public var proteinGrams: Double?
        public var carbsGrams: Double?
        public var fatGrams: Double?
        public var note: String?

        public var portionGrams: Double?

        public init(id: UUID = UUID(), name: String, kilocalories: Double?, proteinGrams: Double?,
                    carbsGrams: Double?, fatGrams: Double?, note: String? = nil, portionGrams: Double? = nil) {
            self.portionGrams = portionGrams
            self.id = id
            self.name = name
            self.kilocalories = kilocalories
            self.proteinGrams = proteinGrams
            self.carbsGrams = carbsGrams
            self.fatGrams = fatGrams
            self.note = note
        }
    }


    static func recipeKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(with: Locale(identifier: "tr_TR"))
    }

    static func checkRecipe(_ r: RecipeRecord) throws {
        guard try cleanText(r.name, allowEmpty: false) == r.name else { throw LifePilotError.invalidInput("recipeName") }
        if let note = r.note {
            let t = note.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty, t == note, t.count <= maximumRecipeNoteLength else { throw LifePilotError.invalidInput("recipeNote") }
        }
        guard r.portionGrams.map({ $0.isFinite && portionGramsRange.contains($0) }) ?? true else { throw LifePilotError.invalidInput("recipeGrams") }

        do {
            _ = try MealLog(id: RecordID(r.id), day: try LocalDay(year: 2000, month: 1, day: 1),
                            proteinGrams: r.proteinGrams, kilocalories: r.kilocalories,
                            carbsGrams: r.carbsGrams, fatGrams: r.fatGrams)
        } catch { throw LifePilotError.invalidInput("recipeValues") }
    }


    public mutating func saveRecipe(_ recipe: RecipeRecord, operationID: OperationID) throws -> Bool {
        var r = recipe

        do { r.name = try Self.cleanText(recipe.name, allowEmpty: false) } catch LifePilotError.invalidInput("emptyText") {
            throw LifePilotError.invalidInput("recipeNameEmpty")
        } catch {
            throw LifePilotError.invalidInput("recipeName")
        }
        let note = recipe.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        r.note = note.isEmpty ? nil : note
        try Self.checkRecipe(r)
        let key = Self.recipeKey(r.name)
        guard !recipes.contains(where: { $0.id != r.id && Self.recipeKey($0.name) == key }) else {
            throw LifePilotError.invalidInput("recipeDuplicate")
        }
        let isNew = !recipes.contains { $0.id == r.id }
        guard !isNew || recipes.count < Self.maximumRecipes else { throw LifePilotError.invalidInput("tooManyRecipes") }
        return try once(operationID) { s in
            if let i = s.recipes.firstIndex(where: { $0.id == r.id }) { s.recipes[i] = r } else { s.recipes.append(r) }
        }
    }

    public mutating func removeRecipe(_ id: UUID, operationID: OperationID) throws -> Bool {
        guard recipes.contains(where: { $0.id == id }) else {
            if appliedOperations.contains(operationID.rawValue) { return false }
            throw LifePilotError.unknownRecord
        }
        return try once(operationID) { s in s.recipes.removeAll { $0.id == id } }
    }


    public var sortedRecipes: [RecipeRecord] {
        let tr = Locale(identifier: "tr_TR")
        return recipes.sorted { $0.name.compare($1.name, options: [.caseInsensitive], range: nil, locale: tr) == .orderedAscending }
    }


    public func frequentRecipes(on day: LocalDay) -> [RecipeRecord] {
        let from = (try? day.adding(days: -42))?.description ?? ""
        let titles = meals.filter { $0.day >= from && $0.day <= day.description }.map { Self.recipeKey($0.title) }
        let count = Dictionary(uniqueKeysWithValues: recipes.map { r in
            let key = Self.recipeKey(r.name)
            return (r.id, titles.filter { $0 == key || $0.hasPrefix(key + " ×") || ($0.hasPrefix(key + " ") && $0.hasSuffix(" g")) }.count)
        })
        return sortedRecipes.enumerated().sorted { a, b in
            let x = count[a.element.id] ?? 0, y = count[b.element.id] ?? 0
            return x != y ? x > y : a.offset < b.offset
        }.map(\.element)
    }


    public func recipe(named name: String) -> RecipeRecord? {
        let key = Self.recipeKey(name)
        return recipes.first { Self.recipeKey($0.name) == key }
    }


    public static func portionText(_ portions: Double) -> String {
        let rounded = (portions * 100).rounded() / 100
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        return String(format: "%g", rounded).replacingOccurrences(of: ".", with: ",")
    }



    public static func recipeMeal(_ recipe: RecipeRecord, portions: Double, day: LocalDay,
                                  grams: Double? = nil, id: UUID = UUID()) throws -> MealRecord {
        guard portions.isFinite, portionRange.contains(portions) else { throw LifePilotError.invalidInput("portions") }
        func scaled(_ v: Double?) -> Double? { v.map { ($0 * portions * 10).rounded() / 10 } }
        let suffix = grams.map { " " + number($0) + " g" } ?? (portions == 1 ? "" : " ×" + portionText(portions))
        let title = String(recipe.name.prefix(maximumTextLength - suffix.count)) + suffix
        let meal = MealRecord(id: id, day: day, title: title, proteinGrams: scaled(recipe.proteinGrams),
                              kilocalories: scaled(recipe.kilocalories), carbsGrams: scaled(recipe.carbsGrams),
                              fatGrams: scaled(recipe.fatGrams), isEstimate: false)
        _ = try mealLog(meal)
        return meal
    }


    public mutating func addMeal(fromRecipe recipeID: UUID, portions: Double, on day: LocalDay,
                                 mealID: UUID = UUID(), operationID: OperationID, loggedAt: Int? = nil) throws -> Bool {
        guard let recipe = recipes.first(where: { $0.id == recipeID }) else {
            if appliedOperations.contains(operationID.rawValue) { return false }
            throw LifePilotError.unknownRecord
        }
        return try saveMeal(try Self.recipeMeal(recipe, portions: portions, day: day, id: mealID), operationID: operationID, loggedAt: loggedAt)
    }


    public mutating func addMeal(fromRecipe recipeID: UUID, grams: Double, on day: LocalDay, mealID: UUID = UUID(), operationID: OperationID,
                                 loggedAt: Int? = nil) throws -> Bool {
        guard let recipe = recipes.first(where: { $0.id == recipeID }) else {
            if appliedOperations.contains(operationID.rawValue) { return false }
            throw LifePilotError.unknownRecord
        }
        guard let n = Self.portions(of: recipe, grams: grams) else { throw LifePilotError.invalidInput("recipeGrams") }
        return try saveMeal(try Self.recipeMeal(recipe, portions: n, day: day, grams: grams, id: mealID), operationID: operationID, loggedAt: loggedAt)
    }



    public var recipeLines: [String] {
        sortedRecipes.map { r in
            var parts: [String] = []
            if let v = r.kilocalories { parts.append(Self.number(v) + " kcal") }
            if let v = r.proteinGrams { parts.append("P " + Self.number(v) + " g") }
            if let v = r.carbsGrams { parts.append("K " + Self.number(v) + " g") }
            if let v = r.fatGrams { parts.append("Y " + Self.number(v) + " g") }
            if parts.isEmpty { parts.append("değer girilmemiş") }
            var line = r.name + ": 1 porsiyon " + (r.portionGrams.map { "(" + Self.number($0) + " g) " } ?? "") + parts.joined(separator: " · ")
            if let note = r.note { line += " · not: " + note }
            return line
        }
    }


    static func number(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        if r == r.rounded() { return String(Int(r)) }
        return String(format: "%.1f", r).replacingOccurrences(of: ".", with: ",")
    }
}


public struct MacroProgress: Equatable, Sendable {
    public enum Nutrient: String, CaseIterable, Sendable {
        case kcal, protein, carbs, fat


        public var short: String {
            switch self {
            case .kcal: return "kcal"
            case .protein: return "P"
            case .carbs: return "K"
            case .fat: return "Y"
            }
        }

        public var title: String {
            switch self {
            case .kcal: return "Kalori"
            case .protein: return "Protein"
            case .carbs: return "Karbonhidrat"
            case .fat: return "Yağ"
            }
        }

        public var unit: String { self == .kcal ? "kcal" : "g" }
    }

    public let nutrient: Nutrient

    public let eaten: Double
    public let target: Int

    public let mealsMissingValue: Int



    public var shownEaten: Double { eaten.rounded() }
    public var remaining: Double { max(0, Double(target) - shownEaten) }
    public var over: Double { max(0, shownEaten - Double(target)) }

    public var fraction: Double { target > 0 ? min(1, max(0, eaten / Double(target))) : 0 }
    public var reached: Bool { shownEaten >= Double(target) }
}



public struct NutritionProgress: Equatable, Sendable {
    public let items: [MacroProgress]

    init(items: [MacroProgress]) { self.items = items }

    public init(_ day: DailyNutrition, targets: LifePilotState.NutritionTargets) {
        let pairs: [(MacroProgress.Nutrient, NutrientDay, Int?)] = [
            (.kcal, day.kilocalories, targets.kcal), (.protein, day.protein, targets.protein),
            (.carbs, day.carbs, targets.carbs), (.fat, day.fat, targets.fat)
        ]
        items = pairs.compactMap { nutrient, value, target in
            guard let target else { return nil }
            return MacroProgress(nutrient: nutrient, eaten: value.recorded ?? 0, target: target,
                                 mealsMissingValue: value.mealsMissingValue)
        }
    }

    public func item(_ nutrient: MacroProgress.Nutrient) -> MacroProgress? {
        items.first { $0.nutrient == nutrient }
    }

    static func whole(_ v: Double) -> String { String(Int(v.rounded())) }



    public var summaryLine: String? {
        guard !items.isEmpty else { return nil }
        let parts = items.map { p -> String in
            p.nutrient == .kcal ? "\(Self.whole(p.eaten)) / \(p.target) kcal"
                : "\(p.nutrient.short) \(Self.whole(p.eaten))/\(p.target)"
        }
        return "Bugün: " + parts.joined(separator: " · ")
    }




    public var coachLines: [String] {
        guard let summary = summaryLine else { return [] }
        let partial = items.contains { $0.mealsMissingValue > 0 }
        return [summary + (partial ? " (bazı öğünlerde değer yok; en az bu kadar)" : "")]
            + (remainingLine.map { [$0] } ?? [])
    }





    public var remainingLine: String? {
        guard !items.isEmpty else { return nil }
        func part(_ p: MacroProgress, _ value: Double) -> String {
            (p.nutrient == .kcal ? "" : p.nutrient.short + " ") + Self.whole(value) + " " + p.nutrient.unit
        }
        let left = items.filter { $0.remaining > 0 }.map { part($0, $0.remaining) }
        let passed = items.filter { $0.over > 0 }.map { part($0, $0.over) }
        var lines: [String] = []
        if !left.isEmpty { lines.append("Kalan: " + left.joined(separator: " · ")) }
        if !passed.isEmpty { lines.append("Aşılan: " + passed.joined(separator: " · ")) }
        return lines.isEmpty ? "Hedefler tamam" : lines.joined(separator: ". ")
    }
}

extension LifePilotState {




    public func recipeMealLine(recipe name: String?, portions: Double?) -> String? {
        guard let name, let recipe = recipe(named: name),
              let day = try? LocalDay(year: 2000, month: 1, day: 1),
              let meal = try? Self.recipeMeal(recipe, portions: portions ?? 1, day: day) else { return nil }
        var parts: [String] = ["Tariften: " + recipe.name + " ×" + Self.portionText(portions ?? 1)]
        if let v = meal.kilocalories { parts.append(Self.number(v) + " kcal") }
        if let v = meal.proteinGrams { parts.append("P " + Self.number(v) + " g") }
        if let v = meal.carbsGrams { parts.append("K " + Self.number(v) + " g") }
        if let v = meal.fatGrams { parts.append("Y " + Self.number(v) + " g") }
        return parts.joined(separator: " · ")
    }




    public func proposedMeal(title: String, kcal: Double?, protein: Double?, carbs: Double? = nil,
                             fat: Double? = nil, recipe name: String? = nil, portions: Double? = nil,
                             day: LocalDay, id: UUID = UUID()) -> MealRecord {
        if let name, let recipe = recipe(named: name),
           let meal = try? Self.recipeMeal(recipe, portions: portions ?? 1, day: day, id: id) {
            return meal
        }
        let cleanTitle = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maximumTextLength))
        return MealRecord(id: id, day: day, title: cleanTitle, proteinGrams: protein, kilocalories: kcal,
                          carbsGrams: carbs, fatGrams: fat, isEstimate: true)
    }
}
