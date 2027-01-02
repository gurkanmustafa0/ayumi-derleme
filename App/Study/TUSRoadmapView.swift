import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif



struct TUSRoadmapView: View {
    let facts: StudyBookFacts
    @Environment(\.dismiss) private var dismiss


    @State private var roadmap: StudyRoadmap?
    @State private var memoryFilter: StudyRoadmap.MemoryStatus? = nil


    private struct Key: Equatable {
        let today: LocalDay
        let catalog: StudyCatalog
        let records: [StudyWorkRecord]
        let plan: PilotBookPlan?
        let fill: PilotFillStage?
        let queue: ReviewQueueSnapshot


        let completed: [Completed]
        let wrongSources: [RecordID: RecordID]
        let wrongTopics: [RecordID: RecordID]
    }

    private struct Completed: Equatable {
        let subject: ReviewSubject
        let evidence: ReviewEvidence
    }

    private var key: Key {
        let completed: [Completed] = facts.completed.map { (c: (subject: ReviewSubject, evidence: ReviewEvidence)) -> Completed in
            Completed(subject: c.subject, evidence: c.evidence)
        }
        return Key(today: facts.today, catalog: facts.catalog, records: facts.records, plan: facts.plan,
                   fill: facts.fill, queue: facts.queue, completed: completed,
                   wrongSources: facts.wrongSources, wrongTopics: facts.wrongTopics)
    }



    var embedded = false

    var body: some View {
        if embedded {
            page.navigationTitle("TUS yol haritası")
        } else {
            NavigationStack {
                page
                    .navigationTitle("TUS yol haritası")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } } }
            }
        }
    }

    private var page: some View {
        Group {
            if let roadmap {
                content(roadmap)
            } else {
                ProgressView()
            }
        }
        .task(id: key) {
            let made: StudyRoadmap = StudyRoadmap.make(facts, exam: TUSExam.day)
            roadmap = made
        }
    }




    static let showsExamForecast = false





    private enum Stage { case filling, first, second }
    private func stage(_ roadmap: StudyRoadmap) -> Stage {
        if roadmap.fillingActive { return .filling }
        return roadmap.secondStartsAfter == nil ? .first : .second
    }



    static func heading(course: String, title: String) -> String {
        let c = course.trimmingCharacters(in: .whitespaces)
        if c.isEmpty || title.lowercased(with: Locale(identifier: "tr_TR")).hasPrefix(c.lowercased(with: Locale(identifier: "tr_TR"))) {
            return title
        }
        return c + " · " + title
    }

    private func content(_ roadmap: StudyRoadmap) -> some View {
        let now: Stage = stage(roadmap)
        return List { Group {
            Section {
                switch now {
                case .filling:
                    meter("Doldurulan kitaplar", roadmap.fill, unit: "kitap")
                case .first:
                    if roadmap.fill.total > 0 { doneLine("Doldurma bitti") }
                    meter("1. tur · okunan", roadmap.first, unit: "sayfa")
                case .second:
                    doneLine("1. tur bitti")
                    meter(roadmap.currentTour.map { "\($0.round). tur · okunan" } ?? "2. tur · tekrar edilen", roadmap.second, unit: "sayfa")
                    if let target = roadmap.tourTarget { LabeledContent("Tur hedefi", value: String(target)) }
                }

                if roadmap.questions.total > 0 {
                    meter("Soru denemesi hedefi", roadmap.questions, unit: "deneme")
                }
            }

            if Self.showsExamForecast { examForecast(roadmap) }

            memoryOverview(roadmap)




            Section {
                let visible = roadmap.currentTour.map { tour in roadmap.books.filter { book in book.questionBook || tour.books.contains { $0.id == book.id } } } ?? roadmap.books
                let current: RecordID? = visible.first { !$0.questionBook && !done($0, in: now) }?.id
                ForEach(visible) { book in
                    if embedded {
                        NavigationLink(value: StudyPilotPage.book(book.id.rawValue)) { bookRow(book, stage: now, current: current) }
                    } else {
                        bookRow(book, stage: now, current: current)
                    }
                }
            }

            let withTopics: [StudyRoadmap.Book] = roadmap.books.filter { !$0.memory.isEmpty }
            if !withTopics.isEmpty {
                Section {
                    ForEach(withTopics) { book in
                        DisclosureGroup(Self.heading(course: book.course, title: book.title)) {
                            ForEach(weakFirst(visible(book.memory))) { m in
                                memoryRow(m)
                                    .padding(.leading, indent(m))
                            }
                        }
                    }
                } header: { Text("Konular") }
            }
        }.listRowBackground(Theme.card) }
        .themedList()
    }


    private func done(_ book: StudyRoadmap.Book, in stage: Stage) -> Bool {
        switch stage {
        case .filling: return book.filled || !book.trackedForFill
        case .first: return book.firstPassFinished
        case .second: return book.second.map { $0.total > 0 && $0.done >= $0.total } ?? false
        }
    }

    @ViewBuilder
    private func bookRow(_ book: StudyRoadmap.Book, stage: Stage, current: RecordID?) -> some View {
        let title: String = Self.heading(course: book.course, title: book.title)
        if book.questionBook {
            if let q = book.questions, q.total > 0 { meter(title, q, unit: "deneme") } else { Text(title) }
        } else if book.id == current {
            switch stage {
            case .filling: Label(title, systemImage: "play.rectangle").foregroundStyle(Theme.currentAccent)
            case .first: if let f = book.first { meter(title, f, unit: "sayfa") } else { Text(title) }
            case .second: if let c = book.second { meter(title, c, unit: "sayfa") } else { Text(title) }
            }
        } else if done(book, in: stage) && (stage != .filling || book.filled) {
            Label(title, systemImage: "checkmark.circle.fill").foregroundStyle(Theme.completed)
        } else {
            HStack {
                Text(title).foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                if let pages = book.first?.total, pages > 0 {
                    Text(String(pages) + " sayfa").font(.caption).foregroundStyle(Theme.muted)
                }
            }
        }
    }


    private func weakFirst(_ rows: [StudyRoadmap.Memory]) -> [StudyRoadmap.Memory] {
        func rank(_ m: StudyRoadmap.Memory) -> Int {
            switch m.status {
            case .weak: return 0
            case .medium: return 1
            default: return 2
            }
        }
        return rows.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    private func doneLine(_ text: String) -> some View {
        Label(text, systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(Theme.completed)
    }


    private func examForecast(_ roadmap: StudyRoadmap) -> some View {
        Section {
            LabeledContent("Hedef sınav", value: TUSExam.label)
            workload("Doldurma", roadmap.fillWork)
            workload("1. tur", roadmap.firstWork)
            workload(roadmap.currentTour.map { "\($0.round). tur" } ?? "2. tur", roadmap.secondWork)
            workload("Soru denemesi hedefi", roadmap.questionWork)
            if let rate = roadmap.recentMinutesPerDay, rate < Double(Int.max) {
                LabeledContent("Son 14 gün / gün", value: TUSBooks.minutes(max(0, Int(rate.rounded(.down)))))
            }
            if let end = roadmap.finish {
                LabeledContent("Tahmini bitiş", value: StudyTurkish.date(end))
            }
            if let required = roadmap.minutesPerDayForExam {
                LabeledContent("Hedefe kadar / gün", value: TUSBooks.minutes(required))
            }
            if let extra = roadmap.extraMinutesPerDay {
                LabeledContent("Son hıza ek / gün", value: TUSBooks.minutes(extra))
            }
        } header: { Text("Sınava yetişiyor muyum?") }
    }

    private func visible(_ rows: [StudyRoadmap.Memory]) -> [StudyRoadmap.Memory] {
        guard let filter = memoryFilter else { return rows }
        return rows.filter { (m: StudyRoadmap.Memory) -> Bool in m.status == filter }
    }

    private func indent(_ m: StudyRoadmap.Memory) -> CGFloat {
        CGFloat(min(max(m.depth, 0), 3)) * 10
    }

    private func memoryText(_ status: StudyRoadmap.MemoryStatus) -> String {
        switch status {
        case .strong: return "Güçlü"
        case .medium: return "Orta"
        case .weak: return "Zayıf"
        case .unmeasured: return "Hatırlama ölçülmedi"
        case .unstudied: return "Çalışılmamış"
        }
    }

    private func memoryIcon(_ status: StudyRoadmap.MemoryStatus) -> String {
        switch status {
        case .strong: return "checkmark.circle.fill"
        case .medium: return "circle.lefthalf.filled"
        case .weak: return "exclamationmark.circle.fill"
        case .unmeasured: return "questionmark.circle"
        case .unstudied: return "circle"
        }
    }

    private func memoryColor(_ status: StudyRoadmap.MemoryStatus) -> Color {
        switch status {
        case .strong: return Theme.completed
        case .medium: return Theme.text
        case .weak: return Theme.warning
        case .unmeasured, .unstudied: return Theme.muted
        }
    }



    @ViewBuilder
    private func memoryOverview(_ roadmap: StudyRoadmap) -> some View {
        let measured: Int = [StudyRoadmap.MemoryStatus.strong, .medium, .weak].reduce(0) { $0 + (roadmap.memoryCounts[$1] ?? 0) }
        let weak: [StudyRoadmap.WeakTopic] = roadmap.weakTopics
        if measured > 0 {
            Section {
                ForEach([StudyRoadmap.MemoryStatus.weak, .medium, .strong], id: \.rawValue) { (status: StudyRoadmap.MemoryStatus) in
                    Button { memoryFilter = memoryFilter == status ? nil : status } label: {
                        HStack {
                            Label(memoryText(status), systemImage: memoryIcon(status)).foregroundStyle(memoryColor(status))
                            Spacer(minLength: 8)
                            Text(String(roadmap.memoryCounts[status] ?? 0)).monospacedDigit().foregroundStyle(Theme.muted)
                            if memoryFilter == status { Image(systemName: "line.3.horizontal.decrease").foregroundStyle(Theme.accent) }
                        }
                    }
                }
                ForEach(Array(weak.prefix(5).enumerated()), id: \.offset) { (entry: (offset: Int, element: StudyRoadmap.WeakTopic)) in
                    weakRow(entry.element)
                }
            } header: {
                Text("Hafıza haritası")
            }
        }
    }

    private func weakRow(_ item: StudyRoadmap.WeakTopic) -> some View {
        HStack {
            Text(item.bookTitle + " · " + item.memory.title).font(.subheadline)
            Spacer(minLength: 8)
            if item.memory.due > 0 { Text("tekrarı geldi").font(.caption).foregroundStyle(Theme.warning) }
        }
        .accessibilityElement(children: .combine)
    }


    private func memoryRow(_ m: StudyRoadmap.Memory) -> some View {
        HStack {
            Text(m.title).font(.subheadline).foregroundStyle(Theme.text)
            Spacer(minLength: 8)
            switch m.status {
            case .strong, .medium, .weak:
                Text(memoryText(m.status)).font(.caption.weight(.semibold)).foregroundStyle(memoryColor(m.status))
            case .unmeasured, .unstudied:
                EmptyView()
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func fillLabel(_ book: StudyRoadmap.Book) -> String {
        if book.filled { return "Dolduruldu" }
        if book.trackedForFill { return "Doldurma sürüyor" }
        return "Doldurmada izlenmiyor"
    }

    private func percentText(_ c: StudyRoadmap.Coverage) -> String {
        if let percent = c.percent { return "%\(percent)" }
        return ""
    }

    private func meter(_ title: String, _ c: StudyRoadmap.Coverage, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                Text(percentText(c))
                    .font(.caption.weight(.semibold)).monospacedDigit()
            }
            if let percent = c.percent {
                ProgressView(value: Double(percent), total: 100)
                    .tint(percent == 100 ? Theme.completed : Theme.currentAccent)
            }
            if !c.overflow, c.total > 0 {
                Text("\(c.done) / \(c.total) \(unit)").font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func workload(_ title: String, _ estimate: StudyRoadmap.Forecast) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            LabeledContent(title, value: estimate.minutes.map(TUSBooks.minutes) ?? "Belirsiz")
            if !estimate.missing.isEmpty {
                ForEach(Array(estimate.missing.enumerated()), id: \.offset) { item in
                    Text(item.element).font(.caption).foregroundStyle(Theme.muted)
                }
            }
        }
    }
}
