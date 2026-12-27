import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif






struct JobLine: Identifiable, Equatable {
    let ids: [UUID]
    let title: String
    let minutes: Int
    var start: Int? = nil
    var done = false
    var isStudy = false

    var fixed = false

    var settings = false

    var enteredAhead = false
    var id: UUID { ids[0] }

    var slot: ThemePalette.Slot {
        if isStudy { return .tus }
        if CoachPilotState.isTraining(title) { return .sport }
        return TaskShaping.isDrums(title) ? .drums : .accent
    }
}

extension TodayScreenModel {
    private static func shown(_ t: CoachPilotState.TaskRecord) -> String { t.module == "study" ? "TUS çalışması" : t.title }

    private static func jobs(_ tasks: [CoachPilotState.TaskRecord], done: Set<UUID> = []) -> [JobLine] {
        var order: [UUID] = [], byJob: [UUID: [CoachPilotState.TaskRecord]] = [:]
        for t in tasks {
            let k = LessonChain.key(t.id)
            if byJob[k] == nil { order.append(k) }
            byJob[k, default: []].append(t)
        }
        return order.compactMap { byJob[$0] }.map { parts in
            JobLine(ids: parts.map(\.id), title: shown(parts[0]), minutes: parts.reduce(0) { $0 + $1.minutes },
                    done: parts.allSatisfy { done.contains($0.id) }, isStudy: parts[0].module == "study")
        }
    }


    var overflowJobs: [JobLine] {
        let waiting = Set((acceptedPlan?.overflow ?? []).map(\.taskID.rawValue))
        let done = completedTaskIDs
        return Self.jobs(tasks.filter { waiting.contains($0.id) && !done.contains($0.id) && $0.untimed != true })
    }


    var untimedJobs: [JobLine] { Self.jobs(tasks.filter { $0.untimed == true }, done: completedTaskIDs) }


    func resizeJob(_ ids: [UUID], to minutes: Int) {
        let saved = perform { s, day in try s.resizeJob(Set(ids), to: minutes, on: day, operationID: Self.newOperation()) }
        if saved, acceptedPlan != nil { previewRequested = true }
    }

    func setUntimed(_ ids: [UUID], _ untimed: Bool) {
        let saved = perform { s, day in s.setUntimed(Set(ids), untimed, on: day, operationID: Self.newOperation()) }
        if saved, !untimed, acceptedPlan != nil { previewRequested = true }
    }


    func markUntimedDone(_ line: JobLine) {
        for t in tasks where line.ids.contains(t.id) && !completedTaskIDs.contains(t.id) { _ = markDoneSaid(RecordID(t.id), minutes: t.minutes) }
    }



    var until: Int? { day.flatMap { state?.record(for: $0).until } }

    func setUntil(_ minute: Int?) {
        let saved = perform { s, day in try s.setUntil(minute, on: day, operationID: Self.newOperation()) }
        if saved, acceptedPlan != nil { previewRequested = true }
    }




    func futureLines(on later: LocalDay) -> [JobLine] {
        guard let state else { return [] }
        let r = state.record(for: later)
        var out: [JobLine] = [], timed = Set<UUID>()
        for b in state.fixedBlocks(on: later) {
            let own = r.fixed.contains { $0.id == b.id }
            out.append(JobLine(ids: [b.id], title: b.title, minutes: b.end - b.start, start: b.start, fixed: true, settings: !own,
                               enteredAhead: own && DayIntent.isAheadTaskID(b.id)))
        }
        func place(_ t: CoachPilotState.TaskRecord, _ start: Int, _ minutes: Int) {
            guard timed.insert(t.id).inserted else { return }
            out.append(JobLine(ids: [t.id], title: Self.shown(t), minutes: minutes, start: start, isStudy: t.module == "study",
                               enteredAhead: DayIntent.isAheadTaskID(t.id)))
        }
        for i in (try? state.acceptedPlan(for: later))?.items ?? [] {
            if let t = r.tasks.first(where: { $0.id == i.taskID.rawValue }) { place(t, i.range.start, i.range.duration) }
        }
        for l in r.locks { if let t = r.tasks.first(where: { $0.id == l.taskID }) { place(t, l.start, l.end - l.start) } }
        out.sort { ($0.start ?? 0, $0.id.uuidString) < ($1.start ?? 0, $1.id.uuidString) }
        let rest = r.tasks.filter { !timed.contains($0.id) }
        return out + Self.jobs(rest.filter { !DayIntent.isAheadTaskID($0.id) })
            + rest.filter { DayIntent.isAheadTaskID($0.id) }.map {
                JobLine(ids: [$0.id], title: Self.shown($0), minutes: $0.minutes, isStudy: $0.module == "study", enteredAhead: true)
            }
    }

    func removeFuture(_ line: JobLine, on later: LocalDay) {
        let busy = calendarBusy(on: later)
        perform { s, today in try s.removeAheadWork(Set(line.ids), on: later, today: today, operationID: Self.newOperation(), calendar: busy) }
        syncPlanNotifications(askPermission: false)
    }


    func futureMinutes(_ line: JobLine, on later: LocalDay) -> Int {
        futureParts(line, on: later).reduce(0) { $0 + $1.minutes }
    }

    private func futureParts(_ line: JobLine, on later: LocalDay) -> [CoachPilotState.TaskRecord] {
        let keys = Set(line.ids.map(LessonChain.key))
        return (state?.record(for: later).tasks ?? []).filter { keys.contains(LessonChain.key($0.id)) }
    }

    func resizeFuture(_ line: JobLine, to minutes: Int, on later: LocalDay) {
        let ids = Set(futureParts(line, on: later).map(\.id)), busy = calendarBusy(on: later)
        perform { s, today in
            try s.changeAhead(on: later, today: today, operationID: Self.newOperation(), calendar: busy) {
                try $0.resizeJob(ids, to: minutes, on: later, operationID: Self.newOperation())
            }
        }
        syncPlanNotifications(askPermission: false)
    }
}


struct JobLengthSheet: View {
    struct Target: Identifiable {
        let title: String
        let minutes: Int
        let save: (Int) -> Void
        var id: String { title }
    }

    let target: Target
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = 60

    var body: some View {
        NavigationStack {
            Form { Group {
                Section { DurationField(title: "Süre", minutes: $minutes, range: 5...720, startsOpen: true) } footer: {
                    Text("Parçalara bölünmüş işte bu, toplam süredir.")
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle(target.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Kaydet") { target.save(minutes); dismiss() } }
            }
        }
        .presentationDetents([.medium])
        .onAppear { minutes = min(max(target.minutes, 5), 720) }
    }
}


struct JobRow<Trailing: View>: View {
    let line: JobLine
    var detail: String? = nil
    let actions: [SwipeAction]
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {

        SwipeRow(actions: actions.filter { ["Süre", "Düzenle", "Sil"].contains($0.title) }) {
            HStack(spacing: 8) {
                PlanRow(clock: line.start.map { TodayText.clock($0) }, showsClock: line.start != nil, title: line.title,
                        detail: [TodayText.duration(line.minutes), detail].compactMap { $0 }.joined(separator: " · "),
                        slot: line.slot, isDone: line.done, isNow: false, warns: false, isLocked: false) { trailing() }
                if !actions.isEmpty {
                    Menu {
                        ForEach(actions.indices, id: \.self) { i in
                            Button(actions[i].title, systemImage: actions[i].systemImage, action: actions[i].run)
                        }
                    } label: {
                        Image(systemName: "ellipsis").foregroundStyle(Theme.muted).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("İşlemler: \(line.title)")
                }
            }
        }
    }
}


struct OverflowJobs: View {
    @Bindable var model: TodayScreenModel

    let start: (RecordID) -> Void
    @State private var length: JobLengthSheet.Target?
    @State private var deleting: JobLine?

    var body: some View {
        let jobs = model.overflowJobs
        if let plan = model.acceptedPlan, !jobs.isEmpty {
            let listed = Set(jobs.flatMap(\.ids))
            let why = plan.overflow.filter { listed.contains($0.taskID.rawValue) }.map { TodayText.overflow($0.reason) }
                .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            VStack(alignment: .leading, spacing: 4) {
                Text("Bugüne sığmayan").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                ForEach(jobs) { job in
                    JobRow(line: job, actions: (job.isStudy ? [SwipeAction(title: "Başlat", systemImage: "play.circle", tint: Theme.accent) { start(RecordID(job.id)) }] : []) + [
                        SwipeAction(title: "Tamamla", systemImage: "checkmark.circle", tint: Theme.completed) { model.markUntimedDone(job) },
                        SwipeAction(title: "Süre", systemImage: "clock", tint: Theme.accent) {
                            length = .init(title: job.title, minutes: job.minutes) { model.resizeJob(job.ids, to: $0) }
                        },
                        SwipeAction(title: "Saatsiz", systemImage: "clock.badge.xmark", tint: Theme.muted) { model.setUntimed(job.ids, true) },
                        SwipeAction(title: "Sil", systemImage: "trash", tint: Theme.warning) { deleting = job },
                    ]) {
                        if job.isStudy {
                            Button { start(RecordID(job.id)) } label: {
                                Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Theme.area(.tus)).frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain).accessibilityLabel("Başlat: \(job.title)")
                        }
                    }
                }
                Text(why.joined(separator: " · ")).font(.footnote).foregroundStyle(Theme.muted)
            }
            .padding(.top, 6)
            .sheet(item: $length) { JobLengthSheet(target: $0) }
            .confirmationDialog(deleting.map { "“\($0.title)” silinsin mi?" } ?? "", isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { job in
                Button("Sil", role: .destructive) { model.removeTasks(job.ids.map { RecordID($0) }) }
            } message: { _ in Text("Bugünün listesinden kalkar.") }
        }
    }
}


struct UntimedJobs: View {
    @Bindable var model: TodayScreenModel
    @State private var length: JobLengthSheet.Target?

    var body: some View {
        let jobs = model.untimedJobs
        if !jobs.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Saatsiz").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                ForEach(jobs) { job in
                    JobRow(line: job, detail: job.done ? "yapıldı" : nil, actions: job.done ? [] : [
                        SwipeAction(title: "Süre", systemImage: "clock", tint: Theme.accent) {
                            length = .init(title: job.title, minutes: job.minutes) { model.resizeJob(job.ids, to: $0) }
                        },
                        SwipeAction(title: "Saat ver", systemImage: "clock.badge.checkmark", tint: Theme.muted) { model.setUntimed(job.ids, false) },
                        SwipeAction(title: "Sil", systemImage: "trash", tint: Theme.warning) { model.removeTasks(job.ids.map { RecordID($0) }) },
                    ]) {
                        Button {
                            withAnimation(Theme.spring) {
                                if job.done { job.ids.forEach { model.unmarkDone(RecordID($0)) } } else { model.markUntimedDone(job) }
                            }
                        } label: {
                            Image(systemName: job.done ? "checkmark.circle.fill" : "circle").font(.title2)
                                .foregroundStyle(job.done ? Theme.completed : Theme.muted).frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel((job.done ? "Geri al: " : "Tamamla: ") + job.title)
                    }
                }
            }
            .padding(.top, 6)
            .sheet(item: $length) { JobLengthSheet(target: $0) }
        }
    }
}


struct FutureDayPlan: View {
    @Bindable var model: TodayScreenModel
    let day: LocalDay
    @State private var length: JobLengthSheet.Target?
    @State private var deleting: JobLine?
    @State private var sheet: Entry?

    private struct Entry: Identifiable { let row: UUID?; var id: String { row?.uuidString ?? "yeni" } }

    var body: some View {
        let lines = model.futureLines(on: day)
        VStack(alignment: .leading, spacing: 8) {
            Text("Günün planı").font(.title3.weight(.bold)).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            if let message = model.message { Text(message).font(.subheadline).foregroundStyle(Theme.warning) }
            if lines.isEmpty { Text("Bu gün için henüz plan yok.").foregroundStyle(Theme.muted) }
            ForEach(lines) { line in
                JobRow(line: line, detail: line.settings ? "her hafta" : line.start == nil ? "saati yok" : nil, actions: actions(line)) { EmptyView() }
            }
            Button { sheet = Entry(row: nil) } label: {
                Label("İş ekle", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            Text("Bütün günü yazdırmak için Koç'a “çarşamba için plan yaz” de. Günü gelince bu plan kendiliğinden o günün planı olur; bugünün listesine karışmaz.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        .sheet(item: $length) { JobLengthSheet(target: $0) }
        .sheet(item: $sheet) { AheadItemSheet(plans: model, day: day, rowID: $0.row) }
        .confirmationDialog(deleting.map { "“\($0.title)” silinsin mi?" } ?? "", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { line in
            Button("Sil", role: .destructive) { model.removeFuture(line, on: day) }
        } message: { _ in Text("Yalnız bu günden kalkar.") }
    }

    private func actions(_ line: JobLine) -> [SwipeAction] {
        if line.settings { return [] }

        if line.enteredAhead {
            return [SwipeAction(title: "Düzenle", systemImage: "pencil", tint: Theme.accent) { sheet = Entry(row: line.id) }]
        }
        let remove = SwipeAction(title: "Sil", systemImage: "trash", tint: Theme.warning) { deleting = line }
        if line.fixed { return [remove] }
        return [SwipeAction(title: "Süre", systemImage: "clock", tint: Theme.accent) {
            length = .init(title: line.title, minutes: model.futureMinutes(line, on: day)) { model.resizeFuture(line, to: $0, on: day) }
        }, remove]
    }
}
