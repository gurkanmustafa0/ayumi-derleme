import SwiftUI
#if canImport(LifeDomain)
import LifeDomain
#endif


enum FatInput: Equatable {

    case empty

    case invalid
    case value(Double)


    static func read(_ text: String, unit: LifePilotState.FatUnit, weightKg: Double) -> FatInput {
        guard case .some(let parsed) = LifeNumber.parse(text) else { return .invalid }
        guard let raw = parsed else { return .empty }
        let v = (raw * 10).rounded() / 10
        guard (try? LifePilotState.checkFat(v, unit: unit, weightKg: weightKg, metric: .weight)) != nil else {
            return .invalid
        }
        return .value(v)
    }

    var value: Double? {
        if case .value(let v) = self { return v }
        return nil
    }


    static func other(_ value: Double, unit: LifePilotState.FatUnit, weightKg: Double) -> String {
        switch unit {
        case .percent: return "= " + LifeNumber.format(weightKg * value / 100) + " kg"
        case .kg: return "= %" + LifeNumber.format(value / weightKg * 100)
        }
    }

    static func rangeHint(_ unit: LifePilotState.FatUnit, weightKg: Double) -> String {
        switch unit {
        case .percent: return "Yağ oranı %3 ile %60 arasında olmalı."
        case .kg: return "Yağ kilosu 0'dan büyük, kilondan (\(LifeNumber.format(weightKg)) kg) az olmalı."
        }
    }
}



struct FatEntry: View {
    @Binding var text: String
    @Binding var unit: LifePilotState.FatUnit
    let weightKg: Double
    @State private var open = false

    var body: some View {
        if open || !text.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Yağ")
                    Picker("Birim", selection: $unit) {
                        Text("%").tag(LifePilotState.FatUnit.percent)
                        Text("kg").tag(LifePilotState.FatUnit.kg)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 120)
                    TextField(unit == .percent ? "Örn. 18" : "Örn. 13,5", text: $text)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                line
            }
        } else {
            Button { open = true } label: {
                Label("Yağ oranı ekle (isteğe bağlı)", systemImage: "plus.circle")
            }
        }
    }

    @ViewBuilder private var line: some View {
        switch FatInput.read(text, unit: unit, weightKg: weightKg) {
        case .empty:
            Text("Boş bırakırsan yalnız kilo kaydedilir.").font(.footnote).foregroundStyle(Theme.muted)
        case .invalid:
            Text(FatInput.rangeHint(unit, weightKg: weightKg)).font(.footnote).foregroundStyle(Theme.warning)
        case .value(let v):
            Text(FatInput.other(v, unit: unit, weightKg: weightKg)).font(.footnote).monospacedDigit()
                .foregroundStyle(Theme.muted)
        }
    }
}
