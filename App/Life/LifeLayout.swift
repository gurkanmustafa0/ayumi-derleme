import SwiftUI
import Charts
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif







struct LifeLayoutSheet: View {
    @Binding var layout: LifeLayout


    @State private var editing: LifeCardKind?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List { Group {
                Section {
                    ForEach($layout.cards) { $card in
                        if card.kind.showsOnLife {
                        HStack {
                            Toggle(isOn: $card.visible) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Label(card.kind.title, systemImage: card.kind.icon)
                                    Text(LifeCardEditor.summary(card)).font(.caption).foregroundStyle(Theme.muted)
                                }
                            }
                            Button("Düzenle") { editing = card.kind }
                                .buttonStyle(.borderless)
                                .fixedSize()
                        }
                        .padding(.vertical, 4)
                        }
                    }
                    .onMove { from, to in layout.cards.move(fromOffsets: from, toOffset: to) }
                } footer: {
                    Text("Sürükleyerek sırala. Bir karta Yaşam ekranında uzun basarak da düzenleyebilirsin. Gizlediğin kartın kayıtları silinmez.")
                }
                Section {
                    Button("Varsayılana dön") { layout = .standard }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .environment(\.editMode, .constant(.active))
            .sheet(item: $editing) { kind in LifeCardEditorSheet(layout: $layout, kind: kind) }
            .navigationTitle("Yaşam ekranını düzenle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() }.fontWeight(.semibold) }
            }
        }
        .onChange(of: layout) { _, new in new.save() }
    }
}


struct LifeCardEditor: View {
    @Binding var layout: LifeLayout

    @State private var kind: LifeCardKind

    init(layout: Binding<LifeLayout>, kind: LifeCardKind) {
        _layout = layout
        _kind = State(initialValue: kind)
    }

    private var index: Int? { layout.cards.firstIndex { $0.kind == kind } }

    static func summary(_ card: LifeCardSetting) -> String {
        card.size == .large ? card.size.title : card.size.title + " · " + card.shape.title
    }

    var body: some View {
        Form { Group {
            if let index {
                Section {
                    Picker("Ne göstersin", selection: Binding(get: { kind }, set: { new in
                        layout.show(new, at: index)
                        kind = new
                    })) {
                        ForEach(LifeCardKind.allCases.filter(\.showsOnLife)) { Label($0.title, systemImage: $0.icon).tag($0) }
                    }
                    Picker("Boyut", selection: $layout.cards[index].size) {
                        ForEach(LifeCardSize.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Şekil", selection: $layout.cards[index].shape) {
                        ForEach(LifeCardShape.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .disabled(layout.cards[index].size == .large)
                    Toggle("Ekranda göster", isOn: $layout.cards[index].visible)
                } footer: {
                    Text(Self.footer(kind: kind, size: layout.cards[index].size))
                }
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .navigationTitle("Kartı düzenle")
        .navigationBarTitleDisplayMode(.inline)
    }

    static func footer(kind: LifeCardKind, size: LifeCardSize) -> String {
        if size == .large { return "Büyük kart kartın tamamını gösterir; şekil küçük ve orta kartlar için." }
        if kind == .weightChart { return "Kilo grafiği her şekilde küçük bir çizgi grafik ve son kiloyu gösterir; şekil bu kartı değiştirmez." }
        if !kind.hasProgress { return "Halka ve çubuk hedefi olan kartlarda (Su, Spor, Beslenme, Protein hedefi) dolar; bu kartta sayı gösterilir." }
        return "Sayı: değer büyük yazılır. Halka ve çubuk: hedefe ne kadar yaklaştığını gösterir."
    }
}


struct LifeCardEditorSheet: View {
    @Binding var layout: LifeLayout
    let kind: LifeCardKind
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            LifeCardEditor(layout: $layout, kind: kind)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() }.fontWeight(.semibold) }
                }
        }
        .presentationDetents([.medium, .large])
        .onChange(of: layout) { _, new in new.save() }
    }
}



struct LifeTile: View {
    @Bindable var model: LifePilotScreenModel
    let setting: LifeCardSetting
    let addMeal: () -> Void
    let measure: () -> Void

    private var kind: LifeCardKind { setting.kind }
    private var medium: Bool { setting.size == .medium }

    private var shape: LifeCardShape {
        guard kind.hasProgress, progress != nil else { return .number }
        return setting.shape
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(kind.title, systemImage: kind.icon).font(.subheadline.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.8)
            if medium {
                HStack(alignment: .center, spacing: 12) {
                    valueText
                    Spacer(minLength: 0)
                    graphic
                }
            } else {
                graphic
                valueText
            }
            Spacer(minLength: 0)
            action
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: medium ? 150 : 128, alignment: .topLeading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder private var valueText: some View {
        let big = shape == .number && kind != .weightChart
        Text(value).font(big ? Font.title3.weight(.bold) : Font.subheadline.weight(.semibold)).monospacedDigit()
            .lineLimit(2).minimumScaleFactor(0.7)
        if medium, let detail {
            Text(detail).font(.caption).foregroundStyle(Theme.muted).lineLimit(2)
        }
    }

    @ViewBuilder private var graphic: some View {
        if kind == .weightChart {
            MiniWeightChart(points: model.weightSeries(days: 30), height: medium ? 70 : 44)
                .frame(maxWidth: medium ? CGFloat(180) : CGFloat.infinity)
        } else if let p = progress {
            switch shape {
            case .ring: LifeRing(fraction: p, reached: p >= 1, size: medium ? 64 : 48)
            case .bar:
                ProgressView(value: p).tint(p >= 1 ? Theme.completed : Theme.accent)
                    .frame(maxWidth: medium ? CGFloat(160) : CGFloat.infinity)
            case .number: EmptyView()
            }
        }
    }


    private var progress: Double? {
        switch kind {
        case .water:
            let target = model.state?.waterTarget ?? LifePilotState.defaultWaterTarget
            guard model.shownWater > 0 else { return nil }
            return min(1, Double(model.shownWater) / Double(max(target, 1)))
        case .training:
            guard let w = model.shownWeek, w.target > 0 else { return nil }
            return min(1, Double(w.completed) / Double(w.target))
        case .nutrition:
            guard let p = model.shownProgress else { return nil }
            if model.shownNutrition?.kilocalories.recorded != nil, let x = p.item(.kcal) { return x.fraction }
            return model.shownNutrition?.protein.recorded != nil ? p.item(.protein)?.fraction : nil
        case .protein:
            return model.shownNutrition?.protein.recorded != nil ? model.shownProgress?.item(.protein)?.fraction : nil
        case .calendar, .drums, .body, .reminders, .weightChart:
            return nil
        }
    }

    private var value: String {
        switch kind {
        case .calendar:
            guard let e = model.upcomingEvents.first else { return "Yaklaşan yok" }
            return e.title
        case .training:
            guard let w = model.shownWeek else { return "—" }
            return "\(w.completed) / \(w.target) " + model.words("bu hafta", past: "o hafta")
        case .drums:
            let m = model.shownPractice(.drums)?.minutes ?? 0
            return m > 0 ? model.words("Bugün ", past: "") + "\(m) dk" : model.words("Bugün kayıt yok", past: "Kayıt yok")
        case .nutrition:
            if let kcal = model.shownProgress?.item(.kcal), model.shownNutrition?.kilocalories.recorded != nil {
                return (kcal.mealsMissingValue > 0 ? "En az " : "") + "\(LifeNumber.format(kcal.eaten, digits: 0)) / \(kcal.target) kcal"
            }
            return proteinValue
        case .protein:
            if let p = model.shownProgress?.item(.protein), model.shownNutrition?.protein.recorded != nil {
                return (p.mealsMissingValue > 0 ? "En az " : "") + "\(LifeNumber.format(p.eaten, digits: 0)) / \(p.target) g"
            }
            return proteinValue
        case .water:
            let target = model.state?.waterTarget ?? LifePilotState.defaultWaterTarget
            guard model.shownWater > 0 else { return model.words("Bugün kayıt yok", past: "Kayıt yok") }
            return LifePilotScreenModel.litres(model.shownWater) + " / " + LifePilotScreenModel.litres(target)
        case .body, .weightChart:
            guard let w = model.measurements(.weight).first else { return "Ölçüm yok" }
            return LifeNumber.format(w.value) + " kg"
        case .reminders:
            let due = model.openReminders.filter { model.isOverdue($0) || model.isDueSoon($0) }
            if let first = due.first { return due.count > 1 ? "\(first.title) +\(due.count - 1)" : first.title }
            return "Yaklaşan yok"
        }
    }

    private var proteinValue: String {
        guard let n = model.shownNutrition, n.protein.recorded != nil || n.protein.mealsMissingValue > 0 else {
            return model.words("Bugün öğün yok", past: "Öğün yok")
        }
        guard let got = n.protein.recorded else { return "Protein girilmemiş" }
        let prefix = n.protein.mealsMissingValue > 0 ? "en az " : ""
        if let goal = model.state?.proteinTarget { return "Protein \(prefix)\(LifeNumber.format(got, digits: 0))/\(goal) g" }
        return "Protein \(prefix)\(LifeNumber.format(got, digits: 0)) g"
    }


    private var detail: String? {
        switch kind {
        case .nutrition:
            return model.shownNutrition?.kilocalories.recorded == nil || model.shownNutrition?.protein.recorded == nil ? nil : model.shownProgress?.remainingLine
        case .protein:
            guard let p = model.shownProgress?.item(.protein) else { return "Hedef yok; Beslenme kartından koy." }
            return model.shownNutrition?.protein.recorded == nil ? "Kayıt yok" : (p.mealsMissingValue > 0 ? "Eksik değerler var" : ProteinGoalCard.left(p))
        case .water:
            let target = model.state?.waterTarget ?? LifePilotState.defaultWaterTarget
            guard model.shownWater > 0 else { return "Kayıt yok" }
            let left = target - model.shownWater
            return left > 0 ? "Kalan " + LifePilotScreenModel.litres(left) : "Hedef tamam"
        case .weightChart, .body:
            guard let w = model.measurements(.weight).first else { return nil }
            return LifePilotView.when(w.takenAt)
        case .training, .drums, .calendar, .reminders:
            return nil
        }
    }

    @ViewBuilder private var action: some View {
        switch kind {
        case .water:
            Button { _ = model.changeWater(by: 500, on: model.screenDay) } label: { Text("+500 ml").frame(maxWidth: .infinity) }
                .buttonStyle(ThemePrimaryButtonStyle()).tint(Theme.accent)
        case .drums:
            Button { model.addPractice(15, .drums, on: model.screenDay) } label: { Text("+15 dk").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered)
        case .training:
            if model.shownWorkout != nil {
                Label(model.words("Bugün yapıldı", past: "Yapıldı"), systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(Theme.completed)
            } else {
                Button { _ = model.markWorkoutDone(on: model.screenDay) } label: { Text(model.words("Bugün yaptım", past: "Yaptım")).frame(maxWidth: .infinity) }
                    .buttonStyle(ThemePrimaryButtonStyle())
            }
        case .nutrition, .protein:
            Button(action: addMeal) { Text("Öğün ekle").frame(maxWidth: .infinity) }.buttonStyle(.bordered)
        case .body, .weightChart:
            Button(action: measure) { Text("Ölçüm ekle").frame(maxWidth: .infinity) }.buttonStyle(.bordered)
        case .calendar:
            if let e = model.upcomingEvents.first {
                Text(RemindersCard.dueText(e.day)).font(.caption).foregroundStyle(Theme.muted)
            }
        case .reminders:
            Text("\(model.openReminders.count) açık").font(.caption).foregroundStyle(Theme.muted)
        }
    }
}


struct LifeRing: View {
    let fraction: Double
    var reached = false
    var size: CGFloat = 48

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.2), lineWidth: size / 8)
            Circle().trim(from: 0, to: max(0, min(1, fraction)))
                .stroke(reached ? Theme.completed : Theme.accent, style: StrokeStyle(lineWidth: size / 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("%\(Int((max(0, min(1, fraction)) * 100).rounded()))")
                .font(.system(size: size / 4, weight: .semibold)).monospacedDigit()
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Yüzde \(Int((max(0, min(1, fraction)) * 100).rounded()))")
    }
}


struct MiniWeightChart: View {
    let points: [(date: Date, value: Double)]
    var height: CGFloat = 44

    private struct Point: Identifiable {
        let id: Int
        let date: Date
        let value: Double
    }

    var body: some View {
        if points.count >= 2 {
            let items = points.enumerated().map { Point(id: $0.offset, date: $0.element.date, value: $0.element.value) }
            let low = (items.map(\.value).min() ?? 0) - 0.5
            let high = (items.map(\.value).max() ?? 0) + 0.5
            Chart(items) { p in
                LineMark(x: .value("Tarih", p.date), y: .value("Kilo", p.value))
                    .interpolationMethod(.catmullRom)
            }
            .chartYScale(domain: low...high)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: height)
            .accessibilityLabel("Kilo grafiği, son 30 gün")
        } else {
            Text("Grafik için en az 2 ölçüm").font(.caption).foregroundStyle(Theme.muted)
                .frame(height: height)
        }
    }
}
