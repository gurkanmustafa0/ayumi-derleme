import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif



struct DayHistoryNavigationView: View {
    let today: LocalDay
    @Binding var selectedDay: LocalDay?
    let state: CoachPilotState?
    let model: TodayScreenModel
    @State private var picking = false

    private var day: LocalDay { selectedDay ?? today }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {


            HStack(spacing: 2) {
                Button { move(-1) } label: {
                    Image(systemName: "chevron.left").font(.caption2.weight(.semibold))
                        .frame(width: 30, height: 26)
                }
                .accessibilityLabel("Önceki gün")
                Button { picking = true } label: {
                    Text(label)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(day == today ? Theme.muted : Theme.accent)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.horizontal, 2).frame(minHeight: 26)
                        .contentShape(Rectangle())
                }
                .accessibilityHint("Takvimden gün seç")

                    .highPriorityGesture(DragGesture(minimumDistance: 30).onEnded { value in
                        guard abs(value.translation.width) > 1.5 * abs(value.translation.height) else { return }
                        move(value.translation.width < 0 ? 1 : -1)
                    })
                Button { move(1) } label: {
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                        .frame(width: 30, height: 26)
                }
                .accessibilityLabel("Sonraki gün")
            }
            .foregroundStyle(Theme.muted)
            .background(.ultraThinMaterial.opacity(0.6), in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.separator.opacity(0.5), lineWidth: 0.5))
            .frame(maxWidth: .infinity)
            .padding(.top, 2)
            .mainPageSwipeExcluded()
            if selectedDay != nil {
                Button { selectedDay = nil } label: {
                    Label("Bugüne dön", systemImage: "arrow.uturn.backward").font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.accent).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if day > today { FutureDayPlan(model: model, day: day) }
                        else { history(StoredDayTimeline.read(state, day: day, today: today)) }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
                }
            }
        }
        .padding(.horizontal, 12)
        .sheet(isPresented: $picking) { DayPickSheet(day: day, today: today) { selectedDay = $0 == today ? nil : $0 } }
        .onChange(of: today) { _, now in
            if selectedDay == now { selectedDay = nil }
        }
    }

    private var label: String {
        if let date = try? day.start(in: .current) {
            return date.formatted(.dateTime.day().month(.wide).weekday(.wide)
                .locale(Locale(identifier: "tr_TR")))
        }
        return day.description
    }

    private func move(_ offset: Int) {
        guard let next = try? day.adding(days: offset) else { return }
        selectedDay = next == today ? nil : next
    }

    @ViewBuilder private func history(_ timeline: StoredDayTimeline) -> some View {
        Text("Geçmiş gün · salt okunur")
            .font(.subheadline.weight(.medium)).foregroundStyle(Theme.muted)
        switch timeline.availability {
        case .unavailable:
            Label("Kayıtlar doğrulanamadı.", systemImage: "exclamationmark.triangle")
                .foregroundStyle(Theme.muted)
        case .noPlan:
            Text("Bu tarihte onaylanmış bir plan yok.")
                .foregroundStyle(Theme.muted)
            if !timeline.rows.isEmpty { timelineRows(timeline.rows) }
        case .plan:
            if timeline.rows.isEmpty { Text("Onaylı planın saatli işi yok.").foregroundStyle(Theme.muted) }
            else {
                let scheduled = timeline.rows.filter { $0.kind != .completion }
                let recorded = timeline.rows.filter { $0.kind == .completion }
                if !scheduled.isEmpty {
                    Text("Onaylı plan").font(.headline)
                    timelineRows(scheduled)
                }
                if !recorded.isEmpty {
                    Text("Gerçekleşen kayıtlar").font(.headline)
                    Text("Aynı işin plan ve kayıt saatleri ayrı gösterilir; ikinci tamamlanma değildir.")
                        .font(.caption).foregroundStyle(Theme.muted)
                    timelineRows(recorded)
                }
            }
            if !timeline.unplaced.isEmpty {
                Text("Onaylı planda saate yerleşmeyenler").font(.headline)
                ForEach(Array(timeline.unplaced.enumerated()), id: \.offset) { item in
                    Text(item.element).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    private func timelineRows(_ rows: [StoredDayTimeline.Row]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                HStack(alignment: .top, spacing: 10) {
                    Text(row.loose ? "acıkınca" : TodayText.range(row.range))
                        .font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                        .frame(minWidth: 95, alignment: .leading)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
                        Text(status(row)).font(.caption).foregroundStyle(row.completed ? Theme.completed : Theme.muted)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 10)
                Rectangle().fill(Theme.separator).frame(height: 1).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 10)
    }

    private func status(_ row: StoredDayTimeline.Row) -> String {
        switch row.kind {
        case .fixed: return "Planlanan sabit zaman"
        case .pendingLock: return "Plan · karar bekleyen saat"
        case .completion: return "Tamamlanmış kayıt · kaydedilen saat"
        case .planned:
            return row.completed ? "Plan · tamamlandı" :
                (day < today ? "Plan · tamamlanma kaydı yok" : "Onaylı plan")
        }
    }
}


private struct DayPickSheet: View {
    let day: LocalDay
    let today: LocalDay
    let pick: (LocalDay) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()


    private static let week: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "tr_TR")
        c.timeZone = .current
        c.firstWeekday = 2
        return c
    }()

    var body: some View {
        NavigationStack {
            ScrollView {
                DatePicker("Gün", selection: $date, displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden()
                    .environment(\.locale, Locale(identifier: "tr_TR"))
                    .environment(\.calendar, Self.week)
                    .tint(Theme.accent).padding(.horizontal, 16)
            }
            .background(Theme.background)
            .navigationTitle("Güne git").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Git") {
                        if let d = try? LocalDay(containing: date, in: .current) { pick(d) }
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { if let d = try? day.start(in: .current) { date = d } }
    }
}
