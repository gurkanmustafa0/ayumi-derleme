import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif



struct CoachSettingsView: View {
    @Bindable var model: TodayScreenModel
    @Environment(\.dismiss) private var dismiss

    @State private var draft: CoachPilotState.Settings = .pilotDefault

    @State private var todayFixed: [CoachPilotState.BlockRecord] = []
    @State private var newTitle = ""
    @State private var newStart = 8 * 60
    @State private var newEnd = 12 * 60

    @State private var repeatKind = 0
    @State private var weekdays: Set<Int> = []
    private static let dayNames = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]

    var body: some View {
        NavigationStack {
            Form { Group {
                Section("Uyanık saatler") {
                    MinutePicker(title: "Başlangıç", minute: $draft.windowStart)
                    MinutePicker(title: "Bitiş", minute: $draft.windowEnd, range: 0...(25 * 60))
                }

                Section {
                    ForEach(draft.everyDay, id: \.id) { block in blockRow(block, suffix: Self.repeatText(block)) }
                        .onDelete { draft.everyDay.remove(atOffsets: $0) }
                    ForEach(todayFixed, id: \.id) { block in blockRow(block, suffix: "yalnız bugün") }
                        .onDelete { todayFixed.remove(atOffsets: $0) }
                } header: {
                    Text("Sabit zamanlar")
                } footer: {
                    Text("Okul, staj, iş gibi zamanlara iş planlanmaz. Değişiklikler “Kaydet” ile birlikte kaydedilir.")
                }

                timeRulesSection

                #if canImport(EventKit)
                CalendarSettingsSection()
                #endif

                Section("Sabit zaman ekle") {
                    HStack {
                        TextField("Ad (örn. Bateri dersi)", text: $newTitle)
                        Menu {
                            ForEach(["Okul", "Staj", "İş", "Kurs", "Spor", "Bateri", "Uyku"], id: \.self) { t in
                                Button(t) { newTitle = t }
                            }
                        } label: { Image(systemName: "chevron.up.chevron.down").frame(width: 44, height: 44) }
                        .accessibilityLabel("Hazır adlardan seç")
                    }
                    MinutePicker(title: "Başlangıç", minute: $newStart)
                    MinutePicker(title: "Bitiş", minute: $newEnd)

                    Picker(selection: $repeatKind) {
                        Text("Yalnız bugün").tag(0)
                        Text("Her gün").tag(1)
                        Text("Haftanın günleri").tag(2)
                    } label: { Label("Tekrar", systemImage: "repeat") }
                    .pickerStyle(.menu)
                    if repeatKind == 2 {
                        HStack(spacing: 4) {
                            ForEach(1...7, id: \.self) { d in
                                let on = weekdays.contains(d)
                                Button { if on { weekdays.remove(d) } else { weekdays.insert(d) } } label: {
                                    Text(Self.dayNames[d - 1]).font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity, minHeight: 36)
                                        .background(on ? Theme.accent : Color.secondary.opacity(0.12),
                                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .foregroundStyle(on ? Theme.onAccent : Color.primary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Self.dayNames[d - 1])
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                    }
                    Button("Ekle") { addBlock() }
                        .disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty || newEnd <= newStart
                                  || (repeatKind == 2 && weekdays.isEmpty))
                }

                if let message = model.message {
                    Section { Text(message).foregroundStyle(Theme.muted) }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Plan ayarları")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        model.saveSettings(draft, todayFixed: todayFixed)
                        if model.message == nil { dismiss() }
                    }
                }
            }
            .onAppear {
                if let s = model.state?.settings { draft = s }
                todayFixed = model.fixedBlocks
            }
        }
    }


    private var timeRulesSection: some View {
        Section {
            Toggle("Saat tercihlerini kullan", isOn: rulesOn)
            if draft.timeRules?.enabled == true {
                DurationField(title: "Uyandıktan sonra boşluk", minutes: rule(\.wakeBufferMinutes), range: 0...120, step: 15)
                MinutePicker(title: "Spor (sabah) en geç", minute: rule(\.morningEnd), range: 60...(24 * 60))
                MinutePicker(title: "Bateri başlangıç", minute: rule(\.drumsStart))
                MinutePicker(title: "Bateri bitiş", minute: rule(\.drumsEnd))
                MinutePicker(title: "Akşam yemeği", minute: rule(\.dinnerStart), range: 0...(23 * 60))
                DurationField(title: "Yemek süresi", minutes: rule(\.dinnerMinutes), range: 15...180, step: 15)
            }
        } header: {
            Text("Saat tercihleri")
        } footer: {
            Text("Spor sabah, bateri bu saatler arasında, akşam yemeği saati boş kalır. Sığmazsa iş en yakın boş saate konur; sabit saatlere ve kilitli işlere dokunulmaz. TUS en geç 00:30'da biter. Yeni planlarda geçerli.")
        }
    }

    private var rulesOn: Binding<Bool> {
        Binding(get: { draft.timeRules?.enabled ?? false },
                set: { var r = draft.timeRules ?? .ownerDefault; r.enabled = $0; draft.timeRules = r })
    }

    private func rule(_ key: WritableKeyPath<TimeRules, Int>) -> Binding<Int> {
        Binding(get: { (draft.timeRules ?? .ownerDefault)[keyPath: key] },
                set: { var r = draft.timeRules ?? .ownerDefault; r[keyPath: key] = $0; draft.timeRules = r })
    }

    private func blockRow(_ block: CoachPilotState.BlockRecord, suffix: String = "her gün") -> some View {
        LabeledContent(block.title, value: "\(TodayText.clock(block.start))–\(TodayText.clock(block.end)) · \(suffix)")
    }

    static func repeatText(_ block: CoachPilotState.BlockRecord) -> String {
        let ezan = block.prayer == CoachPilotState.BlockRecord.dhuhr ? " · öğle ezanına göre" : ""
        guard let days = block.weekdays else { return "her gün" + ezan }
        return "her " + days.map { dayNames[$0 - 1] }.joined(separator: ", ") + ezan
    }

    private func addBlock() {
        let title = newTitle.trimmingCharacters(in: .whitespaces)
        if repeatKind == 1 {
            draft.everyDay.append(.init(id: UUID(), title: title, kind: .fixedObligation, start: newStart, end: newEnd))
        } else if repeatKind == 2 {
            draft.everyDay.append(.init(id: UUID(), title: title, kind: .fixedObligation, start: newStart, end: newEnd,
                                        weekdays: weekdays.sorted()))
        } else {
            todayFixed.append(.init(id: UUID(), title: title, kind: .fixedObligation, start: newStart, end: newEnd))
        }
        newTitle = ""
    }
}




struct MinutePicker: View {
    let title: String
    @Binding var minute: Int

    var range: ClosedRange<Int> = 0...(24 * 60)
    var startsOpen = false

    var body: some View {


        WheelRow(title: title, value: String(format: "%02d:%02d", (minute / 60) % 24, minute % 60),
                 startsOpen: startsOpen) {
            Picker("Saat", selection: Binding(get: { minute / 60 }, set: { set($0 * 60 + minute % 60) })) {
                ForEach((range.lowerBound / 60)...(range.upperBound / 60), id: \.self) { h in
                    Text(String(format: "%02d", h % 24)).tag(h)
                }
            }
            Picker("Dakika", selection: Binding(get: { (minute % 60) / 5 * 5 }, set: { set((minute / 60) * 60 + $0) })) {
                ForEach(Array(stride(from: 0, to: 60, by: 5)), id: \.self) { m in Text(String(format: "%02d", m)).tag(m) }
            }
        }
    }

    private func set(_ value: Int) { minute = min(max(value, range.lowerBound), range.upperBound) }
}



struct DurationField: View {
    let title: String
    @Binding var minutes: Int
    var range: ClosedRange<Int> = 5...360
    var step = 5
    var startsOpen = false

    var body: some View {
        WheelRow(title: title, value: TodayText.duration(minutes), startsOpen: startsOpen) {
            Picker("Saat", selection: Binding(get: { minutes / 60 }, set: { set($0 * 60 + minutes % 60) })) {
                ForEach((range.lowerBound / 60)...(range.upperBound / 60), id: \.self) { h in Text("\(h) sa").tag(h) }
            }
            Picker("Dakika", selection: Binding(get: { (minutes % 60) / step * step }, set: { set((minutes / 60) * 60 + $0) })) {
                ForEach(Array(stride(from: 0, to: 60, by: step)), id: \.self) { m in Text("\(m) dk").tag(m) }
            }
        }
    }

    private func set(_ value: Int) { minutes = min(max(value, range.lowerBound), range.upperBound) }
}



struct WheelRow<Wheels: View>: View {
    let title: String
    let value: String
    @ViewBuilder let wheels: Wheels
    @State private var open: Bool

    init(title: String, value: String, startsOpen: Bool = false, @ViewBuilder wheels: () -> Wheels) {
        self.title = title; self.value = value; self.wheels = wheels()
        _open = State(initialValue: startsOpen)
    }

    var body: some View {
        VStack(spacing: 0) {
            Button { withAnimation(.snappy) { open.toggle() } } label: {
                HStack {
                    Text(title).foregroundStyle(Theme.text)
                    Spacer(minLength: 8)
                    Text(value).monospacedDigit()
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Theme.separator.opacity(open ? 0.6 : 0.35), in: Capsule())
                        .foregroundStyle(open ? Theme.accent : Theme.text)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(value)
            if open {
                HStack(spacing: 0) { wheels }
                    .pickerStyle(.wheel)
                    .labelsHidden()
                    .frame(height: 140)
                    .clipped()
                    .transition(.opacity)
            }
        }
    }
}
