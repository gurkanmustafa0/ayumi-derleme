import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif







struct LifeSleepPage: View {
    @Bindable var model: LifePilotScreenModel

    var body: some View {
        let nights: [(day: LocalDay, night: LifePilotState.SleepRecord)] = model.recentNights
        List { Group {
            QuickSleepSection(model: model)
            Section("Son 7 gece") {
                if nights.isEmpty {
                    Text("Kayıt yok").foregroundStyle(Theme.muted)
                } else {
                    ForEach(nights, id: \.night.day) { item in
                        LabeledContent(LifeHistorySheet.title(item.day)) {
                            Text(Self.nightText(item.night)).monospacedDigit()
                        }
                    }
                }
            }
            Section {
                LabeledContent("Kaynak", value: "Yaşam kaydı")
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .navigationTitle("Uyku")
        .navigationBarTitleDisplayMode(.inline)
    }

    static func nightText(_ night: LifePilotState.SleepRecord) -> String {
        let span: String = LifePilotScreenModel.clock(night.bed) + "–" + LifePilotScreenModel.clock(night.wake)
        return span + " · " + QuickSleepSection.length(night.minutes)
    }
}




struct LifeHealthPage: View {
    @Bindable var model: LifePilotScreenModel
    @State private var link = HealthLink.shared
    @Environment(\.appSettings) private var appSettings

    @State private var selected: LocalDay?
    @State private var result: HealthLink.Preview?
    @State private var failed = false
    @State private var loading = false
    @State private var generation = UUID()
    @Environment(\.scenePhase) private var phase

    private var day: LocalDay? {
        guard let today = model.day else { return nil }
        return min(selected ?? today, today)
    }

    private func choose(_ value: LocalDay?) {
        selected = value == model.day ? nil : value
        result = nil
        failed = false
    }

    private func load() async {
        let token = UUID()
        generation = token
        let zone = model.timeZone
        failed = false
        loading = false
        guard let target = day, link.isConnected, phase == .active else { result = nil; return }
        loading = true
        defer { if generation == token { loading = false } }
        do {
            let snapshot = try await link.preview(on: target, zone: zone)
            guard !Task.isCancelled, generation == token, day == target, link.isConnected,
                  model.timeZone == zone else { return }
            result = snapshot
        } catch {
            if !Task.isCancelled && generation == token { failed = true; result = nil }
        }
    }

    @ViewBuilder private func controls(_ value: LocalDay, today: LocalDay) -> some View {
        let date = Binding<Date>(get: { (try? value.start(in: model.timeZone)) ?? model.dayDate },
                                 set: { choose(try? LocalDay(containing: $0, in: model.timeZone)) })
        HStack {
            Button { choose(try? value.adding(days: -1)) } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }.accessibilityLabel("Önceki gün")
            Spacer()
            DatePicker("Tarih", selection: date, in: ...model.dayDate, displayedComponents: .date)
                .labelsHidden().environment(\.timeZone, model.timeZone)
            Spacer()
            Button { choose(try? value.adding(days: 1)) } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }.disabled(value >= today).accessibilityLabel("Sonraki gün")
        }.buttonStyle(.borderless)
    }

    @ViewBuilder private func figures(_ data: HealthLink.Preview) -> some View {
        LabeledContent("Adım", value: data.steps.map { HealthLink.number($0) } ?? "—")
        LabeledContent("Aktif enerji", value: data.energy.map { HealthLink.number($0) + " kcal" } ?? "—")
        if let night = data.night {
            LabeledContent("Uyku", value: LifePilotScreenModel.clock(night.bed) + "–" + LifePilotScreenModel.clock(night.wake))
        }
        if let walk = data.walk { LabeledContent("Yürüyüş", value: "\(walk) dk") }
        if let weight = data.weight { LabeledContent("Kilo", value: LifeNumber.format(weight) + " kg") }
        if data.workout { LabeledContent("Antrenman", value: "Var") }
        let empty = data.steps == nil && data.energy == nil && data.night == nil && data.walk == nil &&
            data.weight == nil && !data.workout
        if data.partial { Text("Bazı veriler okunamadı.") }
        else if empty { Text("Bu gün için veri bulunamadı.") }
        if data.partial || empty {
            DisclosureGroup("Okuma izinleri") { Text(HealthLink.permissionHint).font(.footnote) }
        }
        LabeledContent("Son okuma", value: data.readAt.formatted(date: .abbreviated, time: .shortened))
    }

    var body: some View {
        List { Group {
            if let value = day, let today = model.day {
                Section { controls(value, today: today) }
            }
            Section {
                if !HealthLink.isBuiltIn || !link.isConnected {
                    Text(link.readStatus(on: model.day, now: model.now).summary)
                } else if let result, result.day == day {
                    figures(result)
                } else if failed {
                    Button("Okunamadı · Yeniden dene") { Task { await load() } }
                } else if loading { ProgressView() }
            }
            if appSettings != nil, HealthLink.isBuiltIn {
                Section {
                    Button { appSettings?.open(.data) } label: {
                        Label("Sağlık ayarları", systemImage: "heart.text.square")
                    }
                }
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .navigationTitle("Apple Sağlık")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if day != model.day { Button("Bugün") { choose(nil) } }
        }
        .task(id: "\(day?.description ?? "")-\(link.isConnected)-\(model.timeZone.identifier)-\(phase == .active)") { await load() }
        .refreshable { await load() }
    }

    static func explanation(_ status: HealthReadStatus) -> String {
        switch status {
        case .unavailable:
            return "Bu sürümde ya da bu cihazda Apple Sağlık yok. Uyku ve ölçümleri elle girebilirsin."
        case .notConnected:
            return "Sağlık okunmuyor. Bağlamak istersen Ayarlar › Veri ve yedek › Sağlık."
        case .notReadYet:
            return "Bağlı, ama bu cihazda henüz veri okunmadı. Uygulama açılınca okunur."
        case .otherDay:
            return "Son okunan veri önceki bir güne ait; bugünün verisi gelince burada görünür."
        case .readToday(let steps, _, let late):
            if steps == nil {
                return "Sağlık bugün adım vermedi. Genelde okuma izni kapalıdır. " + HealthLink.permissionHint
            }
            return late ? "Son okuma birkaç saat önce; uygulama yeniden açılınca güncellenir." : "Bugünün verisi okundu."
        }
    }
}


enum LifeBodyText {
    static func fat(_ fat: BodyReading.Fat) -> String {
        switch fat {
        case let .measured(percent, kg):
            return "Yağ %" + LifeNumber.format(percent) + " · " + LifeNumber.format(kg) + " kg"
        case .missing:
            return "Yağ oranı yok"
        }
    }


    static func row(_ reading: BodyReading?) -> String {
        guard let reading else { return "Ölçüm yok" }
        let weight: String = LifeNumber.format(reading.weight.value) + " kg"
        return weight + " · " + fat(reading.fat) + " · " + LifePilotView.when(reading.weight.takenAt)
    }


    static func olderFat(_ reading: BodyReading?) -> String? {
        guard let reading, reading.fat == .missing, let at = reading.olderFatAt else { return nil }
        return "Bu ölçümde yağ oranı yok. Son yağ oranı " + LifePilotView.when(at) + " tarihli ayrı bir ölçümde."
    }
}



struct LifeHistoryHub: View {
    @Bindable var model: LifePilotScreenModel

    let openSport: () -> Void
    let openMeasurements: () -> Void
    @State private var list: LifeHistorySheet.Kind?
    @State private var correction: LifeAmountDetail.Kind?

    var body: some View {
        List { Group {
            Section("Gün gün") {
                hubButton("Su · son 2 hafta", symbol: "drop") { list = .water }
                hubButton("Bateri · son 2 hafta", symbol: "music.quarternote.3") { list = .drums }
                hubButton("Beslenme · son 2 hafta", symbol: "fork.knife") { list = .nutrition }
                hubButton("Spor takvimi", symbol: "figure.strengthtraining.traditional", action: openSport)
                hubButton("Vücut ölçümleri", symbol: "scalemass", action: openMeasurements)
            }
            Section {
                hubButton("Bugünkü suyu düzelt", symbol: "pencil") { correction = .water }
                hubButton("Bugünkü bateriyi düzelt", symbol: "pencil") { correction = .drums }
            } header: {
                Text("Yanlış giriş")
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .navigationTitle("Geçmiş")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $list) { kind in LifeHistorySheet(model: model, kind: kind) }
        .sheet(item: $correction) { kind in LifeAmountDetail(model: model, kind: kind) }
    }

    private func hubButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .foregroundStyle(Theme.text)
    }
}
