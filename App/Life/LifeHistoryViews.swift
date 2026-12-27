import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif



struct LifeHistorySheet: View {
    enum Kind: Hashable, Identifiable {
        case nutrition, water, drums
        var id: Self { self }
    }

    @Bindable var model: LifePilotScreenModel
    let kind: Kind
    @Environment(\.dismiss) private var dismiss

    private static let names = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]

    var body: some View {
        NavigationStack {
            List { Group {
                let days = model.historyDays
                Section("Bu hafta toplam") { weekSummary(days) }
                ForEach(days, id: \.description) { day in
                    Section { dayContent(day) } header: { Text(Self.title(day)) }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle(Self.screenTitle(kind))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Kapat") { dismiss() } } }
        }
    }

    static func screenTitle(_ kind: Kind) -> String {
        switch kind {
        case .nutrition: return "Beslenme: son 2 hafta"
        case .water: return "Su: son 2 hafta"
        case .drums: return "Bateri: son 2 hafta"
        }
    }

    static func title(_ day: LocalDay) -> String {
        let name: String = names[day.isoWeekday - 1]
        return name + " " + String(format: "%02d.%02d", day.day, day.month)
    }

    private func thisWeekDays(_ days: [LocalDay]) -> [LocalDay] {
        guard let today = days.first else { return [] }
        let start: LocalDay = today.startOfISOWeek
        return days.filter { $0 >= start }
    }

    @ViewBuilder private func weekSummary(_ days: [LocalDay]) -> some View {
        switch kind {
        case .water: waterSummary(thisWeekDays(days))
        case .nutrition: nutritionSummary(thisWeekDays(days))
        case .drums: drumsSummary(thisWeekDays(days))
        }
    }



    @ViewBuilder private func waterSummary(_ week: [LocalDay]) -> some View {
        let target: Int = model.state?.waterTarget ?? LifePilotState.defaultWaterTarget
        let amounts: [Int] = week.map { model.water(on: $0) }.filter { $0 > 0 }
        let total: Int = amounts.reduce(0, +)
        let reached: Int = amounts.filter { $0 >= target }.count
        LabeledContent("Kaydedilen toplam", value: LifePilotScreenModel.litres(total))
        LabeledContent("Kayıt olan gün", value: "\(amounts.count) / \(week.count)")
        if !amounts.isEmpty {
            LabeledContent("Kayıtlı günlerin ortalaması", value: LifePilotScreenModel.litres(total / amounts.count))
        }
        LabeledContent("Hedefe ulaşılan gün", value: "\(reached) / \(week.count)")
    }



    @ViewBuilder private func nutritionSummary(_ week: [LocalDay]) -> some View {
        let list: [DailyNutrition] = week.compactMap { model.nutrition(on: $0) }
        let kcal: [Double] = list.compactMap { $0.kilocalories.recorded }
        let protein: [Double] = list.compactMap { $0.protein.recorded }
        let partial: Bool = list.contains { $0.kilocalories.mealsMissingValue > 0 || $0.protein.mealsMissingValue > 0 }
        let mealDays: Int = week.filter { !model.meals(on: $0).isEmpty }.count
        let kcalSum: Double = kcal.reduce(0, +)
        let proteinSum: Double = protein.reduce(0, +)
        let kcalText: String = kcal.isEmpty ? "—" : LifeNumber.format(kcalSum, digits: 0) + " kcal"
        let proteinText: String = protein.isEmpty ? "—" : LifeNumber.format(proteinSum, digits: 0) + " g"
        LabeledContent("Kaydedilen kalori", value: kcalText)
        LabeledContent("Kaydedilen protein", value: proteinText)

        let carbs: [Double] = list.compactMap { $0.carbs.recorded }
        let fat: [Double] = list.compactMap { $0.fat.recorded }
        if !carbs.isEmpty {
            LabeledContent("Kaydedilen karbonhidrat", value: LifeNumber.format(carbs.reduce(0, +), digits: 0) + " g")
        }
        if !fat.isEmpty {
            LabeledContent("Kaydedilen yağ", value: LifeNumber.format(fat.reduce(0, +), digits: 0) + " g")
        }
        LabeledContent("Öğün girilen gün", value: "\(mealDays) / \(week.count)")
        if !kcal.isEmpty {
            let average: String = LifeNumber.format(kcalSum / Double(kcal.count), digits: 0) + " kcal"
            LabeledContent("Kalori girilen \(kcal.count) günün ortalaması", value: average)
        }
        if partial {
            Text("Bazı öğünlerde kalori ya da protein girilmemiş; o günler \"en az\" diye gösterilir.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
    }

    @ViewBuilder private func dayContent(_ day: LocalDay) -> some View {
        switch kind {
        case .water: waterDay(day)
        case .nutrition: nutritionDay(day)
        case .drums: drumsDay(day)
        }
    }

    @ViewBuilder private func waterDay(_ day: LocalDay) -> some View {
        let ml: Int = model.water(on: day)
        let target: Int = model.state?.waterTarget ?? LifePilotState.defaultWaterTarget
        let reached: Bool = ml >= target
        let fraction: Double = min(Double(ml) / Double(max(target, 1)), 1)
        if ml == 0 {
            Text("Kayıt yok").foregroundStyle(Theme.muted)
        } else {
            HStack {
                Text(LifePilotScreenModel.litres(ml)).font(.headline).monospacedDigit()
                Spacer()
                if reached { Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.completed) }
            }
            ProgressView(value: fraction).tint(reached ? Theme.completed : Theme.accent)
        }
    }



    @ViewBuilder private func drumsSummary(_ week: [LocalDay]) -> some View {
        let records: [LifePilotState.PracticeRecord] = week.compactMap { model.state?.practice(.drums, on: $0) }
        let minutes: Int = records.reduce(0) { $0 + $1.minutes }
        LabeledContent("Kaydedilen süre", value: "\(minutes) dk")
        LabeledContent("Kayıt olan gün", value: "\(records.count) / \(week.count)")
    }

    @ViewBuilder private func drumsDay(_ day: LocalDay) -> some View {
        if let record = model.state?.practice(.drums, on: day) {
            Text(record.minutes > 0 ? "\(record.minutes) dk" : "Yapıldı, süre yok")
                .font(.headline).monospacedDigit()
        } else {
            Text("Kayıt yok").foregroundStyle(Theme.muted)
        }
    }

    @ViewBuilder private func nutritionDay(_ day: LocalDay) -> some View {
        let meals = model.meals(on: day)
        if meals.isEmpty {
            Text("Öğün yok").foregroundStyle(Theme.muted)
        } else {
            if let n = model.nutrition(on: day) {
                Text(Self.dayTotal(n)).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            ForEach(meals, id: \.id) { meal in
                VStack(alignment: .leading, spacing: 2) {
                    Text(meal.title)
                    Text(Self.mealDetail(meal)).font(.caption).foregroundStyle(Theme.muted)
                }
            }
        }
    }


    static func dayTotal(_ n: DailyNutrition) -> String {
        var text = nutrientText(n.kilocalories, unit: "kcal") + " · " + nutrientText(n.protein, unit: "g protein")
        if n.carbs.recorded != nil { text += " · K " + nutrientText(n.carbs, unit: "g") }
        if n.fat.recorded != nil { text += " · Y " + nutrientText(n.fat, unit: "g") }
        return text
    }


    static func nutrientText(_ n: NutrientDay, unit: String) -> String {
        guard let value = n.recorded else { return "— " + unit }
        let text = LifeNumber.format(value, digits: 0) + " " + unit
        return n.mealsMissingValue > 0 ? "en az " + text : text
    }

    static func mealDetail(_ meal: LifePilotState.MealRecord) -> String {
        var kcal = "kcal bilinmiyor"
        if let value = meal.kilocalories { kcal = LifeNumber.format(value, digits: 0) + " kcal" }
        var protein = "protein bilinmiyor"
        if let value = meal.proteinGrams { protein = LifeNumber.format(value, digits: 0) + " g protein" }
        var text = kcal + " · " + protein
        if let value = meal.carbsGrams { text += " · K " + LifeNumber.format(value, digits: 0) + " g" }
        if let value = meal.fatGrams { text += " · Y " + LifeNumber.format(value, digits: 0) + " g" }
        if meal.isEstimate { text += " · tahmini" }
        return text
    }
}
