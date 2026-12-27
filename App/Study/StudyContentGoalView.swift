import SwiftUI
import Foundation
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif



struct StudyContentGoalCard: View {
    let workspace: PilotStudyWorkspace
    let busy: Bool
    @Binding var editorOpen: Bool
    var offerFreeTime: (Int) -> Void = { _ in }
    let commit: (StudyContentGoal?, StudyContentGoal?) -> Bool
    @Environment(\.plannedStudyMinutes) private var planned
    @State private var clearPrompt = false
    @State private var closingGoal: StudyContentGoal?
    @State private var pageConfirmationGoal: StudyContentGoal?
    @State private var pageConfirmationNext = 1



    static func noTimeLeftText(_ dayMinutes: Int?) -> String {
        guard let dayMinutes else { return TUSGoal.notSetText }
        if dayMinutes <= 0 { return "Bugünün planında TUS süresi yok." }
        return "Kalan süre bilinmiyor; ek çalışma süresi hesaplanamadı."
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: 12) {
                Label("İçerik hedefi", systemImage: "target").font(.headline)
                Text("Tamamlanan içerik · kronometreden bağımsız")
                    .font(.subheadline).foregroundStyle(Theme.muted)
                if let goal = workspace.contentGoal {
                    if let source = workspace.journal.catalog.sources.first(where: { $0.id == goal.sourceID }),
                       let day = try? LocalDay(planningDayContaining: context.date, in: .current),
                       let records = try? workspace.journal.projection().records,
                       let progress = try? StudyContentProgress.make(goal: goal, records: records, on: day,
                            dailyGoalMinutes: TUSGoal.today(planned: planned),
                            measuredTodayMinutes: completeMeasuredMinutes(records: records, day: day)) {
                        let topic = goal.topicID.flatMap { workspace.journal.catalog.fullPath(topicID: $0) }
                        Text([source.title, topic].compactMap { $0 }.joined(separator: " · ")).font(.title3.bold())
                        if goal.topicID != nil { Text("Yalnız seçili konu; alt konular dahil değil.").font(.caption).foregroundStyle(Theme.muted) }
                        Text("Başlangıç günü ve sonrasının uygun kayıtları sayılır.").font(.caption).foregroundStyle(Theme.muted)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(progress.completed)/\(progress.targetCount)")
                                .font(.largeTitle.weight(.bold)).monospacedDigit()
                            Text(unit(goal.target)).font(.headline).foregroundStyle(Theme.muted)
                        }
                        .accessibilityElement(children: .combine)
                        ProgressView(value: Double(progress.completed), total: Double(progress.targetCount))
                            .accessibilityLabel("Tamamlanan içerik")
                        if progress.isComplete {
                            Text("İçerik hedefi tamamlandı.").foregroundStyle(Theme.completed)
                            if progress.mayOfferOptionalWork, let left = progress.remainingMinutes {
                                Text("Kalan \(left) dk: istersen tekrar kuyruğundan, soru çözümünden veya yeni bölümden birini seç. Henüz plana eklenmedi.")
                                    .font(.subheadline)
                                Button("Şu an \(min(30, left)) dk boş vaktim var") { offerFreeTime(min(30, left)) }
                                    .buttonStyle(.bordered).disabled(busy)
                            } else if progress.remainingMinutes == nil {
                                Text(Self.noTimeLeftText(TUSGoal.today(planned: planned)))
                                    .font(.subheadline)
                            }
                        } else if let next = progress.next {
                            Label(nextLabel(next), systemImage: "arrow.right.circle.fill")
                                .font(.headline).foregroundStyle(Theme.accent)
                            if progress.remainingMinutes == 0 {
                                Text("Bugünkü süre doldu; içerik açık. Sonraki çalışma gününde buradan devam et.")
                                    .font(.subheadline).foregroundStyle(Theme.muted)
                            }
                            if case .page(let number) = next {
                                Button("Yeni sayfaları tamamladım") {
                                    pageConfirmationGoal = goal; pageConfirmationNext = number; editorOpen = true
                                }.buttonStyle(ThemePrimaryButtonStyle()).disabled(busy)
                            }
                            if case .video(let number) = next {
                                Button("Video \(number) bitti") {
                                    if let updated = try? goal.confirmingVideo(number) {
                                        _ = commit(goal, updated)
                                    }
                                }.buttonStyle(ThemePrimaryButtonStyle()).disabled(busy)
                            }
                        }
                        if case .pages = goal.target, let span = goal.confirmedPages.last {
                            Button("Onaylanan sayfa \(span.first)–\(span.last) işaretini kaldır", role: .destructive) {
                                if let updated = try? goal.removingConfirmedPages(span) { _ = commit(goal, updated) }
                            }.font(.caption).disabled(busy)
                        }
                        if case .videos = goal.target {
                            Text("Video tamamlandı işareti süre kaydetmez ve tekrar oluşturmaz.")
                                .font(.caption).foregroundStyle(Theme.muted)
                            if let last = goal.completedVideos.last {
                                Button("Video \(last) işaretini geri al", role: .destructive) {
                                    if let updated = try? goal.unconfirmingVideo(last) { _ = commit(goal, updated) }
                                }.font(.caption).disabled(busy)
                            }
                        }
                        Button(progress.isComplete ? "Hedefi arşivle" : "Hedefi durdur, geçmişte sakla") {
                            closingGoal = goal
                            clearPrompt = true
                        }.font(.subheadline).disabled(busy)
                    } else {
                        Label("Hedef kaydı doğrulanamadı. Üzerine yeni hedef yazılmadı.",
                              systemImage: "exclamationmark.triangle").foregroundStyle(Theme.muted)
                    }
                } else {
                    Button("İçerik hedefi belirle") { pageConfirmationGoal = nil; editorOpen = true }
                        .buttonStyle(ThemePrimaryButtonStyle())
                        .disabled(busy || workspace.journal.catalog.sources.isEmpty)
                }
                if let history = workspace.contentGoalHistory, !history.isEmpty {
                    DisclosureGroup("Önceki içerik hedefleri (\(history.count))") {
                        ForEach(Array(history.reversed()), id: \.id) { old in
                            Text(workspace.journal.catalog.sources.first(where: { $0.id == old.sourceID })?.title ?? "Eski kaynak")
                                .font(.subheadline.bold())
                            switch old.target {
                            case .videos(let numbers):
                                Text("\(old.completedVideos.count) / \(numbers.count) video · arşivlendi").font(.caption)
                            case .pages(let first, let last):
                                Text("Sayfa \(first)–\(last) · hedef arşivlendi").font(.caption)
                                if !old.confirmedPages.isEmpty {
                                    Text("Ayrıca onaylanan: " + old.confirmedPages.map { "\($0.first)–\($0.last)" }.joined(separator: ", ")).font(.caption)
                                }
                            case .questions(let count):
                                Text("\(count) soru · hedef arşivlendi").font(.caption)
                            }
                        }
                    }.font(.subheadline)
                }
            }
            .padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        }
        .sheet(isPresented: $editorOpen, onDismiss: { pageConfirmationGoal = nil }) {
            if let expected = pageConfirmationGoal {
                StudyContentPageConfirmation(goal: expected, next: pageConfirmationNext) { updated in
                    guard !busy else { return false }
                    return commit(expected, updated)
                }
            } else {
                StudyContentGoalEditor(catalog: workspace.journal.catalog) { goal in
                    guard !busy else { return false }
                    return commit(nil, goal)
                }
            }
        }
        .confirmationDialog("İçerik hedefi kapatılsın mı?", isPresented: $clearPrompt, titleVisibility: .visible) {
            Button("Geçmişte sakla") {
                guard !busy, let goal = closingGoal, workspace.contentGoal == goal else { return }
                _ = commit(goal, nil); closingGoal = nil
            }
            Button("Vazgeç", role: .cancel) { closingGoal = nil }
        } message: {
            Text("Hedef geçmişine taşınır; kalan içerikler artık bu hedeften önerilmez. Video ve açık sayfa işaretleri korunur; çalışma süreleri, kayıtlar ve tekrarlar değişmez.")
        }
    }



    private func completeMeasuredMinutes(records: [StudyWorkRecord], day: LocalDay) -> Int? {
        guard !busy else { return nil }
        let today = records.filter { $0.day == day }
        guard !today.isEmpty, today.allSatisfy({ $0.totalSeconds != nil }),
              let seconds = StudyTimeReading.read(from: workspace, on: day).seconds else { return nil }
        return Int(exactly: (seconds / 60).rounded(.up))
    }

    private func unit(_ target: StudyContentTarget) -> String {
        switch target { case .videos: return "video"; case .pages: return "sayfa"; case .questions: return "soru" }
    }
    private func nextLabel(_ next: StudyContentProgress.Next) -> String {
        switch next {
        case .video(let n): return "Sıradaki: video \(n)"
        case .page(let n): return "Sıradaki: sayfa \(n)"
        case .questions(let n): return "Kalan: \(n) soru"
        }
    }
}

private struct StudyContentGoalEditor: View {
    let catalog: StudyCatalog
    let commit: (StudyContentGoal) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var source: UUID?
    @State private var topic: UUID?
    @State private var kind = 0
    @State private var first = ""
    @State private var last = ""
    @State private var count = ""
    @State private var problem: String?
    @State private var startDay = try? LocalDay(planningDayContaining: Date(), in: .current)
    @State private var id = UUID()

    private var candidate: StudyContentGoal? {
        guard let source, let startDay else { return nil }
        let target: StudyContentTarget
        switch kind {
        case 0:
            guard let a = Int(first), let b = Int(last), a > 0, b >= a, b - a < 500 else { return nil }
            target = .videos(Array(a...b))
        case 1:
            guard let a = Int(first), let b = Int(last) else { return nil }
            target = .pages(first: a, last: b)
        default:
            guard let n = Int(count) else { return nil }
            target = .questions(n)
        }
        guard let goal = try? StudyContentGoal(id: id, sourceID: source, topicID: topic,
                                               start: PilotStudyDay(startDay), target: target),
              (try? goal.validate(against: catalog)) != nil else { return nil }
        return goal
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                Section("Kaynak") {
                    Picker("Kaynak", selection: $source) {
                        Text("Seç").tag(Optional<UUID>.none)
                        ForEach(catalog.sources, id: \.id) { item in Text(item.title).tag(Optional(item.id)) }
                    }
                    .onChange(of: source) { _, _ in topic = nil }
                    if let source {
                        Picker("Konu", selection: $topic) {
                            Text("Tüm kaynak").tag(Optional<UUID>.none)
                            ForEach(catalog.topics.filter { $0.sourceID == source }, id: \.id) {
                                item in Text(item.title).tag(Optional(item.id))
                            }
                        }
                    }
                }
                Section("Neyi bitireceksin?") {
                    Picker("Birim", selection: $kind) {
                        Text("Video").tag(0); Text("Sayfa").tag(1); Text("Soru").tag(2)
                    }.pickerStyle(.segmented)
                    if kind == 2 {
                        TextField("Çözülecek soru sayısı", text: $count).keyboardType(.numberPad)
                    } else {
                        TextField(kind == 0 ? "İlk video no" : "İlk sayfa", text: $first).keyboardType(.numberPad)
                        TextField(kind == 0 ? "Son video no" : "Son sayfa", text: $last).keyboardType(.numberPad)
                    }
                    if let candidate { Text("Hedef: \(candidate.target.count) birim").font(.subheadline) }
                    if kind == 0 { Text("Gerçek video numaralarını gir; uygulama süreyi video bitirme saymaz.").font(.caption) }
                    else { Text("Hedefin başlangıç günündeki önceki kayıtlar dahil, uygun kayıtlar sayılır. Yeni sayfa için kayıtlı yeni sayfa (okuma) / ilk öğrenme evresi gerekir; video / doldurma sayılmaz. Süresiz çalışmayı hedef kartından açıkça onaylayabilirsin; tekrarı saymayız. Seçtiğin konuya ait kayıtlar sayılır, alt konular dahil değil.").font(.caption) }
                }
                if let problem { Text(problem).foregroundStyle(Theme.warning) }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("İçerik hedefi")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hedefi kaydet") {
                        guard let candidate,
                              (try? LocalDay(planningDayContaining: Date(), in: .current)) == startDay else {
                            problem = "Plan günü değişti; hedefi yeniden aç."; return
                        }
                        if commit(candidate) { dismiss() }
                        else { problem = "Hedef kaydedilemedi; kayıt değişmiş olabilir." }
                    }.disabled(candidate == nil)
                }
            }
        }
    }
}


private struct StudyContentPageConfirmation: View {
    let goal: StudyContentGoal
    let commit: (StudyContentGoal) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var first: String
    @State private var last: String
    @State private var problem = false

    init(goal: StudyContentGoal, next: Int, commit: @escaping (StudyContentGoal) -> Bool) {
        self.goal = goal; self.commit = commit
        _first = State(initialValue: String(next)); _last = State(initialValue: String(next))
    }
    private var candidate: StudyContentGoal? {
        guard let a = Int(first), let b = Int(last) else { return nil }
        return try? goal.confirmingPages(first: a, last: b)
    }
    var body: some View {
        NavigationStack {
            Form { Group {
                Section("Gerçekte yeni öğrendiğin sayfalar") {
                    TextField("İlk sayfa", text: $first).keyboardType(.numberPad)
                    TextField("Son sayfa", text: $last).keyboardType(.numberPad)
                    Text("Yalnız bu içerik hedefinde işaretlenir; süre, çalışma kaydı veya tekrar oluşturmaz. Aynı sayfa iki kez sayılmaz.")
                        .font(.caption)
                }
                if problem { Text("Hedef değişti veya kaydedilemedi; yeniden aç.").foregroundStyle(Theme.warning) }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Yeni sayfalar")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Onayla") {
                        guard let candidate else { return }
                        if commit(candidate) { dismiss() } else { problem = true }
                    }.disabled(candidate == nil)
                }
            }
        }
    }
}
