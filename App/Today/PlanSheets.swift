import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif



struct PlanPreviewView: View {
    @Bindable var model: TodayScreenModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage(NotificationSwitch.key) private var notificationsOn = false
    private struct ChangeRow { let id: String; let icon: String; let title: String; let count: Int; let minutes: Int; let outcome: String }


    private func headline(_ p: TodayScreenModel.ShownPreview) -> String {

        let m = model.nowMinute % 1440
        let clock = String(format: "%02d:%02d", m / 60, m % 60)
        if nothingToAccept(p) { return "Saat \(clock). Bugün için zaman kalmadı." }
        if p.plan.items.isEmpty && !p.plan.overflow.isEmpty { return "Saat \(clock) — bugün için zaman kalmadı. Kabul edersen:" }
        return "Saat \(clock) — günün kalanı şöyle olur. Kabul edersen:"
    }






    private func nothingToAccept(_ p: TodayScreenModel.ShownPreview) -> Bool {
        DayPlanOffer.isEmpty(placed: p.plan.items.count, replacesAcceptedPlan: p.diff != nil)
    }



    private func changeRows(_ p: TodayScreenModel.ShownPreview) -> [ChangeRow] {
        var groups: [(key: String, icon: String, outcome: String, ids: [RecordID])] = []
        func add(_ ids: [RecordID], _ icon: String, _ outcome: String) {
            for id in ids {
                let key = model.dashboardTitle(id) + "|" + outcome
                if let i = groups.firstIndex(where: { $0.key == key }) { groups[i].ids.append(id) }
                else { groups.append((key, icon, outcome, [id])) }
            }
        }
        let overflowIDs = p.plan.overflow.map(\.taskID)
        let placed = Set(p.plan.items.map(\.taskID))

        let done = Set((model.state?.record(for: p.day).completed ?? []).map(\.taskID))
        if let d = p.diff {
            let back = d.leftOverflow.filter { placed.contains($0) }
            add(d.added.filter { !back.contains($0) }, "plus.circle", "plana giriyor")
            add(back, "arrow.uturn.backward", "plana dönüyor")
            add(d.moved, "clock.arrow.circlepath", "başka saate geçiyor")
            add(d.removed.filter { !overflowIDs.contains($0) && !done.contains($0.rawValue) },
                "xmark.circle", "plandan çıkıyor")
        } else {

            add(p.plan.items.map(\.taskID), "plus.circle", "plana giriyor")
        }
        add(overflowIDs, "tray", "bugüne sığmıyor")
        return groups.map { g in
            ChangeRow(id: g.key, icon: g.icon, title: model.dashboardTitle(g.ids[0]), count: g.ids.count,
                      minutes: model.overflowGroups(g.ids).first?.minutes ?? 0, outcome: g.outcome)
        }
    }



    @State private var shown: TodayScreenModel.ShownPreview?

    var body: some View {
        NavigationStack {
            Group {
                if let preview = shown {



                    let rows = changeRows(preview)
                    List { Group {
                        if let message = model.message {
                            Section { Text(message).foregroundStyle(Theme.warning) }
                        }
                        Section {
                            Text(headline(preview)).font(.headline)
                            if rows.isEmpty {
                                Text(preview.diff == nil ? "Yerleştirilecek iş yok."
                                     : preview.diff?.identical == false ? "Küçük düzenlemeler var; işler aynı kalıyor."
                                     : "Kabul edilen planla aynı.")
                                    .foregroundStyle(Theme.muted)
                            }
                            ForEach(rows, id: \.id) { r in
                                HStack(spacing: 12) {
                                    Image(systemName: r.icon).foregroundStyle(Theme.muted).frame(width: 22)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(r.count > 1 ? "\(r.title) ×\(r.count)" : r.title)
                                        Text(r.outcome).font(.caption).foregroundStyle(Theme.muted)
                                    }
                                    Spacer()
                                    if r.minutes > 0 {
                                        Text(TodayText.duration(r.minutes)).foregroundStyle(Theme.muted)
                                    }
                                }
                            }
                        } footer: {
                            if !preview.plan.overflow.isEmpty {
                                Text("Sığmayanlar silinmez, ertesi güne de geçmez.")
                            }
                        }
                        if !preview.plan.items.isEmpty {
                            Section("Saatler") {
                                ForEach(preview.plan.items, id: \.taskID) { item in
                                    HStack(spacing: 14) {
                                        Text(TodayText.planned(item, in: preview.input)).font(.body.monospacedDigit().weight(.semibold))
                                        Text(model.dashboardTitle(item.taskID))
                                        Spacer()
                                        if item.origin == .locked { Image(systemName: "lock.fill").foregroundStyle(Theme.muted) }
                                    }
                                }
                            }
                        }
                        if !preview.plan.conflicts.isEmpty {
                            Section("Kararını bekleyenler") {
                                ForEach(Array(preview.plan.conflicts.enumerated()), id: \.offset) { _, c in
                                    Text(TodayText.conflict(c, title: { model.dashboardTitle($0) }))
                                }
                            }
                        }
                        if !nothingToAccept(preview) {
                            Section {
                                Button(action: acceptShown) {
                                    Label("Kabul et", systemImage: "checkmark.circle.fill")
                                        .font(.headline)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(ThemePrimaryButtonStyle())
                                .listRowBackground(Color.clear)
                                .listRowInsets(EdgeInsets())
                            } footer: {
                                if !preview.plan.items.isEmpty && notificationsOn {
                                    Text("İşin saati gelince bildirim gelir.")
                                }
                            }
                        }
                    }.listRowBackground(Theme.card) }
                    .themedList()
                } else {
                    ContentUnavailableView("Önizleme hazırlanamadı", systemImage: "calendar.badge.exclamationmark")
                }
            }
            .onAppear {
                model.message = nil


                model.previewOpen = true
                shown = model.makePreview()
            }
            .onDisappear { model.previewOpen = false }
            .navigationTitle("Yeni plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let shown, nothingToAccept(shown) {
                    ToolbarItem(placement: .confirmationAction) { Button("Kapat") { dismiss() } }
                } else {
                    ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Kabul et", action: acceptShown)
                            .disabled(shown == nil)
                    }
                }
            }
        }
    }

    private func acceptShown() {
        guard let preview = shown else { return }
        if model.accept(preview) {
            dismiss()
        } else {
            shown = model.makePreview()
        }
    }
}



struct TaskListView: View {
    @Bindable var model: TodayScreenModel
    @Environment(\.dismiss) private var dismiss

    static func daysText(_ days: [Int]) -> String { DailyRoutine.repeatText(weekdays: days) }

    var body: some View {
        NavigationStack {
            Form { Group {
                if let message = model.message {
                    Section { Text(message).foregroundStyle(Theme.muted) }
                }
                Section {
                    if model.tasks.isEmpty {
                        Text("Bugün listede iş yok.").foregroundStyle(Theme.muted)
                    }
                    if model.tasks.count > 1 {
                        NavigationLink {
                            TaskOrderView(model: model)
                        } label: {
                            Label("Sırala: en önemli en üstte", systemImage: "arrow.up.arrow.down")
                        }
                    }
                    ForEach(model.tasksByImportance, id: \.id) { task in
                        HStack {
                            VStack(alignment: .leading) {
                                HStack(spacing: 6) {
                                    Text(task.title)
                                    if model.isRoutineTask(task.id) {
                                        Image(systemName: "arrow.clockwise").font(.caption).foregroundStyle(Theme.muted)
                                            .accessibilityLabel("Kendiliğinden eklendi")
                                    }
                                }
                                Text(TodayText.duration(task.minutes))
                                    .font(.subheadline).foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            Button(role: .destructive) { model.removeTask(RecordID(task.id)) } label: {
                                Image(systemName: "trash").frame(minWidth: 44, minHeight: 44)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Kaldır: \(task.title)")
                        }
                    }
                } header: {
                    Text("Bugünün işleri (\(model.tasks.count))")
                } footer: {
                    Text("Yeni işi Koç'a yaz. Kendiliğinden gelen bir işi bugün kaldırırsan bugün geri gelmez.")
                }
                if let warning = model.routineWarning {
                    Section {
                        Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning)
                    }
                }
                if !model.routine.items.isEmpty {
                    Section {
                        ForEach(DailyRoutine.stacked(model.routine.items)) { item in
                            HStack {
                                NavigationLink {
                                    HabitEditView(model: model, itemID: item.id)
                                } label: {
                                    VStack(alignment: .leading) {
                                        Text(item.task.title)
                                        Text(TodayText.duration(item.task.minutes) + " · " + DailyRoutine.repeatText(item))
                                            .font(.subheadline).foregroundStyle(Theme.muted)
                                        if let identity = item.habit?.identity {
                                            Text(identity).font(.caption).italic().foregroundStyle(Theme.muted)
                                        }
                                    }
                                }
                                .disabled(model.routineVault.isLocked)
                                Button(role: .destructive) { model.removeRoutine(item.id) } label: {
                                    Image(systemName: "trash").frame(minWidth: 44, minHeight: 44)
                                }
                                .buttonStyle(.borderless)
                                .disabled(model.routineVault.isLocked)
                                .accessibilityLabel("Tekrarı durdur: \(item.task.title)")
                            }
                        }
                    } header: {
                        Text("Kendiliğinden eklenenler (\(model.routine.items.count))")
                    } footer: {
                        Text("Bir işe dokunup kimlik, alt sınır, zincir ve hazırlık ekleyebilirsin. Çöp kutusu tekrarı yarından itibaren durdurur; bugünün listesine dokunmaz. Bu liste yedeğe girer.")
                    }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Bugünün işleri")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Tamam") { dismiss() } }
            }
        }
    }
}



struct TaskOrderView: View {
    @Bindable var model: TodayScreenModel

    var body: some View {
        List { Group {
            Section {
                ForEach(model.tasksByImportance, id: \.id) { task in
                    VStack(alignment: .leading) {
                        Text(task.title)
                        Text(TodayText.duration(task.minutes))
                            .font(.subheadline).foregroundStyle(Theme.muted)
                    }
                }
                .onMove { source, destination in
                    var ids = model.tasksByImportance.map(\.id)
                    ids.move(fromOffsets: source, toOffset: destination)
                    model.reorderTasks(ids)
                }
            } footer: {
                Text("Tutamaçtan sürükle: en önemli iş en üstte. Bugün planı güncellemeyi önerir.")
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Sırala")
        .navigationBarTitleDisplayMode(.inline)
    }
}



struct MarkDoneView: View {
    @Bindable var model: TodayScreenModel
    let item: TodayItem
    @Environment(\.dismiss) private var dismiss

    @State private var start: Date = .now
    @State private var end: Date = .now
    @State private var confirmedActual = false
    @State private var shownDay: LocalDay?
    @State private var shownRevision: UUID?
    @State private var shownZoneID: String?

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    Text(model.dashboardTitle(item.taskID)).font(.headline)
                    DatePicker("Başlangıç", selection: $start, displayedComponents: .hourAndMinute)
                    DatePicker("Bitiş", selection: $end, displayedComponents: .hourAndMinute)
                    Toggle("Bunlar gerçek başlangıç ve bitiş saatleri", isOn: $confirmedActual)
                } footer: {
                    Text("Planlanan saat hazır yazıldı. Sadece gerçekten bildiğin saatleri onayla; aksi halde tamamlandı kaydı yapılır ama haftalık süre karşılaştırmasına girmez.")
                }
                if let message = model.message {
                    Section { Text(message).foregroundStyle(Theme.muted) }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Bitti")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        guard let shownDay, let shownZoneID else {
                            model.message = "Planı yeniden açıp saatlerini kontrol et."
                            return
                        }
                        if confirmedActual {
                            guard let shownRevision else {
                                model.message = "Ölçüm için planı yeniden açıp saatlerini kontrol et."
                                return
                            }
                            if model.markDoneMeasured(item, start: minute(start), end: minute(end),
                                                      expectedDay: shownDay, expectedRevision: shownRevision,
                                                      expectedZoneID: shownZoneID) {
                                dismiss()
                            }
                        } else if model.markDoneFromSheet(item, start: minute(start), end: minute(end),
                                                          expectedDay: shownDay, expectedZoneID: shownZoneID) {
                            dismiss()
                        }
                    }
                    .disabled(minute(end) <= minute(start) || (confirmedActual && minute(end) > model.nowMinute))
                }
            }
            .onAppear {
                start = date(item.range.start)
                end = date(item.range.end)
                shownZoneID = model.timeZone.identifier
                shownDay = model.day
                if let day = shownDay { shownRevision = model.state?.record(for: day).accepted.last?.revisionID }
            }
        }
    }

    private func minute(_ d: Date) -> Int { model.minute(of: d) }

    private func date(_ minute: Int) -> Date { model.date(atMinute: minute) }
}
