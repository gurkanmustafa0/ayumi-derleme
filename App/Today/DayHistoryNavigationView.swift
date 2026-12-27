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

    private var day: LocalDay { selectedDay ?? today }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {


            HStack(spacing: 2) {
                Button { move(-1) } label: {
                    Image(systemName: "chevron.left").font(.caption2.weight(.semibold))
                        .frame(width: 30, height: 26)
                }
                .accessibilityLabel("Önceki gün")
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(day == today ? Theme.muted : Theme.accent)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.horizontal, 2)
                    .contentShape(Rectangle())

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
                Button("Bugüne dön") { selectedDay = nil }
                    .buttonStyle(.bordered)
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if day > today { FutureDayPlan(model: model, day: day) }
                        else { history(StoredDayTimeline.read(state, day: day, today: today)) }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
                }
            }
        }
        .padding(.horizontal, 12)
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
                    Text(TodayText.range(row.range))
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
