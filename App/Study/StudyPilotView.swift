import Foundation
import SwiftUI
import UIKit
import StudyDomain
#if canImport(CoachDomain)
import CoachDomain
#endif
import SharedKernel
#if canImport(MemoryAI)
import MemoryAI
#endif







@MainActor
enum PilotStudyClockSource {
    static let processID = UUID()
    static let bootID: UUID = {
        #if canImport(Darwin)
        var size = 0
        if sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 1 {
            var buffer = [CChar](repeating: 0, count: size)
            if sysctlbyname("kern.bootsessionuuid", &buffer, &size, nil, 0) == 0 {
                let text = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
                if let id = UUID(uuidString: text) { return id }
            }
        }
        #endif
        return processID
    }()
    static func seconds() -> TimeInterval {
        #if canImport(Darwin)

        return TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC)) / 1_000_000_000
        #else
        return ProcessInfo.processInfo.systemUptime
        #endif
    }
    static func evidence() -> ElapsedEvidence? {
        try? ElapsedEvidence(bootSessionID: bootID, uptimeSeconds: seconds())
    }
    static func clock() -> PilotStudyClock { PilotStudyClock(at: Date(), evidence: evidence()) }
}



@MainActor
struct StudyPilotView: View {



    static func planningNoon(_ date: Date) -> Date {
        guard let day = try? LocalDay(planningDayContaining: date, in: .current),
              let start = try? day.start(in: .current) else { return date }
        return start.addingTimeInterval(12 * 3600)
    }

    let workspace: PilotStudyWorkspace

    let study: StudyPilotScreenModel
    let persist: (_ expected: PilotStudyWorkspace, _ updated: PilotStudyWorkspace) throws -> Void


    var incoming: [(id: String, book: String, text: String)] = []

    var onIncomingHandled: (String) -> Bool = { _ in true }



    var incomingDecks: [ClaudeDeliveries.Item] = []


    var onUnsavedInput: (Bool) -> Void = { _ in }

    var refresh: () async -> Void = {}

    @State private var contentGoalEditorOpen = false
    @State private var promptOpen = false
    @State private var promptDay: LocalDay?

    @State private var path: [StudyPilotPage] = []
    @State private var freeTimeChoice: Int?
    @State private var sourceID: UUID?
    @State private var topicID: UUID?
    @State private var sourceTitle = ""
    @State private var course = ""
    @State private var pageCount = ""
    @State private var group = StudyCourseGroup.basic
    @State private var topicTitle = ""
    @State private var topicFirst = ""
    @State private var topicLast = ""
    @State private var parentID: UUID?
    @State private var bulkText = ""
    @State private var bulkParentID: UUID?
    @State private var bulkPreview: StudyContentsDraft?

    @State private var bulkPackage: StudyBookDelivery?

    @State private var chapterOpen: TUSChapterRef?

    @State private var bookPackage: TUSBookPackageRef?



    @State private var bulkLink: ClaudeDeliveries.Placement?
    @State private var replaceWith: String?
    @State private var dismissIncoming: String?

    @State private var cleanupRetry: String?

    @State private var formDraft = false

    @State private var assigning: StudyRecordEditTarget?

    @State private var cardAttemptOpen = false


    @AppStorage(TUSPlannedStudy.key) private var plannedText = ""
    @State private var message: String?
    @State private var editing: StudyRecordEditTarget?



    @State private var claudeDeckPreview: ClaudeDeckInput?
    @State private var sourceKind = "Ders notu"

    @State private var questionBook = false
    @Environment(\.plannedStudyMinutes) private var planned
    @Environment(\.unplacedStudyMinutes) private var unplaced
    @Environment(\.studyGoalsByDay) private var dayGoals


    var body: some View {
        withChapterSheet(withSheets(withChanges(screen)))
    }

    private func withChapterSheet<V: View>(_ content: V) -> some View {
        content.sheet(item: $chapterOpen) { ref in
            TUSChapterFillEditor(workspace: workspace, source: ref.source, chapter: ref.id, commit: { commit($0) },
                                 startVideo: { source, chapter in startBook(source, phase: .video, topic: chapter) },
                                 showTimer: { path = [] })
        }
    }

    private func withSheets<V: View>(_ content: V) -> some View {
        content
        .sheet(isPresented: $promptOpen, onDismiss: { promptDay = nil }) { TUSPromptSheet(workspace: workspace, day: promptDay) }
        .task(id: study.promptDay) {
            guard let day = study.promptDay else { return }
            study.promptDay = nil
            promptDay = day
            promptOpen = true
        }
        .sheet(item: $editing) { target in
            let notebook = try? workspace.notebook()
            let open: Set<PilotReviewSubject> = Set((notebook?.scheduled ?? []).map(\.subject))
            let done: Set<PilotReviewSubject> = Set((notebook?.completed ?? []).map(\.approval.subject))
            let count: Int? = workspace.journal.catalog.sources.first(where: { $0.id == target.record.sourceID.rawValue })?.pageCount
            StudyRecordEditForm(record: target.record, openBlocks: open, completedBlocks: done, pageCount: count,
                                journal: workspace.journal) { updated in
                try saveCorrection(expected: target.record, updated: updated)
            }
        }
        .sheet(item: $bookPackage) { package in
            TUSBookPackagePreview(workspace: workspace, package: package, commit: { commit($0) }, finish: onIncomingHandled)
        }
        .sheet(item: $assigning) { target in
            StudyAssignSheet(catalog: workspace.journal.catalog) { source, topic in
                let operation = UUID()
                return study.clockEdit { try $0.assignRecord(target.record.id, source: source, topic: topic, operation: operation) }
            }
        }
        .sheet(item: $claudeDeckPreview) { input in
            CardImportView(workspace: workspace, commit: { commit($0) }, claudeDeck: input,
                           onAdded: { onIncomingHandled(input.id) })
        }
        .alert("TUS", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("Tamam", role: .cancel) { message = nil }
        } message: { Text(message ?? "") }
    }

    private var screen: some View {
        NavigationStack(path: $path) {
            dashboard
                .navigationTitle("TUS")
                .toolbar(.hidden, for: .navigationBar)
                .sidebarOpener()
                #if AYUMI_SHOTS
                .onAppear { ShotRoute.note("tus kök göründü, yol \(path.count)") }
                .onDisappear { ShotRoute.note("tus kök gitti, yol \(path.count)") }
                .task {
                    ShotRoute.note("tus task, istendi \(!ShotRoute.studyOpened)")

                    if !ShotRoute.studyOpened { path = ShotRoute.studyPath }
                }
                .onChange(of: path.count) { old, new in ShotRoute.note("tus yol \(old)→\(new)") }
                #endif
                .navigationDestination(for: StudyPilotPage.self) { page in


                    destination(page).tint(Theme.accent)
                        .environment(\.plannedStudyMinutes, planned)
                        .environment(\.unplacedStudyMinutes, unplaced)
                        .environment(\.studyGoalsByDay, dayGoals)
                        #if AYUMI_SHOTS
                        .onAppear { ShotRoute.studyOpened = true }
                        #endif
                }
        }
    }

    private func withChanges<V: View>(_ content: V) -> some View {
        content
        .onChange(of: sourceID) { _, next in
            if let selected = topicID,
               !workspace.journal.catalog.topics.contains(where: { $0.id == selected && Optional($0.sourceID) == next }) {
                topicID = nil
            }
            parentID = nil
            bulkParentID = nil
            bulkPreview = nil
            bulkPackage = nil
        }
        .onChange(of: bulkParentID) { _, _ in bulkPreview = nil; bulkPackage = nil }
        .onChange(of: hasUnsavedInput, initial: true) { _, open in onUnsavedInput(open) }

        .onChange(of: study.openTimer?.sessionID) { _, id in if id != nil { path.removeAll() } }
        .onChange(of: study.requestedBook, initial: true) { _, id in
            if let id { path = [.book(id)]; study.requestedBook = nil }
        }
        .onChange(of: study.requestedRecord, initial: true) { _, wanted in
            if wanted { path = [.history, .record]; study.requestedRecord = false }
        }
    }


    private var dashboard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(kicker: examKicker, title: "TUS") { menu }
                OtherDeviceTimerBanner()
                StudyClockCard(study: study)
                TUSReviewsLine(workspace: workspace)
                TUSCardsCard(workspace: workspace)
                if !incomingDecks.isEmpty {
                    TUSClaudeDecksCard(decks: incomingDecks, previewing: $claudeDeckPreview, finish: onIncomingHandled)
                }

                if !bookPackages.isEmpty {
                    TUSBookPackagesCard(items: bookPackages, previewing: $bookPackage, finish: onIncomingHandled)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 16)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .refreshable { await refresh() }
        .background(Theme.background)
    }

    private var menu: some View {
        Menu {
            Button("Kitaplarım", systemImage: "books.vertical") { path.append(.library) }
            Button("Tekrarlar", systemImage: "calendar.badge.clock") { path.append(.reviews) }
            Button("Yanlış defteri", systemImage: "exclamationmark.bubble") { path.append(.wrong) }
            Button("Kayıtlar", systemImage: "clock.arrow.circlepath") { path.append(.history) }
            Button("TUS soru promptu", systemImage: "questionmark.bubble") { promptOpen = true }
        } label: {
            Image(systemName: "ellipsis").font(.title3.weight(.semibold)).foregroundStyle(Theme.text).frame(width: 44, height: 44)
        }
        .accessibilityLabel("TUS menüsü")
    }

    @ViewBuilder
    private func destination(_ page: StudyPilotPage) -> some View {
        switch page {
        case .bookOrder, .fill:

            pageList(page).environment(\.editMode, .constant(.active))
        case .plan, .progress, .contentGoal:
            cardPage(page)
        case .roadmap:
            roadmapPage
        case .library:
            TUSLibraryPage(workspace: workspace, action: { bookAction($0) }, go: { path.append($0) }).navigationTitle(page.title)
        case .catalog:
            TUSCatalogPage(workspace: workspace, go: { path.append($0) }).navigationTitle(page.title)
        case .reviews:
            TUSReviewsPage(workspace: workspace, commit: { commit($0) }, start: { startReview($0) }).navigationTitle(page.title)
        case .reviewAdd:
            TUSReviewAddForm(workspace: workspace, commit: { commit($0) }).navigationTitle(page.title)
        case .wrong:
            TUSWrongPage(workspace: workspace, commit: { commit($0) }, defaults: wrongDefaults, onDraft: { formDraft = $0 })
                .navigationTitle(page.title)
        case .history:
            TUSRecordsPage(workspace: workspace, edit: { editing = StudyRecordEditTarget(record: $0) },
                           assign: { assigning = StudyRecordEditTarget(record: $0) }).navigationTitle(page.title)
        case .record:
            TUSManualRecordForm(workspace: workspace, commit: { commit($0) }, onDraft: { formDraft = $0 }, saved: { message = $0 })
                .navigationTitle(page.title).toolbar { keyboardToolbar }
        default:
            pageList(page)
        }
    }


    private var wrongDefaults: (source: UUID?, topic: UUID?) {
        guard let timer = study.openTimer, let binding = workspace.journal.timerBinding(timer.sessionID.rawValue),
              !UnassignedStudy.isUnassigned(binding.source) else { return (nil, nil) }
        return (binding.source, binding.topic)
    }

    @ViewBuilder
    private func cardPageContent(_ page: StudyPilotPage) -> some View {
        switch page {
        case .plan:
            TUSDayPlanCard(workspace: workspace, busy: sessionOpen, activeItemID: activePlannedItemID,
                           freeMinutes: $freeTimeChoice, start: { startPlanned($0) })
        case .progress:
            StudyProgressCard(workspace: workspace, saveStrategy: { value in commit { try $0.setStudyStrategy(value) } })
            todaySummary
        case .contentGoal:
            StudyContentGoalCard(workspace: workspace, busy: sessionOpen,
                                 editorOpen: $contentGoalEditorOpen) { expected, next in
                guard !sessionOpen, workspace.contentGoal == expected else {
                    message = "İçerik hedefi değişti; yeniden aç."
                    return false
                }
                return commit { try $0.setContentGoal(next) }
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func pageList(_ page: StudyPilotPage) -> some View {
        List { Group {
            switch page {
            case .addBook: Section { addBookFields }
            case .addTopic: Section { addTopicFields }
            case .bulk:
                Section { bookPicker }
                Section { bulkContents }
            case .mockExams: TUSMockExamSection(workspace: workspace)
            case .book(let id):
                TUSBookDetail(workspace: workspace, source: id, commit: { commit($0) },
                              openChapter: { chapterOpen = $0 },
                              primary: bookAction(id))
            case .bookInfo(let id):
                TUSBookInfo(workspace: workspace, source: id, commit: { commit($0) }, removed: { title in
                    path = [.library]; message = "“" + title + "” silindi."
                })
            case .bookOrder: TUSBookOrderEditor(workspace: workspace, commit: { commit($0) })


            case .fill: TUSBookOrderEditor(workspace: workspace, commit: { commit($0) })
            case .cards: TUSCardsScreen(workspace: workspace, commit: { commit($0) })
            case .cardStudy:
                TUSCardStudyScreen(workspace: workspace, commit: { commit($0) }, onAttemptOpen: { cardAttemptOpen = $0 })
            case let .cardFree(deck, topic):
                TUSCardStudyScreen(workspace: workspace, commit: { commit($0) }, free: .init(deck: deck, topic: topic), onAttemptOpen: { cardAttemptOpen = $0 })
            case .cardDeck(let id): TUSCardDeckScreen(workspace: workspace, deck: id, commit: { commit($0) })
            default: EmptyView()
            }
        }.listRowBackground(Theme.card) }
        .listStyle(.insetGrouped)
        .themedList()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(pageTitle(page))
        .toolbar { keyboardToolbar }
    }



    private var sessionOpen: Bool { study.openTimer.map { $0.status != .finished } ?? false }

    private var activePlannedItemID: String? {
        guard let timer = study.openTimer, let p = TUSPlannedStudy.read(plannedText), p.session == timer.sessionID.rawValue else { return nil }
        return p.itemID
    }

    @discardableResult
    private func startBook(_ source: UUID, phase: PilotStudyPhase?, topic: UUID?, session: UUID = UUID(), fillFirst: Bool = true) -> Bool {
        if let problem = study.startBook(source: source, phase: phase, topic: topic, session: session, fillFirst: fillFirst) {
            message = problem
            return false
        }
        path.removeAll()
        return true
    }

    private func bookAction(_ id: UUID) -> TUSBookAction {
        if let timer = study.openTimer, timer.status != .finished {
            let title = study.sessionTitle(timer)
            if workspace.journal.timerBinding(timer.sessionID.rawValue)?.source == id {
                return TUSBookAction(title: "Oturuma dön", systemImage: "timer", action: { path.removeAll() })
            }
            return TUSBookAction(title: "", systemImage: "", note: "Açık oturum: " + title + ". Önce onu bitir.", action: nil)
        }
        let day = try? LocalDay(planningDayContaining: Date(), in: .current)
        if let day, let read = TUSBooks.read(workspace, on: day),
           let tour = StudyTourProgress.make(read.facts, shelf: read.shelf, fill: StudyFillProgress.make(read.facts)),
           tour.ready, tour.books.contains(where: { $0.id.rawValue == id }) {
            return TUSBookAction(title: "\(tour.round). tur · Başla", systemImage: "play.fill",
                                 action: { startBook(id, phase: .firstLearning, topic: nil, fillFirst: false) })
        }
        let video = day.flatMap { workspace.fillingPhase(for: RecordID(id), on: $0) } == .video
        let begun = day.flatMap { TUSBooks.read(workspace, on: $0) }?.facts.records.contains { $0.sourceID.rawValue == id } == true
            || video && (day.flatMap { TUSFill.progress(workspace, on: $0) }?.book(RecordID(id))?.fillPercent ?? 0) > 0
        return TUSBookAction(title: begun ? "Devam et" : "Başla", systemImage: "play.fill",
                             action: { startBook(id, phase: nil, topic: nil) })
    }



    private func startPlanned(_ item: StudyDayPlan.Item) {
        guard item.kind.startsTimer, let source = item.source?.rawValue else { return }
        let session = UUID(), topic = item.topic?.rawValue
        guard startBook(source, phase: item.kind.phase, topic: topic, session: session, fillFirst: false) else { return }
        let isReview = item.kind.isReview
        plannedText = TUSPlannedStudy(session: session, itemID: item.id, source: source, topic: topic,
                                      first: item.pages?.first, last: item.pages?.last, isReview: isReview,
                                      reviewID: isReview ? item.entry?.id.rawValue : nil, work: Self.plannedWork(item.kind)).text
    }


    private func startReview(_ approval: PilotReviewApproval) {
        let catalog = workspace.journal.catalog
        var target: (source: UUID, topic: UUID?, first: Int?, last: Int?)?
        switch approval.subject {
        case .source(let id): target = (id, nil, nil, nil)
        case .topic(let id): target = catalog.topics.first { $0.id == id }.map { ($0.sourceID, id, nil, nil) }
        case let .pages(id, first, last): target = (id, nil, first, last)
        case .wrong: target = nil
        }
        guard let target else { return }
        let session = UUID()
        guard startBook(target.source, phase: .review, topic: target.topic, session: session, fillFirst: false) else { return }
        plannedText = TUSPlannedStudy(session: session, itemID: "review-" + approval.id.uuidString, source: target.source, topic: target.topic,
                                      first: target.first, last: target.last, isReview: true, reviewID: approval.id, work: nil).text
    }


    private var hasUnsavedInput: Bool {
        let texts = [sourceTitle, course, pageCount, topicTitle, topicFirst, topicLast, bulkText]
        return texts.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            || bulkPreview != nil || bulkPackage != nil || bookPackage != nil || editing != nil || assigning != nil
            || replaceWith != nil || formDraft || cardAttemptOpen || contentGoalEditorOpen
    }

    @ViewBuilder private var bookPicker: some View {
        Picker("Kitap", selection: $sourceID) {
            Text("Seç").tag(UUID?.none)
            ForEach(workspace.journal.catalog.sources, id: \.id) { Text(TUSBooks.name($0)).tag(Optional($0.id)) }
        }
        .pickerStyle(.menu)
    }

    @ViewBuilder private var addBookFields: some View {
        Picker("Ders", selection: Binding(get: { course }, set: { pickCourse($0) })) {
            Text("Seç").tag("")
            Section("Temel bilimler") { ForEach(TUSCourses.basic, id: \.self) { Text($0).tag($0) } }
            Section("Klinik bilimler") { ForEach(TUSCourses.clinical, id: \.self) { Text($0).tag($0) } }
        }
        .pickerStyle(.menu)
        Picker("Tür", selection: $sourceKind) { ForEach(TUSCourses.kinds, id: \.self) { Text($0).tag($0) } }
            .pickerStyle(.menu)
            .onChange(of: sourceKind) { _, kind in
                if !course.isEmpty { sourceTitle = course + " · " + kind }
                questionBook = kind == TUSCourses.questionKind
            }


        Picker("Kitap türü", selection: $questionBook) {
            Text("Konu kitabı").tag(false)
            Text("Soru kitabı").tag(true)
        }
        .pickerStyle(.menu)
        TextField("Kitabın adı", text: $sourceTitle)
        TextField("Toplam sayfa", text: $pageCount).keyboardType(.numberPad)
        Button("Kaydet", action: addSource).fontWeight(.semibold).disabled(course.isEmpty)
    }

    @ViewBuilder private var addTopicFields: some View {
        bookPicker
        TextField("Konu adı", text: $topicTitle)
        Picker("Üst konu", selection: $parentID) {
            Text("Ana konu").tag(UUID?.none)
            ForEach(outlineRows, id: \.topic.id) { row in Text(outlineName(row)).tag(Optional(row.topic.id)) }
        }
        .pickerStyle(.menu)
        TextField("İlk sayfa", text: $topicFirst).keyboardType(.numberPad)
        TextField("Son sayfa", text: $topicLast).keyboardType(.numberPad)
        Button("Kaydet", action: addTopic).fontWeight(.semibold).disabled(sourceID == nil || topicTitle.isEmpty)
    }


    private func cardPage(_ page: StudyPilotPage) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { cardPageContent(page) }
                .padding(16)
                .frame(maxWidth: 960).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .navigationTitle(page.title)
        .toolbar { keyboardToolbar }
    }

    @ViewBuilder
    private var roadmapPage: some View {
        if let day = try? LocalDay(planningDayContaining: Date(), in: .current),
           let read = TUSBooks.read(workspace, on: day) {
            TUSRoadmapView(facts: read.facts, embedded: true)
        } else {
            Label("Kayıtlar doğrulanamadı.", systemImage: "exclamationmark.triangle")
                .foregroundStyle(Theme.warning)
                .navigationTitle(StudyPilotPage.roadmap.title)
        }
    }


    private var examKicker: String {
        guard let day = try? LocalDay(planningDayContaining: Date(), in: .current),
              let left = TUSExam.daysLeft(from: day), left > 0 else { return "TUS hazırlığı" }
        return "TUS'a " + (TUSExam.isExact ? "" : "~") + String(left) + " gün"
    }


    @ToolbarContentBuilder private var keyboardToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("Bitti") {
                _ = UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
            .fontWeight(.semibold)
        }
    }


    private func pageTitle(_ page: StudyPilotPage) -> String {
        if case .book(let id) = page, let s = workspace.journal.catalog.sources.first(where: { $0.id == id }) { return s.title }
        return page.title
    }

    private var todaySummary: some View {
        StudyDailyActivityCard(workspace: workspace)
    }




    private static func plannedWork(_ kind: StudyDayPlan.Kind) -> String? {
        switch kind {
        case .video: return "video"
        case let .questions(_, count): return "soru:" + String(count)
        default: return nil
        }
    }

    @discardableResult
    private func commit(_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool {
        do {
            var current = workspace
            _ = try PilotStudyTransaction.apply(to: &current, mutate: change,
                                                persist: { try persist(workspace, $0) })
            return true
        } catch {
            message = Self.failureText(error)
            return false
        }
    }

    private func saveCorrection(expected: StudyWorkRecord, updated: StudyWorkRecord) throws {
        guard expected != updated else { return }
        let event = PilotStudyEvent(operation: UUID(), mutation: .replace(expected: PilotStudyRecord(expected), updated: PilotStudyRecord(updated)))
        var current = workspace
        _ = try PilotStudyTransaction.apply(to: &current, mutate: { try $0.appendStudy(event) },
                                            persist: { try persist(workspace, $0) })
    }

    private func pickCourse(_ value: String) {
        course = value
        group = TUSCourses.group(of: value)
        sourceTitle = value + " · " + sourceKind
    }
    private var outlineRows: [StudyCatalog.OutlineRow] {
        guard let sourceID else { return [] }
        return workspace.journal.catalog.outline(sourceID: sourceID)
    }
    private func outlineName(_ row: StudyCatalog.OutlineRow) -> String {
        String(repeating: "    ", count: row.depth) + (row.depth > 0 ? "↳ " : "") + row.topic.title
    }
    @ViewBuilder private var bulkContents: some View {
        Text("Her satıra bir başlık yaz. Alt başlıkları içeriden başlat. Sayfa aralığı satır sonuna: 10-24")
            .font(.caption).foregroundStyle(Theme.muted)
        Picker("Nereye", selection: $bulkParentID) {
            Text("Kitabın ana konuları").tag(UUID?.none)
            ForEach(outlineRows, id: \.topic.id) { row in Text(outlineName(row)).tag(Optional(row.topic.id)) }
        }
        ForEach(bulkIncoming, id: \.id) { item in
            VStack(alignment: .leading, spacing: 4) {
                Text("Claude'dan gelen" + (item.book.isEmpty ? "" : ": " + item.book)).font(.subheadline.weight(.semibold))
                if let sourceID {
                    if ClaudeDeliveries.bookMatches(sent: item.book, title: displaySource(sourceID)) {
                        Text("Seçili kitap: \(displaySource(sourceID)). Önizlemeyi sen görüp onaylarsın.")
                            .font(.caption).foregroundStyle(Theme.muted)
                    } else {
                        Text("Seçili kitap (\(displaySource(sourceID))) Claude'un yazdığıyla uyuşmuyor. Yine de ekleyebilirsin, ama bu içindekiler gelen kutusunda kalır; işin bitince \"Yoksay\" ile kaldır.")
                            .font(.caption).foregroundStyle(Theme.warning)
                    }
                } else {
                    Text("Önce hangi kitaba ekleneceğini seç.").font(.caption).foregroundStyle(Theme.warning)
                }
                HStack {
                    Button("Kutuya koy") {
                        if bulkText.isEmpty || bulkText == item.text { putInBox(item.id) } else { replaceWith = item.id }
                    }
                    .buttonStyle(.bordered).disabled(sourceID == nil)
                    Button("Yoksay", role: .destructive) { dismissIncoming = item.id }
                        .buttonStyle(.borderless)
                }
            }
        }
        .confirmationDialog("Kutudaki yazının yerine geçsin mi?", isPresented: Binding(get: { replaceWith != nil }, set: { if !$0 { replaceWith = nil } }),
                            titleVisibility: .visible) {
            Button("Kutudakini sil, Claude'unkini koy", role: .destructive) { if let id = replaceWith { putInBox(id) }; replaceWith = nil }
            Button("Vazgeç", role: .cancel) { replaceWith = nil }
        } message: { Text("Kutuda henüz eklenmemiş bir yazı var.") }
        .confirmationDialog("Claude'un gönderdiğini yoksay?", isPresented: Binding(get: { dismissIncoming != nil }, set: { if !$0 { dismissIncoming = nil } }),
                            titleVisibility: .visible) {
            Button("Yoksay", role: .destructive) { if let id = dismissIncoming { _ = onIncomingHandled(id) }; dismissIncoming = nil }
            Button("Vazgeç", role: .cancel) { dismissIncoming = nil }
        } message: { Text("Bu içindekiler gelen kutusundan silinir; Claude'dan yeniden istemen gerekir.") }
        if let id = cleanupRetry {
            Button("Gelen kutusunu temizle (eklenenler zaten kitapta)") {
                if onIncomingHandled(id) { cleanupRetry = nil }
            }
            .buttonStyle(.bordered)
        }
        TextEditor(text: $bulkText).frame(minHeight: 140)
            .onChange(of: bulkText) { old, new in
                bulkPreview = nil; bulkPackage = nil

                if new.count > old.count + 20 { previewBulk() }
            }
        Button("Önizle") { previewBulk() }.disabled(bulkText.isEmpty || sourceID == nil && !StudyBookDelivery.namesBook(bulkText))
        if let draft = bulkPreview {
            Text("Hedef: " + bulkTargetName(draft)).font(.caption.weight(.semibold))
            ForEach(draft.rows, id: \.line) { row in
                Text(String(repeating: "    ", count: row.depth) + row.title
                     + (row.firstPage.map { f in " · \(f)–\(row.lastPage ?? f)" } ?? ""))
                    .font(.callout)
            }
            ForEach(Array(draft.problems.enumerated()), id: \.offset) { _, problem in
                Text(Self.problemText(problem)).foregroundStyle(Theme.warning).font(.caption)
            }
            if !draft.overlapWarnings.isEmpty {
                Text("Bazı kardeş aralıkları çakışıyor (satır \(draft.overlapWarnings.map(String.init).joined(separator: ", "))); hiçbiri silinmez.")
                    .font(.caption).foregroundStyle(Theme.warning)
            }
            Button("Hepsini ekle (\(draft.rows.count))") { applyBulk(draft) }
                .buttonStyle(ThemePrimaryButtonStyle()).disabled(!draft.canApply)
            Button("Vazgeç", role: .cancel) { bulkPreview = nil }
        }
        if let package = bulkPackage {
            Text("Hedef: " + package.targetTitle(in: workspace.journal.catalog)).font(.caption.weight(.semibold))
            ForEach(package.bookLines, id: \.self) { Text($0).font(.callout) }
            ForEach(package.rows, id: \.line) { row in
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(repeating: "    ", count: row.depth) + row.title
                         + (row.firstPage.map { f in " · \(f)–\(row.lastPage ?? f)" } ?? ""))
                        .font(.callout)
                    if !row.detail.isEmpty {
                        Text(String(repeating: "    ", count: row.depth) + row.detail).font(.caption).foregroundStyle(Theme.muted)
                    }
                }
            }
            ForEach(package.problems, id: \.self) { Text($0).foregroundStyle(Theme.warning).font(.caption) }
            ForEach(package.warnings, id: \.self) { Text($0).foregroundStyle(Theme.warning).font(.caption) }
            Button(package.mode == .update ? "Güncelle" : "Hepsini ekle (\(package.rows.count))") { applyBulkPackage(package) }
                .buttonStyle(ThemePrimaryButtonStyle()).disabled(!package.canApply)
            Button("Vazgeç", role: .cancel) { bulkPackage = nil }
        }
    }
    private static func problemText(_ problem: StudyContentsDraft.Problem) -> String {
        switch problem {
        case .empty: return "Eklenecek satır yok."
        case .firstLineIndented(let l): return "Satır \(l): ilk satır içeriden başlayamaz."
        case .skippedLevel(let l): return "Satır \(l): üst başlığı yok (bir kademeden fazla içeride)."
        case .ambiguousIndent(let l): return "Satır \(l): girinti üstteki hiçbir seviyeyle eşleşmiyor."
        case .emptyTitle(let l): return "Satır \(l): başlık boş."
        case .invalidPages(let l): return "Satır \(l): sayfa aralığı geçersiz."
        case let .outsideBook(l, n): return "Satır \(l): kitap \(n) sayfa; aralık dışında."
        case .outsideParent(let l): return "Satır \(l): sayfa aralığı üst başlığın dışında."
        case let .duplicateInPaste(l, t): return "Satır \(l): \"\(t)\" aynı yerde iki kez yazılmış."
        case let .alreadyExists(l, t): return "Satır \(l): \"\(t)\" zaten var."
        }
    }
    private func bulkTargetName(_ draft: StudyContentsDraft) -> String {
        let catalog = workspace.journal.catalog
        if let parent = draft.parentID, let path = catalog.fullPath(topicID: parent) { return path }
        return displaySource(draft.sourceID) + " › ana konular"
    }
    private func previewBulk() {

        if StudyBookDelivery.hasExtras(bulkText), let day = try? LocalDay(planningDayContaining: Date(), in: .current) {
            bulkPreview = nil
            bulkPackage = StudyBookDelivery.parse(bulkText, workspace: workspace, today: day, selected: sourceID,
                                                  parent: bulkParentID, groupOf: TUSCourses.group(of:))
            return
        }
        bulkPackage = nil
        guard let sourceID else { return }
        bulkPreview = StudyContentsDraft.parse(bulkText, sourceID: sourceID, parentID: bulkParentID, in: workspace.journal.catalog)
    }

    private func applyBulkPackage(_ package: StudyBookDelivery) {
        let text = bulkText, name = package.targetTitle(in: workspace.journal.catalog)
        guard let day = try? LocalDay(planningDayContaining: Date(), in: .current) else { return }
        if commit({ try package.apply(to: &$0, today: day, groupOf: TUSCourses.group(of:)) }) {
            bulkText = ""; bulkPackage = nil
            if let link = bulkLink, let source = sourceID, link.releases(addedText: text, source: source, parent: bulkParentID),
               !onIncomingHandled(link.id) {
                cleanupRetry = link.id
                message = "Eklendi. Gelen kutusu temizlenemedi; aşağıdan tekrar dene."
            } else {
                message = (package.mode == .update ? "Güncellendi: " : "Eklendi: ") + name
            }
            bulkLink = nil
        } else {
            bulkPackage = nil
        }
    }

    private var bulkIncoming: [(id: String, book: String, text: String)] {
        incoming.filter { !StudyBookDelivery.namesBook($0.text) }
    }

    private var bookPackages: [(id: String, book: String, text: String)] {
        incoming.filter { StudyBookDelivery.namesBook($0.text) }
    }
    private func putInBox(_ id: String) {
        guard let sourceID, let item = incoming.first(where: { $0.id == id }) else { return }
        bulkText = item.text
        bulkPreview = nil
        bulkLink = .init(id: id, text: item.text, source: sourceID, parent: bulkParentID,
                         verified: ClaudeDeliveries.bookMatches(sent: item.book, title: displaySource(sourceID)))
    }
    private func applyBulk(_ draft: StudyContentsDraft) {
        let draftText = bulkText
        guard draft.sourceID == sourceID, draft.parentID == bulkParentID else {
            message = "Hedef değişti; önizlemeyi yenile. Hiçbir şey yazılmadı."; bulkPreview = nil; return
        }
        do {
            let catalog = try draft.applied(to: workspace.journal.catalog)
            if commit({ try $0.updateCatalog(catalog) }) {
                bulkText = ""; bulkPreview = nil


                if let link = bulkLink, link.releases(addedText: draftText, source: draft.sourceID, parent: draft.parentID),
                   !onIncomingHandled(link.id) {

                    cleanupRetry = link.id
                    message = "İçindekiler eklendi. Gelen kutusu temizlenemedi; aşağıdan tekrar dene."
                }
                bulkLink = nil
            }
        } catch { message = "İçindekiler değişti ya da hata var; önizlemeyi yenile. Hiçbir şey yazılmadı."; bulkPreview = nil }
    }
    private func addSource() {
        if sourceTitle.trimmingCharacters(in: .whitespaces).isEmpty, !course.isEmpty { sourceTitle = course + " · " + sourceKind }
        if let count = try? number(pageCount), count < 1 || count > TUSBookInfo.maximumPages {
            message = "Toplam sayfa 1 ile " + String(TUSBookInfo.maximumPages) + " arasında olmalı; bilmiyorsan boş bırak."
            return
        }
        do {
            let item = StudySourceDraft(id: UUID(), title: sourceTitle, course: course, group: group, pageCount: try number(pageCount))


            _ = try StudyCatalog(sources: workspace.journal.catalog.sources + [item], topics: workspace.journal.catalog.topics)
            let questions = questionBook
            if commit({ try $0.addBook(item, questionBook: questions) }) {
                sourceID = item.id; sourceTitle = ""; course = ""; pageCount = ""

                message = "“" + item.title + "” eklendi."
            }
        } catch { message = "Kaynak adı, ders ve sayfa sayısını kontrol et." }
    }
    private func addTopic() {
        guard let sourceID else { return }
        do {
            let item = StudyTopicDraft(id: UUID(), sourceID: sourceID, parentID: parentID, title: topicTitle,
                                      firstPage: try number(topicFirst), lastPage: try number(topicLast))
            let catalog = try StudyCatalog(sources: workspace.journal.catalog.sources, topics: workspace.journal.catalog.topics + [item])
            if commit({ try $0.updateCatalog(catalog) }) { topicID = item.id; topicTitle = ""; topicFirst = ""; topicLast = "" }
        } catch { message = "Konu adını ve sayfa aralığını kontrol et." }
    }
    private enum InputError: Error { case incomplete }
    private func number(_ text: String) throws -> Int? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        guard let value = Int(t), value >= 0 else { throw InputError.incomplete }
        return value
    }
    private func displaySource(_ id: UUID) -> String {
        workspace.journal.catalog.sources.first(where: { $0.id == id })?.title ?? "Kaynak bulunamadı"
    }
}

enum StudyPilotPage: Hashable {

    case library, reviews, wrong, history



    case catalog, addBook, addTopic, bulk, bookOrder, fill, plan, book(UUID), bookInfo(UUID)
    case roadmap, contentGoal, progress
    case reviewAdd, record, mockExams

    case cards, cardStudy, cardDeck(UUID), cardFree(deck: UUID?, topic: UUID?)

    var title: String {
        switch self {
        case .library: return "Kitaplarım"
        case .reviews: return "Tekrarlar"
        case .wrong: return "Yanlış defteri"
        case .history: return "Kayıtlar"
        case .catalog: return "Kaynaklar ve konular"
        case .addBook: return "Kitap ekle"
        case .addTopic: return "Konu ekle"
        case .bulk: return "Toplu konu ekle"
        case .bookOrder: return "Kitap sırası"
        case .fill: return "Kitap sırası"
        case .plan: return "Çalışma önerisi"
        case .book: return "Kitap"
        case .bookInfo: return "Kitap bilgileri"
        case .reviewAdd: return "Tekrar ekle"
        case .record: return "Çalışma kaydı"
        case .mockExams: return "Denemeler"
        case .roadmap: return "Turlar"
        case .contentGoal: return "İçerik hedefi"
        case .progress: return "Sınav ve süre hedefi"
        case .cards: return "Kartlar"
        case .cardStudy: return "Bugünkü kartlar"
        case .cardDeck: return "Deste"
        case .cardFree: return "Kart çalış"
        }
    }
}

private struct StudyRecordEditTarget: Identifiable {
    let record: StudyWorkRecord
    var id: UUID { record.id.rawValue }
}

@MainActor
private struct StudyRecordEditForm: View {
    let record: StudyWorkRecord

    var openBlocks: Set<PilotReviewSubject> = []

    var completedBlocks: Set<PilotReviewSubject> = []

    var pageCount: Int? = nil
    let journal: PilotStudyJournal
    let save: (StudyWorkRecord) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var minutes: String
    @State private var first: String
    @State private var last: String
    @State private var correct: String
    @State private var incorrect: String
    @State private var blank: String
    @State private var recall: Int
    @State private var note: String
    @State private var message: String?

    init(record: StudyWorkRecord, openBlocks: Set<PilotReviewSubject> = [],
         completedBlocks: Set<PilotReviewSubject> = [], pageCount: Int? = nil,
         journal: PilotStudyJournal, save: @escaping (StudyWorkRecord) throws -> Void) {
        self.record = record
        self.openBlocks = openBlocks
        self.completedBlocks = completedBlocks
        self.pageCount = pageCount
        self.journal = journal
        self.save = save
        _minutes = State(initialValue: Self.minutes(of: record))
        _first = State(initialValue: record.pages.map { String($0.first) } ?? "")
        _last = State(initialValue: record.pages.map { String($0.last) } ?? "")
        _correct = State(initialValue: record.questions.map { String($0.correct) } ?? "")
        _incorrect = State(initialValue: record.questions.map { String($0.incorrect) } ?? "")
        _blank = State(initialValue: record.questions.map { String($0.blank) } ?? "")
        _recall = State(initialValue: record.recall?.rawValue ?? 0)
        _note = State(initialValue: record.note)
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                if StudyRecordCorrection.canChangeTime(record, in: journal) {
                    LabeledContent("Süre (dakika)") {
                        TextField("Dakika", text: $minutes).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    Text("Gün, kaynak ve konu korunur. Süreyi elle girdiğin için düzeltebilirsin; 0 yazarsan toplama girmez.")
                        .font(.caption).foregroundStyle(Theme.muted)
                } else {
                    Text("Gün, kaynak, konu ve doğrulanmış süre korunur.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                TextField("Gerçek ilk sayfa", text: $first).keyboardType(.numberPad)
                TextField("Gerçek son sayfa", text: $last).keyboardType(.numberPad)
                if let preview = pagePreview {
                    Label(preview, systemImage: "info.circle")
                        .font(.caption).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                TextField("Doğru", text: $correct).keyboardType(.numberPad)
                TextField("Yanlış", text: $incorrect).keyboardType(.numberPad)
                TextField("Boş", text: $blank).keyboardType(.numberPad)
                Picker("Kapalı kitap: bu konuda nasılsın?", selection: $recall) {
                    Text(RecallWords.skip).tag(0)
                    ForEach(1...5, id: \.self) { Text(RecallWords.text($0)).tag($0) }
                }
                TextField("Not", text: $note, axis: .vertical)
                Button("Düzeltmeyi kaydet", action: submit).buttonStyle(ThemePrimaryButtonStyle())
                Button("Vazgeç", role: .cancel) { dismiss() }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Kaydı düzenle")
            .alert("Kayıt", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("Tamam", role: .cancel) { message = nil }
            } message: { Text(message ?? "") }
        }
    }

    private static func minutes(of record: StudyWorkRecord) -> String {
        record.totalSeconds.map { String(Int(($0 / 60).rounded())) } ?? ""
    }

    private enum InputError: Error { case invalid }
    private func number(_ text: String) throws -> Int? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        guard let value = Int(t), value >= 0 else { throw InputError.invalid }
        return value
    }



    private var pagePreview: String? {
        StudyPageEditPreview.text(old: record.pages,
                                  candidate: StudyPageEditPreview.candidate(first: first, last: last, pageCount: pageCount),
                                  source: record.sourceID.rawValue, open: openBlocks, completed: completedBlocks)
    }

    private func submit() {
        do {

            let pages: PageSpan?
            switch StudyPageEditPreview.candidate(first: first, last: last, pageCount: pageCount) {
            case .cleared: pages = nil
            case .span(let span): pages = span
            case .invalid, .outsideSource: throw InputError.invalid
            }
            let questions: QuestionResult?
            switch (try number(correct), try number(incorrect), try number(blank)) {
            case (nil, nil, nil): questions = nil
            case let (a?, b?, c?): questions = try QuestionResult(correct: a, incorrect: b, blank: c)
            default: throw InputError.invalid
            }

            var timed = record
            if StudyRecordCorrection.canChangeTime(record, in: journal), minutes != Self.minutes(of: record) {
                guard let value = try number(minutes) else { throw InputError.invalid }
                timed = try StudyRecordCorrection.changingTime(record, minutes: value, in: journal)
            }
            let updated = try StudyRecordCorrection.updating(timed, pages: pages, questions: questions,
                recall: RecallRating(rawValue: recall), note: note)
            try save(updated)
            dismiss()
        } catch {
            message = "Düzeltme doğrulanamadı. Alanları ve güncel kayıt durumunu kontrol et; gerekirse yeniden aç."
        }
    }
}







struct TUSFillAsk: Identifiable, Equatable {
    let source: UUID
    let chapter: UUID?
    let title: String
    var id: UUID { chapter ?? source }
}

struct TUSPlannedStudy: Codable, Equatable {
    static let key = "tus.plannedStudy"
    let session: UUID
    let itemID: String
    let source: UUID
    let topic: UUID?
    let first: Int?
    let last: Int?
    let isReview: Bool

    let reviewID: UUID?

    var work: String? = nil

    static func read(_ text: String) -> TUSPlannedStudy? {
        guard !text.isEmpty else { return nil }
        return try? JSONDecoder().decode(TUSPlannedStudy.self, from: Data(text.utf8))
    }

    var text: String {
        (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

extension StudyPilotView {

    static func failureText(_ error: Error) -> String {
        switch error {
        case let e as PilotStudyOwnerError:
            switch e {
            case .staleWorkspace, .changedOnDisk:
                return "Kayıtlar başka bir yerde değişti (örneğin öbür cihazda). Ekranı kapatıp yeniden aç, sonra tekrar dene."
            case .unsupportedSchema:
                return "Bu çalışma dosyası bu sürümle açılamıyor. Uygulamayı güncelle."
            }
        case let e as PilotStudyError:
            switch e {
            case .unknownSource: return "Kitap bulunamadı. Hiçbir şey kaydedilmedi."
            case .unknownTopic: return "Konu bu kitapta bulunamadı. Hiçbir şey kaydedilmedi."
            case .invalidPageRange: return "Sayfa aralığı kitabın sayfa sayısını aşıyor."
            case .timerBindingMismatch: return "Kayıt, sayacın kitabıyla uyuşmuyor. Hiçbir şey kaydedilmedi."
            case .invalidClock: return "Saat okunamadı; tekrar dene."
            case .sessionAlreadySaved: return "Bu oturum zaten kaydedilmiş; kaydı Geçmiş'ten düzeltebilirsin."
            default: return "Bu işlem zaten yapılmış ya da kayıtlarla çelişiyor. Ekranı yenileyip tekrar dene."
            }
        case let e as SessionCoordinatorError:
            switch e {
            case .activeSessionExists: return "Açık bir sayacın var; önce onu bitirip kaydet."
            default: return "Sayaç bu işlemi kabul etmedi. Ekranı yenileyip tekrar dene."
            }
        case is StudyTimerError:
            return "Sayaç bu işlemi kabul etmedi. Gerekirse belirsiz süreyi onayla, sonra tekrar dene."
        case is StudyRecordError:
            return "Kayıt eksik ya da sayaç henüz kayda hazır değil. Alanları kontrol et."
        case is PilotNotebookError:
            return "Tekrar listesi bu değişikliği kabul etmedi; tekrar zaten tamamlanmış ya da değişmiş olabilir."
        case is StudyCatalogError:
            return "Kitap ya da konu bilgileri geçerli değil. Ad, ders ve sayfa aralıklarını kontrol et."
        case let e as StudyBookRemovalError:
            switch e {
            case .inUse: return "Bu kitapta kaydın var (çalışma, izlenen video, tekrar ya da yanlış), o yüzden silinmez."
            case .unknownBook: return "Kitap bulunamadı; zaten silinmiş olabilir."
            }
        case is PilotBookPlan.Problem:
            return "Kitap sırası kaydedilemedi: bir kitap bulunamadı ya da iki kez yazılmış."
        default:
            return "Kaydedilemedi; tekrar dene."
        }
    }
}


enum RecallWords {

    static func short(_ value: Int) -> String {
        switch value {
        case 1: return "Hiç"
        case 2: return "Zayıf"
        case 3: return "Orta"
        case 4: return "İyi"
        case 5: return "Çok iyi"
        default: return skip
        }
    }
    static let skip = "Söylemeyeyim"
    static func text(_ value: Int) -> String {
        switch value {
        case 1: return "Hiç hatırlamıyorum"
        case 2: return "Zayıf, çok eksik"
        case 3: return "Orta"
        case 4: return "İyi"
        case 5: return "Çok iyi, özgüvenliyim"
        default: return skip
        }
    }
}
