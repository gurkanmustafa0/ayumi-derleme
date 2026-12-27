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
            } footer: {
                Text(Self.sourceNote)
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .navigationTitle("Uyku")
        .navigationBarTitleDisplayMode(.inline)
    }

    static let sourceNote = "Uyku elle ya da Apple Sağlık bağlıysa oradan, yalnız boş gecelere eklenir; girdiğin değer değişmez. Uyku evreleri okunmaz. Kayıt olmayan gece boş kalır, 0 sayılmaz."

    static func nightText(_ night: LifePilotState.SleepRecord) -> String {
        let span: String = LifePilotScreenModel.clock(night.bed) + "–" + LifePilotScreenModel.clock(night.wake)
        return span + " · " + QuickSleepSection.length(night.minutes)
    }
}




struct LifeHealthPage: View {
    @Bindable var model: LifePilotScreenModel
    @State private var link = HealthLink.shared
    @Environment(\.appSettings) private var appSettings

    var body: some View {
        let status: HealthReadStatus = link.readStatus(on: model.day, now: model.now)
        List { Group {
            Section("Bugün") {
                LabeledContent("Durum", value: status.summary)
                if case .readToday = status, let kcal = link.figures?.activeKcal {
                    LabeledContent("Aktif enerji", value: HealthLink.number(kcal) + " kcal")
                }
                if let readAt = link.figures?.readAt {
                    LabeledContent("Son okuma", value: readAt.formatted(date: .abbreviated, time: .shortened))
                }
                LabeledContent("Kaynak", value: "Apple Sağlık · yalnız okunur")
            }
            Section {
                Text(Self.explanation(status)).font(.subheadline).foregroundStyle(Theme.muted)
                if let note = link.status {
                    Text(note).font(.footnote).foregroundStyle(Theme.muted)
                }
                if appSettings != nil, status != .unavailable {
                    Button { appSettings?.open(.data) } label: {
                        Label("Sağlık ayarları", systemImage: "heart.text.square")
                    }
                    .frame(minHeight: 44)
                }
            } footer: {
                Text("Sağlık'a hiçbir şey yazılmaz. Adım ve aktif enerji yalnız gösterilir, kaydedilmez. Uyku, kilo ve antrenman Yaşam kaydı olur; eşitleme ya da Claude bağlantısı açıksa onların kurallarıyla paylaşılır.")
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .navigationTitle("Apple Sağlık")
        .navigationBarTitleDisplayMode(.inline)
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
            } footer: {
                Text("Son dokunuşu birkaç saniye içinde “Geri al” ile de alabilirsin. Düzeltme yalnız bugünkü kaydı değiştirir.")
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
