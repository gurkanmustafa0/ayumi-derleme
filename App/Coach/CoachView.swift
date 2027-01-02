import SwiftUI
import Network
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#endif
#if canImport(PhotosUI)
import PhotosUI
#endif
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif

struct CoachView: View {
    @Bindable var model: CoachScreenModel

    let profile: ProfileScreenModel

    let context: () -> CoachContext

    var chartRecords: (CoachVisual.Request) -> CoachVisual.Chart? = { _ in nil }

    let accept: (CoachSuggestion, UUID, Date) -> Bool


    let addMeal: (CoachMeal, UUID) -> Bool


    var recipeMealLine: (CoachMeal) -> String? = { _ in nil }

    var proposeDay: (DayIntent, Date, String) -> TodayScreenModel.DayProposal? = { _, _, _ in nil }
    var wakeProposal: (DayIntent, Date, String) -> WakeRecordConfirmation? = { _, _, _ in nil }
    var confirmWake: (WakeRecordConfirmation) -> TodayScreenModel.WakeTap = { _ in .notWritten }

    var confirmDay: (TodayScreenModel.DayProposal) -> Bool = { _ in false }

    var dayMessage: () -> String? = { nil }


    var learn: (String, String?, UUID, Date) -> CoachNoteOutcome = { _, _, _, _ in .notKept }

    var forget: (UUID) -> Bool = { _ in false }


    var runner: CoachLineRunner = .unavailable

    var undo: CoachUndo? = nil

    var link: ClaudeLink? = nil


    var openSchedule: ([String]) -> Bool = { _ in false }

    var weeklyReport: () -> WeeklyReport? = { nil }

    var weeklySections: (Bool) -> [WeeklyReview.Section] = { _ in [] }

    var recovery: (Bool) -> RecoveryCard? = { _ in nil }
    @State private var asksRecovery = false

    var learned: () -> AnyView = { AnyView(EmptyView()) }
    var newLessons: () -> Int = { 0 }
    @State private var showLearned = false
    @State private var waitingLessons = 0
    @AppStorage("coach.lessons.seen") private var lessonsSeen = ""
    @State private var showWeekly = false

    var brief: () -> (day: String, brief: CoachBriefing.Brief)? = { nil }


    var checkIn: () -> CoachScreenModel.CheckIn? = { nil }

    var learnedSent: () -> String? = { nil }
    var learnedWithdrawn: () -> String? = { nil }

    var look: () -> CoachLook.Source? = { nil }
    var eventQuestion: () -> AnyView = { AnyView(EmptyView()) }

    @State private var tapID = UUID()
    @State private var drafts = CoachScreenModel.ComposerDrafts()
    private var draft: String {
        get { drafts[model.chats.currentID] }
        nonmutating set { drafts[model.chats.currentID] = newValue }
    }

    private var chatDraft: Binding<String> {
        let chat = model.chats.currentID
        return Binding(get: { drafts[chat] }, set: { value in
            if model.chats.currentID == chat { drafts[chat] = value }
        })
    }
    @State private var discardDetached: UUID?
    @State private var detachedText: CoachScreenModel.DetachedText?
    @State private var showSettings = false
    @State private var showMemory = false
    @State private var showChats = false

    @State private var readReplyID: UUID?
    @State private var pickPhoto = false
    @Environment(\.scenePhase) private var coachPhase

    @MainActor private func observeQueuePath() async {
        guard !model.isRehearsal, !Task.isCancelled else { return }
        model.updateQueuePath(.checking)
        guard coachPhase == .active else { return }
        let monitor = NWPathMonitor()
        let (changes, sink) = AsyncStream<Bool>.makeStream(bufferingPolicy: .bufferingNewest(1))
        monitor.pathUpdateHandler = { path in
            _ = sink.yield(path.status == .satisfied)
        }
        monitor.start(queue: DispatchQueue(label: "ayumi.coach.path"))
        defer { monitor.cancel(); sink.finish() }
        for await available in changes {
            guard !Task.isCancelled, coachPhase == .active else { break }
            model.updateQueuePath(available ? .available : .offline)
        }
    }

    @Environment(\.appSettings) private var appSettings
    @FocusState private var typing: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #if canImport(PhotosUI) && canImport(UIKit)
    @State private var pickerChat: UUID?
    @State private var photoLoad: Task<Void, Never>?
    @State private var photoItem: PhotosPickerItem?
    @State private var photoThumb: UIImage?
    #endif
    @State private var selection = CoachScreenModel.PhotoSelection()
    @State private var photo: ClaudeRequest.ImageData?
    @State private var photoProblem: String?

    @State private var photoNote: String?
    @State private var pickSchedule = false
    @State private var scheduleProblem: String?
    #if canImport(PDFKit) && canImport(UIKit)

    @State private var scannedPDF: SchedulePDF.Read?
    #endif

    @State private var schedulePage = false

    var body: some View {
        NavigationStack {
            chatPresentation
                .onAppear { prepareChat() }


                .task { _ = await model.checkDevice(store: CoachVault.RehearsalStore()) }
                .task(id: coachPhase) { await observeQueuePath() }
                .onDisappear { model.updateQueuePath(.checking) }
                .onChange(of: model.chats.deletedConversations) { _, deleted in drafts.discard(deleted) }
                .onChange(of: model.chats.currentID) { _, _ in
                    tapID = UUID()
                }
                .onChange(of: coachPhase) { _, phase in
                    if phase != .active { model.updateQueuePath(.checking) }
                    else if model.awaitingProfile { model.bringBackKeptReplies() }
                }
                .onChange(of: model.preparedPrompt, initial: true) { _, _ in
                    insertPreparedPrompt()
                }
        }
    }

    private func configureProfileAccess() {
        model.preparationProfile = { [profile] in profile.currentCoachSnapshot() }
        model.currentProfile = { [profile] in profile.currentCoachLines() }
        model.chatLearningAllowed = { [profile] in profile.chatLearningAllowed() }
    }

    private func prepareChat() {
        configureProfileAccess()
        model.liveContext = context
        model.chartRecords = chartRecords
        model.checkIn = checkIn
        model.learnedSent = learnedSent
        model.learnedWithdrawn = learnedWithdrawn
        model.lookSource = look
        model.learn = learn
        model.runner = runner
        undo?.bindLive(coach: model, link: link)
        if !model.isRehearsal { model.undo = undo }
        model.bringBackKeptReplies()
        if model.isRehearsal { model.sendNextQueued() }
        else { model.startCheckIn(typing: !chatDraft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
    }



    private func insertPreparedPrompt() {
        configureProfileAccess()

        if let text = model.consumePreparedPrompt(context: context) {
            draft = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? text : draft + "\n" + text
        }
    }

    private var chatPresentation: some View {
        chatWithSettings
            .sheet(isPresented: $showMemory) {
                NavigationStack {
                    ProfileView(model: profile).toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Kapat") { showMemory = false } }
                    }
                }
            }
            .sheet(isPresented: $showWeekly) { weeklySheet }
            .sheet(item: $model.pending, onDismiss: { model.sendNextQueued() }) { item in
                CoachSendPreview(model: model, item: item)
                    .interactiveDismissDisabled()
            }
            .sheet(isPresented: $showChats, onDismiss: { model.sendNextQueued() }) { CoachChatList(model: model) }
            .onChange(of: model.showSettingsRequested, initial: true) { _, asked in
                if asked { model.showSettingsRequested = false; showSettings = true }
            }
    }

    private var chatWithSettings: some View {
        chatNavigation
            .sheet(isPresented: $showSettings) { CoachSettingsSheet(model: model, link: link) }
            .onChange(of: showSettings) { _, open in
                if !open { model.sendNextQueued() }
            }
            .onChange(of: model.detachedReplyIDs) { _, ids in
                if let selected = detachedText, !ids.contains(selected.id) { detachedText = nil }
            }
            .sheet(item: $detachedText) { reply in detachedReplySheet(reply) }
    }

    private func detachedReplySheet(_ reply: CoachScreenModel.DetachedText) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Bu yanıt yalnızca bu cihazda. Bu ekrandan yeni bir işlem yapılmaz.")
                        .foregroundStyle(.secondary).font(.footnote)
                    Text(verbatim: reply.text).textSelection(.enabled)
                    Button("Kayıtlı yanıtı sil", role: .destructive) {
                        model.removeDetachedText(reply.id)
                        if model.detachedReplyIDs.contains(reply.id) {
                            model.chatNotice = "Kayıtlı yanıt silinemedi. Güncel sohbet penceresini kontrol et."
                            if model.detachedText(reply.id)?.text != reply.text { detachedText = nil }
                        }
                    }
                    if let notice = model.chatNotice, notice.hasPrefix("Kayıtlı yanıt silinemedi") {
                        Text(notice).font(.footnote).foregroundStyle(Theme.warning)
                    }
                }.padding()
            }
            .onChange(of: coachPhase) { _, phase in
                if phase == .active, model.detachedText(reply.id)?.text != reply.text { detachedText = nil }
            }
            .navigationTitle("Kayıtlı yanıt")
            .toolbar { Button("Kapat") { detachedText = nil } }
        }
    }

    private var chatNavigation: some View {
        ScrollViewReader { proxy in
            chatScroll(proxy)
        }
        .safeAreaInset(edge: .bottom) { inputBar }
        .navigationTitle("Koç")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { chatToolbar }
    }

    @ToolbarContentBuilder private var chatToolbar: some ToolbarContent {

        ToolbarItem(placement: .primaryAction) {
            Button { model.newChat() } label: { Label("Yeni sohbet", systemImage: "square.and.pencil") }
                .disabled(!model.canStartNewChat)
        }
        ToolbarItem(placement: .primaryAction) {
            Button { showChats = true } label: { Label("Sohbetler", systemImage: "list.bullet") }
                .disabled(!model.canSwitchChats)
        }
        ToolbarItem(placement: .secondaryAction) {
            Button { showWeekly = true } label: { Label("Haftalık toplantı", systemImage: "calendar") }
        }
        ToolbarItem(placement: .secondaryAction) {
            Button { showSettings = true } label: { Label("Yapay zekâ ayarları", systemImage: "cpu") }
        }
        if let appSettings {
            ToolbarItem(placement: .secondaryAction) {
                Button { appSettings.open(nil) } label: { Label("Uygulama ayarları", systemImage: "slider.horizontal.3") }
            }
        }
        ToolbarItem(placement: .secondaryAction) {
            Menu("Sohbet konuları") {
                ForEach([CoachTask.morningPlan, .weeklyComment], id: \.self) { task in
                    Button(task.title) { sendQuickTask(task) }.disabled(model.isSending)
                }
            }
        }
        ToolbarItem(placement: .secondaryAction) {
            Button { showMemory = true } label: { Label("Koç beni nasıl tanıyor?", systemImage: "person.text.rectangle") }
        }
        ToolbarItem(placement: .secondaryAction) {
            Button("Bu sohbeti sil", role: .destructive) { model.clear() }
                .disabled(!model.canSwitchChats || !model.runningCards.isEmpty ||
                          (model.bubbles.isEmpty && model.chats.current?.hasSyncContent != true))
        }
    }

    private func chatScroll(_ proxy: ScrollViewProxy) -> some View {
        ScrollView { chatContent }
        .background(Theme.background)
        .scrollDismissesKeyboard(.interactively)



        .simultaneousGesture(TapGesture().onEnded { if typing { typing = false } })




        .onChange(of: model.bubbles.last?.id) { _, id in
            guard let id, let last = model.bubbles.last, last.id == id else { return }

            if last.id == readReplyID { readReplyID = nil; return }
            withAnimation { if last.fromCoach { proxy.scrollTo(last.id, anchor: .top) } else { proxy.scrollTo("son", anchor: .bottom) } }
        }


        .onChange(of: model.visibleStreamID) { _, id in
            guard let id else { return }
            readReplyID = id
            withAnimation { proxy.scrollTo("yazilan", anchor: .top) }
        }
        .onChange(of: model.outbox.items.count) { old, new in
            if new > old { withAnimation { proxy.scrollTo("son", anchor: .bottom) } }
        }
    }

    private var chatContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            chatHeader
            detachedReplyRows
            chatNotices
            messageRows
        }
        .padding()
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var chatHeader: some View {


        statusWarnings
        if let recovery = recovery(asksRecovery) { recovery.asking { asksRecovery = $0 } }
        if waitingLessons > 0, lessonsSeen != lessonsKey {
            Button { lessonsSeen = lessonsKey; showLearned = true } label: {
                Label("Kayıtlarından \(waitingLessons) şey öğrendim. Doğru mu, bak.", systemImage: "lightbulb").font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }.buttonStyle(.plain).foregroundStyle(Theme.text)
        }
        if let brief = brief() { CoachBriefCard(brief: brief.brief, day: brief.day) }
        if model.bubbles.isEmpty { quickActions }
    }

    private var detachedReplyRows: some View {
        ForEach(model.detachedReplyIDs, id: \.self) { id in
            HStack {
                Button("Sohbete eklenmeyen yanıtı oku") { detachedText = model.detachedText(id) }
                Spacer()
                Button("Sil", role: .destructive) { discardDetached = id }
                    .confirmationDialog("Kayıtlı yanıt silinsin mi?", isPresented: Binding(
                        get: { discardDetached == id }, set: { if !$0 { discardDetached = nil } }
                    ), titleVisibility: .visible) {
                        Button("Yanıtı sil", role: .destructive) { model.removeDetachedText(id) }
                    }
            }.font(.footnote)
        }
    }

    @ViewBuilder private var chatNotices: some View {
        if let problem = model.outboxProblem {
            Label(problem, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(Theme.warning)
        }
        if let problem = model.chatsProblem {
            Label(problem, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(Theme.warning)
        }
        if !model.awaitingProfile, let note = model.chatNotice {
            Text(note).font(.caption).foregroundStyle(Theme.muted)
        }
        if model.readOnlySession { readOnlyBanner }
    }

    @ViewBuilder private var messageRows: some View {


        LazyVStack(alignment: .leading, spacing: 16) {
            ForEach(model.bubbles) { bubble in
                datedBubble(bubble).id(bubble.id)
            }
        }
        if model.isSending {
            CoachStreamingRow(model: model).id("yazilan")
        }
        if !model.isRehearsal && !model.readOnlySession { eventQuestion() }
        CoachOutboxRows(model: model)
        Color.clear.frame(height: 1).id("son")
    }



    @ViewBuilder private var statusWarnings: some View {
        if !model.gate.isOpen {
            Button { showSettings = true } label: {
                Label("Yapay zekâ kapalı · aç", systemImage: "lock.fill").font(.caption)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.borderless).foregroundStyle(Theme.warning)
        }
    }

    private var weeklySheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let report = weeklyReport() {
                        Text("Kayıtlardan öğrendiklerimiz").font(.title2.weight(.semibold))
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(report.lines.enumerated()), id: \.offset) { _, line in
                                Text(line).font(.subheadline)
                            }
                        }
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.tileRadius))
                        let sections = weeklySections(false)
                        ForEach(sections) { s in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(s.title).font(.subheadline.weight(.semibold))
                                ForEach(Array(s.lines.enumerated()), id: \.offset) { Text($0.element).font(.subheadline) }
                            }
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.tileRadius))
                        }
                        if !report.notes.isEmpty { Text("Notlar").font(.headline) }
                        ForEach(Array(report.notes.enumerated()), id: \.offset) { _, note in
                            Text(note).font(.subheadline)
                                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.tileRadius))
                        }
                        Text("Öneri onaylanmadan plan, hedef veya kayıt değişmez.")
                            .font(.caption).foregroundStyle(Theme.muted)
                        Button {
                            let text = CoachPreparedPrompt.weeklyReview(reportLines: report.lines + sections.flatMap { [$0.title] + $0.lines } + report.notes)
                            draft = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? text : draft + "\n" + text
                            showWeekly = false
                        } label: {
                            Label("Koçla konuşmak için taslak hazırla", systemImage: "bubble.left.and.bubble.right")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        Text("Taslak gönderilmez. Gönderme ve ücret denetimleri normal sohbetle aynıdır.")
                            .font(.caption).foregroundStyle(Theme.muted)
                    } else {
                        ContentUnavailableView("Haftalık kayıt doğrulanamadı", systemImage: "calendar.badge.exclamationmark",
                                               description: Text("Veri hazır olduğunda burada görüntülenir."))
                    }
                }
                .padding(20).frame(maxWidth: 700, alignment: .leading).frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle("Haftalık toplantı")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Kapat") { showWeekly = false } } }
        }
    }

    private func sendQuickTask(_ task: CoachTask) {
        let started = Date()
        model.send(task, context: context(), contextStarted: started)
    }

    private var quickActions: some View {
        FlowLayout(spacing: 10) {
            ForEach([CoachTask.morningPlan, .weeklyComment], id: \.self) { task in
                Button(task.title) { sendQuickTask(task) }
                    .buttonStyle(.bordered)
                    .disabled(model.isSending)
            }
        }
    }




    static func mealLine(_ meal: CoachMeal) -> String {
        var parts: [String] = ["~" + String(Int(meal.kcal.rounded())) + " kcal",
                               "~" + String(Int(meal.protein.rounded())) + " g protein"]
        if let carbs = meal.carbs { parts.append("K ~" + String(Int(carbs.rounded())) + " g") }
        if let fat = meal.fat { parts.append("Y ~" + String(Int(fat.rounded())) + " g") }
        return parts.joined(separator: " · ") + " (tahmin)"
    }

    @ViewBuilder
    private func datedBubble(_ bubble: CoachScreenModel.Bubble) -> some View {
        if bubble.meals.isEmpty && bubble.suggestions.isEmpty {
            bubbleView(bubble, offerEntries: false, offerMeals: false)
        } else {
            TimelineView(.everyMinute) { tick in
                bubbleView(bubble, offerEntries: bubble.permitsCurrentEntries(at: tick.date), offerMeals: bubble.cameToday(at: tick.date))
            }
        }
    }

    @ViewBuilder
    private func bubbleView(_ bubble: CoachScreenModel.Bubble, offerEntries: Bool, offerMeals: Bool) -> some View {
        let fromCoach = bubble.fromCoach
        VStack(alignment: .leading, spacing: 12) {
            if let words = bubble.interruptedWords {
                Label("Yanıt yarım kaldı", systemImage: "exclamationmark.triangle")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.warning)
                Text("Hiçbir plan veya işlem uygulanmadı. Ücret doğrulanamadı. Yeniden gönderirsen yeni bir ücret oluşabilir.")
                    .font(.footnote).foregroundStyle(Theme.muted)
                Divider()
                CoachText(text: words)
            } else if fromCoach && bubble.note == nil {
                if let header = model.statusHeader(bubble) {
                    Text(header).font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                }
                CoachText(text: bubble.text, charts: bubble.charts)
                if let status = model.statusCaption(bubble) {
                    Text(status).font(.footnote).foregroundStyle(Theme.muted)
                }
            } else if bubble.selfStart {
                Label(CoachSelfStart.caption, systemImage: "sparkles").font(.footnote).foregroundStyle(Theme.onAccent)
            } else if !fromCoach && bubble.text.hasPrefix("📷 ") {
                #if canImport(UIKit)
                CoachSentPhoto(messageID: bubble.id, load: { model.sentPhoto(bubble.id) })
                #else
                Label("Fotoğraf", systemImage: "photo").foregroundStyle(Theme.onAccent)
                #endif
                let caption = String(bubble.text.dropFirst(2))
                if !caption.isEmpty {
                    Text(caption).foregroundStyle(Theme.onAccent).textSelection(.enabled)
                }
            } else {
                Text(bubble.text).foregroundStyle(bubble.note != nil ? Theme.muted : Theme.onAccent).textSelection(.enabled)
            }
            ForEach(Array(bubble.suggestions.enumerated()), id: \.offset) { index, s in
                HStack {
                    VStack(alignment: .leading) {
                        Text(s.title).font(.subheadline.weight(.semibold))
                        Text(TodayText.duration(s.minutes)).font(.caption).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    if bubble.accepted.contains(index) {
                        Label("Eklendi", systemImage: "checkmark").font(.caption).foregroundStyle(Theme.completed)
                    } else if !offerEntries {
                        Text("Bugüne ait değil").font(.caption).foregroundStyle(Theme.muted)
                    } else {
                        Button("Plana ekle") {
                            model.acceptSuggestion(bubble.id, index: index, expected: s, failureMessage: dayMessage) { value in
                                let id = CoachActionCard.suggestionID(answer: bubble.id, index: index, value: value)
                                return accept(value, id, bubble.receivedAt)
                            }
                        }
                            .buttonStyle(ThemePrimaryButtonStyle()).controlSize(.small)
                            .disabled(!model.runningCards.isEmpty)
                    }
                }
                .padding(10)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 10))
            }
            if let day = bubble.day {
                CoachDayCard(intent: day, receivedAt: bubble.receivedAt, ownerText: bubble.ownerText, isApplied: bubble.dayApplied,
                             propose: proposeDay, confirm: { proposal in
                                 model.hasPendingPlan(bubble) && model.chatSnapshotIsCurrent() && confirmDay(proposal)
                             }, message: dayMessage,
                             report: { if model.hasPendingPlan(bubble) { model.rememberPreview($0, for: bubble.id) } },
                             takeOvernight: { target in
                                 coachPhase == .active && model.hasPendingPlan(bubble) && model.consumeOvernightPlan(bubble.id, day: target)
                             },
                             applied: { if model.hasPendingPlan(bubble) { model.dayApplied(bubble.id) } },
                             checked: { model.planChecked(bubble.id, source: .init(day: day, receivedAt: bubble.receivedAt, ownerText: bubble.ownerText), usable: $0) },
                             wakeAllowed: {
                                 model.bubbles.last(where: { $0.day != nil })?.id == bubble.id && !model.isSending
                             },
                             wake: wakeProposal,

                             confirmWake: { model.chatSnapshotIsCurrent() ? confirmWake($0) : .notWritten },
                             fix: model.bubbles.last(where: { $0.day != nil })?.id == bubble.id && !model.isSending
                                 ? { text in model.submit(text, id: UUID()) } : nil)
            }
            ForEach(bubble.cards.filter { $0.state != .dismissed && !$0.items.isEmpty }) { card in
                actionCard(bubble, card)
            }
            if let query = bubble.webOffer {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Kendiliğinden aramadım. Dokunursan bu sözlerle arar; bir şey kaydetmez.")
                        .font(.caption).foregroundStyle(Theme.muted)
                    Button {
                        let started = Date()
                        model.sendWebOffer(bubble.id, context: context(), contextStarted: started)
                    } label: {
                        Label("İnternette ara: " + query, systemImage: "magnifyingglass")
                    }
                    .buttonStyle(.bordered).controlSize(.small)
                    .disabled(model.isSending || model.pending != nil)
                }
            }
            if !bubble.appIssues.isEmpty {
                Label("Uygulama için \(bubble.appIssues.count) öneri not edildi (Ayarlar → Uygulama önerileri).",
                      systemImage: "lightbulb").font(.caption).foregroundStyle(Theme.muted)
            }
            ForEach(Array(bubble.learned.enumerated()), id: \.offset) { index, item in
                let original = profile.matchesLearning(item.noteID, text: item.text)
                HStack(alignment: .top) {
                    Image(systemName: item.undone ? "arrow.uturn.backward" : "brain")
                        .foregroundStyle(item.undone ? Theme.muted : Theme.currentAccent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.undone ? "Hafızadan çıkarıldı" : original ? "Hafızaya eklendi" : "Eski not · Güncel hafızayı kontrol et")
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                        Text(item.text).font(.subheadline)
                            .strikethrough(item.undone)
                            .foregroundStyle(item.undone ? Theme.muted : Theme.text)
                    }
                    Spacer()
                    if !item.undone && original {
                        Button("Geri al") {
                            model.undoLearned(bubble.id, index: index) { id in
                                id == item.noteID && profile.matchesLearning(id, text: item.text) && forget(id)
                            }
                        }
                            .buttonStyle(.bordered).controlSize(.small)
                    }
                }
                .padding(10)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 10))
            }
            ForEach(Array(bubble.meals.enumerated()), id: \.offset) { index, meal in
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(meal.title).font(.subheadline.weight(.semibold))
                        Text(recipeMealLine(meal) ?? Self.mealLine(meal)).font(.caption).foregroundStyle(Theme.muted)
                    }
                    HStack {
                        Spacer(minLength: 0)
                    if bubble.mealsAdded.contains(index) {
                        Label("Eklendi", systemImage: "checkmark").font(.caption).foregroundStyle(Theme.completed)
                    } else if !offerMeals {
                        Text("Bugüne ait değil").font(.caption).foregroundStyle(Theme.muted)
                    } else {



                        let asks = bubble.mealNeedsHisWord(index)
                        Button(asks ? "Yedim, bugüne ekle" : "Tamam, ekle") {
                            guard bubble.mealIDs.indices.contains(index) else { return }
                            model.acceptMeal(bubble.id, index: index, edited: meal,
                                             expectedID: bubble.mealIDs[index], expected: meal, eaten: asks, add: addMeal)
                        }
                            .buttonStyle(ThemePrimaryButtonStyle()).controlSize(.small)
                            .disabled(!model.runningCards.isEmpty)
                    }
                    }
                }
                .padding(12)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(.vertical, fromCoach ? 4 : 10)
        .padding(.horizontal, fromCoach ? 0 : 14)


        .background {
            if !fromCoach {
                UnevenRoundedRectangle(cornerRadii: .init(topLeading: 18, bottomLeading: 18,
                                                            bottomTrailing: 4, topTrailing: 18),
                                        style: .continuous)
                    .fill(bubble.note == nil ? Theme.accent : Theme.card)
            }
        }
        .frame(maxWidth: .infinity, alignment: fromCoach ? Alignment.leading : Alignment.trailing)
        .padding(.leading, fromCoach ? 0 : 32)
    }





    @ViewBuilder
    private func actionCard(_ bubble: CoachScreenModel.Bubble, _ card: CoachActionCard) -> some View {
        let pending = card.isPending
        let quarantine = card.quarantine
        let selectedCount = pending ? card.selectedCount : 0
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(card.title)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Spacer()
                if pending, card.items.count > 1 {
                    Text("\(selectedCount)/\(card.items.count) seçili").font(.caption).foregroundStyle(Theme.muted)
                }
            }
            if card.isStrong, pending {
                Text("Bu işlem verinin cihazdan çıkması, eşleme ya da geri yükleme gibi önemli bir adım; yalnız sen onaylarsan yapılır.")
                    .font(.caption).foregroundStyle(Theme.warning)

                ForEach(Array(card.items.compactMap(\.command.consentText).enumerated()), id: \.offset) { _, text in
                    Text(text).font(.caption)
                }
            }
            if let q = quarantine {
                Text(q.text).font(.caption).foregroundStyle(Theme.warning)
            }
            ForEach(Array(card.items.enumerated()), id: \.offset) { index, item in
                let selected = pending && item.selected
                let reversed = card.undone || item.reversedOnPeer == true
                let needsReview = card.needsUndoReview && item.done == true && !reversed
                let resultLabel = card.resultLabel(for: item)
                let finished = resultLabel != nil && !reversed && !needsReview
                let rowSurface = selected ? Theme.current : (finished ? Theme.completedSurface : Theme.card)
                let rowBorder = pending && item.tier != .a ? Theme.warning : Theme.separator
                HStack(alignment: .top, spacing: 8) {
                    if pending {

                        Button {
                            model.toggleCardItem(bubble.id, card: card.id, item: index)
                        } label: {
                            Image(systemName: item.selected ? "checkmark.square.fill" : "square")
                                .font(.title3)
                                .foregroundStyle(item.selected ? Theme.currentAccent : Theme.muted)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.command.line(dayName: Self.dayName))
                        .accessibilityAddTraits(item.selected ? AccessibilityTraits.isSelected : [])
                        .accessibilityHint(item.selected ? "Seçimi kaldırmak için dokun" : "Seçmek için dokun")
                    } else if let label = resultLabel {
                        Image(systemName: reversed ? "arrow.uturn.backward.circle" :
                              (needsReview ? "questionmark.circle" : "checkmark.circle.fill"))
                            .foregroundStyle(reversed ? Theme.muted : (needsReview ? Theme.warning : Theme.completed))
                            .accessibilityLabel(Text(label))
                    } else {
                        Image(systemName: item.selected ? "exclamationmark.triangle.fill" : "minus.circle")
                            .foregroundStyle(item.selected ? Theme.warning : Theme.muted)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.command.line(dayName: Self.dayName)).font(.subheadline)
                            .foregroundStyle(Theme.text)
                            .strikethrough(reversed && item.done == true)
                            .accessibilityHidden(pending)
                        if item.tier != .a, pending {
                            Text(item.tier == .b ? "Büyük değişiklik: yapınca \"Geri al\" ile dönebilirsin."
                                                 : "Önemli adım: yalnız sen onaylarsan.")
                                .font(.caption).foregroundStyle(Theme.warning)
                        }
                        if pending, let doubt = item.doubt {
                            Text(doubt).font(.caption).foregroundStyle(Theme.warning)
                        }
                        if let why = item.reason, item.done == false {
                            Text(why).font(.caption).foregroundStyle(item.selected ? Theme.warning : Theme.muted)
                        } else if finished, let note = CoachLineResult.split(item.reason).note {

                            Text(note).font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(rowSurface, in: RoundedRectangle(cornerRadius: Theme.tileRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.tileRadius)
                    .strokeBorder(rowBorder, lineWidth: 1).allowsHitTesting(false))
            }
            if !card.dropped.isEmpty {
                Text("\(card.dropped.count) işlem gösterilmedi (eksik bilgi ya da elle yapılır).")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            if pending {
                let actionsLayout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(FlowLayout(spacing: 8))
                actionsLayout {
                    Button(selectedCount == card.items.count || card.items.count == 1 ? "Yap" : "Seçilenleri yap") {
                        model.runCard(bubble.id, card: card.id)
                    }
                    .buttonStyle(ThemePrimaryButtonStyle()).controlSize(.small)
                    .disabled(selectedCount == 0 || quarantine != nil || !model.runningCards.isEmpty)
                    Button { model.dismissCard(bubble.id, card: card.id) } label: {
                        Text("Vazgeç").frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
            } else if model.canUndo(card) {
                Button { model.undoCard(bubble.id, card: card.id) } label: {
                    Text("Geri al").frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(!model.runningCards.isEmpty)
            }
            if let note = card.displayedUndoNote {
                Text(note).font(.caption).foregroundStyle(card.undone ? Theme.muted : Theme.warning)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.separator, lineWidth: 0.5).allowsHitTesting(false))
    }


    static func dayName(_ day: LocalDay) -> String {
        guard let date = try? day.start(in: .current) else { return day.description }
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMMM EEEE"
        return f.string(from: date)
    }

    private var canSend: Bool {
        guard !model.awaitingProfile, model.pending == nil, !selection.loading, photoProblem == nil else { return false }
        if photo != nil {
            return !model.isSending && model.queuePath == .available && selection.ready(in: model.chats.currentID)
        }
        return !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var inputBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !model.unknownEntries.isEmpty && !model.awaitingProfile {
                Button { showSettings = true } label: {
                    Label("Ücret doğrulanamadı: önceki bir isteğin cevabı gelmedi. Yazdığın duruyor, gönderim bekliyor. Dokun, tutarı seçip kapat", systemImage: "exclamationmark.triangle")
                        .font(.footnote).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .foregroundStyle(Theme.warning)
            }
            if model.awaitingProfile {
                Text(model.chatNotice ?? "Kayıtlı yanıt ve notlar kontrol edilene kadar gönderim bekliyor.")
                    .font(.footnote).foregroundStyle(Theme.warning)
                if !model.receiptDifferences.isEmpty {
                    let differences = model.receiptDifferences
                    ScrollView {
                        VStack(alignment: .leading) {
                            ForEach(differences.indices, id: \.self) { index in
                                let difference = differences[index]
                                Text("\(difference.recorded.month) · Bütçede \(difference.recorded.actual?.kurus ?? 0) kr, yanıtta \(difference.bill.kurus) kr")
                            }
                        }
                    }
                    .font(.footnote).frame(maxHeight: 90)
                    Button("Faturayı kontrol ettim, bütçedeki tutarları koru") {
                        model.keepVerifiedAmounts(differences)
                    }
                    .font(.footnote).frame(minHeight: 44)
                }
                Button("Yanıtları ve notları tekrar kontrol et") {
                    model.bringBackKeptReplies()
                    model.sendNextQueued()
                }
                .font(.footnote).frame(minHeight: 44)
            }
            if let message = model.suggestionMessage {
                HStack(spacing: 8) {
                    Text(message).font(.footnote).foregroundStyle(Theme.warning)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button { model.suggestionMessage = nil } label: {
                        Image(systemName: "xmark").frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Uyarıyı kapat")
                }
            }
            if selection.loading || photo != nil || photoProblem != nil { photoChip }
            if model.lessonMode || model.chatModelOverride != nil {
                FlowLayout(spacing: 6) {
                    if model.lessonMode { lessonButton }
                    if model.chatModelOverride != nil { chatModelMenu }
                }
            }
            HStack(alignment: .bottom, spacing: 4) {
                toolsMenu
                TextField("Koça yaz…", text: chatDraft, axis: .vertical)
                    .onChange(of: chatDraft.wrappedValue) { _, new in model.ownerIsTyping = !new.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    .lineLimit(1...6)
                    .focused($typing)
                    .padding(10)
                    .frame(minHeight: 44)
                    .foregroundStyle(Theme.text)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.separator, lineWidth: 0.5).allowsHitTesting(false))
                Button {
                    guard canSend else { return }
                    let text = draft, image = photo, token = selection.id


                    if image == nil {
                        if model.submit(text, id: tapID) { draft = ""; tapID = UUID() }
                        return
                    }
                    typing = false



                    let started = Date()
                    let (task, web) = CoachTask.forPhoto(text, lessonMode: model.lessonMode, schedule: schedulePage,
                                                         namesWeb: CoachPrompt.looksLikeWeb(text))
                    model.send(task, text: text, context: context(), image: image,
                               web: web, importOnly: schedulePage, contextStarted: started) {
                        guard selection.id == token else { return }
                        if draft == text { draft = "" }
                        clearPhoto()
                    }
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.title)
                        .foregroundStyle(canSend ? Theme.accent : Theme.muted)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .disabled(!canSend)
                .accessibilityLabel("Gönder")
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Theme.card)
        .overlay(alignment: .top) { Rectangle().fill(Theme.separator).frame(height: 1).allowsHitTesting(false) }
    }



    private var toolsMenu: some View {
        Menu {
            #if canImport(PhotosUI) && canImport(UIKit)
            Button { pickerChat = model.chats.currentID; pickPhoto = true } label: {
                Label("Fotoğraf ekle", systemImage: "photo")
            }.disabled(model.isSending || model.chats.currentID == nil)
            #endif
            #if canImport(PDFKit) && canImport(UIKit)
            Button { pickerChat = model.chats.currentID; pickSchedule = true } label: {
                Label("Çizelge ekle (PDF)", systemImage: "calendar.badge.plus")
            }.disabled(model.isSending || model.chats.currentID == nil)
            #endif
            Button { asksRecovery = true } label: { Label("Toparlanma planı yap", systemImage: "arrow.uturn.forward") }
            Button { showLearned = true } label: { Label("Öğrendiklerim", systemImage: "lightbulb") }
            Toggle(isOn: $model.lessonMode) { Label("Ders modu", systemImage: "book") }.disabled(model.pending != nil)
            Menu { modelChoices } label: { Label("Model: " + model.chatModelLabel, systemImage: "cpu") }.disabled(model.pending != nil)
        } label: {
            Image(systemName: "plus").font(.body.weight(.semibold)).foregroundStyle(Theme.accent)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Ekle ve seçenekler")
        #if canImport(PhotosUI) && canImport(UIKit)
        .photosPicker(isPresented: $pickPhoto, selection: Binding<PhotosPickerItem?>(
            get: { photoItem }, set: { item in
                guard let item else { return }
                photoItem = item
                takePhoto(item)
            }), matching: .images)
        .onChange(of: model.chats.currentID) { _, _ in
            pickerChat = nil
            pickPhoto = false
            clearPhoto()
        }
        #endif
        #if canImport(PDFKit) && canImport(UIKit)
        .fileImporter(isPresented: $pickSchedule, allowedContentTypes: [.pdf]) { result in
            if case .success(let url) = result { takeSchedule(url) }
        }
        .sheet(item: $scannedPDF) { pdf in
            SchedulePagePicker(pdf: pdf, openText: { openText(pdf) }, attach: { attachPage(pdf, $0) })
        }
        .alert("Çizelge okunamadı", isPresented: Binding(get: { scheduleProblem != nil }, set: { if !$0 { scheduleProblem = nil } })) {
            Button("Tamam", role: .cancel) { scheduleProblem = nil }
        } message: { Text(scheduleProblem ?? "") }
        #endif
        .sheet(isPresented: $showLearned) {
            NavigationStack { learned().toolbar { ToolbarItem(placement: .cancellationAction) { Button("Kapat") { showLearned = false } } } }
        }
        .task { waitingLessons = newLessons() }
        .onChange(of: showLearned) { _, open in if !open { waitingLessons = newLessons() } }
    }


    private var lessonsKey: String {
        let c = Calendar(identifier: .iso8601).dateComponents([.yearForWeekOfYear, .weekOfYear], from: Date())
        return "\(c.yearForWeekOfYear ?? 0)-\(c.weekOfYear ?? 0)"
    }


    private var readOnlyBanner: some View {
        HStack(spacing: 8) {
            Label("Deneme modu: kayıt yok", systemImage: "lock")
                .font(.caption.weight(.semibold)).foregroundStyle(Theme.warning)
            Spacer(minLength: 0)
            Button("Bitir") { model.endReadOnlySession() }
                .buttonStyle(.bordered).controlSize(.small)
                .accessibilityLabel("Deneme modunu bitir")
        }
    }





    private var lessonButton: some View {
        Button {
            model.lessonMode.toggle()
        } label: {
            coachModeLabel(model.lessonMode ? "Ders açık" : "Ders",
                           symbol: model.lessonMode ? "book.fill" : "book", selected: model.lessonMode)
        }
        .disabled(model.pending != nil)
        .opacity(model.pending == nil ? 1 : 0.55)
        .accessibilityLabel(model.lessonMode ? "Ders modu açık, kapat" : "Ders modunu aç")
        .accessibilityAddTraits(model.lessonMode ? AccessibilityTraits.isSelected : [])
    }


    private func coachModeLabel(_ title: String, symbol: String, selected: Bool) -> some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(selected ? Theme.currentAccent : Theme.text)
            .padding(.horizontal, 10)
            .frame(minWidth: 44, minHeight: 44)
            .background(selected ? Theme.current : Theme.background, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? Theme.currentAccent : Theme.separator, lineWidth: 1)
                .allowsHitTesting(false))
            .contentShape(Rectangle())
    }



    static func formatted(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }


    private var defaultChoiceTitle: String {
        let name: String = model.defaultModelLabel
        return "Varsayılanı kullan (\(name))"
    }

    @ViewBuilder private var modelChoices: some View {
        Button {
            model.setChatModel(nil)
        } label: {
            if model.chatModelOverride == nil {
                Label(defaultChoiceTitle, systemImage: "checkmark")
            } else {
                Text(defaultChoiceTitle)
            }
        }
        ForEach([CoachModel.sonnet, .opus], id: \.self) { m in
            Button {
                model.setChatModel(m)
            } label: {
                if model.chatModelOverride == m {
                    Label(m.title + " (" + model.typicalCost(m) + "/mesaj)", systemImage: "checkmark")
                } else {
                    Text(m.title + " (" + model.typicalCost(m) + "/mesaj)")
                }
            }
        }
        Text("Yalnız bu sohbet için. Varsayılan: \(model.defaultModelLabel)")
    }

    private var chatModelMenu: some View {
        Menu {
            modelChoices
        } label: {
            VStack(spacing: 2) {
                Label(model.chatModelLabel, systemImage: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.text)
                if model.chatModelOverride == nil {
                    Text("Varsayılan").font(.caption2).foregroundStyle(Theme.muted)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(minWidth: 44, minHeight: 44)
            .background(Theme.background, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: 0.5).allowsHitTesting(false))
            .contentShape(Rectangle())
        }
        .disabled(model.pending != nil)
        .opacity(model.pending == nil ? 1 : 0.55)
        .accessibilityLabel("Bu sohbetin modeli")
        .accessibilityValue(model.chatModelOverride == nil
                            ? "\(model.chatModelLabel), varsayılan"
                            : "\(model.chatModelLabel), bu sohbete özel")
    }


    private var photoChip: some View {
        HStack(spacing: 8) {
            #if canImport(PhotosUI) && canImport(UIKit)
            if let photoThumb {
                Image(uiImage: photoThumb).resizable().scaledToFill()
                    .frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 8))
            }
            #endif
            if selection.loading {
                ProgressView()
                Text("Fotoğraf hazırlanıyor…").font(.caption).foregroundStyle(Theme.muted)
            } else if let photoProblem {
                Text(photoProblem).font(.caption).foregroundStyle(Theme.warning)
            } else {
                Text(model.isSending ? "Yanıt bekleniyor…" : model.queuePath == .available
                     ? (photoNote ?? "Fotoğraf mesajla birlikte gönderilecek.")
                     : "Bağlantı gelince fotoğrafı gönderebilirsin.").font(.caption).foregroundStyle(Theme.muted)
            }
            Spacer()



            if photo != nil, photoProblem == nil, !selection.loading {
                Button(schedulePage ? "Çizelge ✓" : "Çizelge mi?") { setSchedulePhoto(!schedulePage) }
                    .font(.caption).buttonStyle(.bordered).disabled(model.isSending)
                    .accessibilityLabel("Bu fotoğraf bir ders çizelgesi")
                    .accessibilityAddTraits(schedulePage ? .isSelected : [])
            }
            Button { clearPhoto() } label: {
                Image(systemName: "xmark.circle.fill")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(Theme.muted)
            .disabled(model.isSending && photo != nil)
            .accessibilityLabel("Fotoğrafı kaldır")
        }
    }

    #if canImport(PhotosUI) && canImport(UIKit)


    private func takePhoto(_ item: PhotosPickerItem) {
        guard let chat = pickerChat, chat == model.chats.currentID else { clearPhoto(); return }
        photoLoad?.cancel()
        let token = selection.begin(in: chat)
        photo = nil
        photoThumb = nil
        photoProblem = nil
        photoNote = nil
        schedulePage = false
        photoLoad = Task { @MainActor in
            let data = try? await item.loadTransferable(type: Data.self)
            guard !Task.isCancelled, selection.id == token, model.chats.currentID == chat else { return }
            let processing = Task.detached(priority: .userInitiated) {
                data.flatMap { CoachPhotoJPEG.prepare($0, cancelled: { Task.isCancelled }) }
            }
            let jpeg = await withTaskCancellationHandler(operation: { await processing.value },
                                                         onCancel: { processing.cancel() })
            guard !Task.isCancelled, selection.finish(token, in: model.chats.currentID) else { return }
            photoLoad = nil
            if let jpeg, let thumbnail = UIImage(data: jpeg) {
                photo = ClaudeRequest.ImageData(jpeg: jpeg)
                photoThumb = thumbnail
                photoProblem = nil
            } else {
                photo = nil
                photoThumb = nil
                photoProblem = "Fotoğraf okunamadı ya da çok büyük."
            }
        }
    }
    #endif

    #if canImport(PDFKit) && canImport(UIKit)




    private func takeSchedule(_ url: URL) {
        guard let chat = pickerChat, chat == model.chats.currentID else { return }
        guard let pdf = SchedulePDF.read(url) else {
            scheduleProblem = "PDF açılamadı (şifreli, çok büyük ya da \(SchedulePDF.pageLimit) sayfadan uzun olabilir)."
            return
        }


        if pdf.allText { openText(pdf) } else { scannedPDF = pdf }
    }

    private func openText(_ pdf: SchedulePDF.Read) {
        if !openSchedule(pdf.pages) {
            scheduleProblem = "Bu PDF'te tarih ve saatle yazılmış satır bulunamadı. Sayfanın ekran görüntüsünü fotoğraf olarak ekleyip Koç'a okutabilirsin."
        }
    }

    private func attachPage(_ pdf: SchedulePDF.Read, _ index: Int) {
        scannedPDF = nil
        guard let chat = pickerChat, chat == model.chats.currentID else { return }
        schedulePage = false
        photoLoad?.cancel()
        let token = selection.begin(in: chat)
        photo = nil
        photoThumb = nil
        photoProblem = nil
        photoNote = nil
        let jpeg = SchedulePDF.picture(pdf.document, page: index).flatMap { CoachPhotoJPEG.prepare($0) }
        guard selection.finish(token, in: model.chats.currentID) else { return }
        if let jpeg, let thumbnail = UIImage(data: jpeg) {
            photo = ClaudeRequest.ImageData(jpeg: jpeg)
            photoThumb = thumbnail
            schedulePage = true
            photoNote = "Taranmış çizelge sayfası eklendi. Gönderirsen Koç yalnız okur ve taslak açar; başka hiçbir şey yapmaz, takvime sen onaylayınca yazılır."
            if chatDraft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                chatDraft.wrappedValue = "Bu çizelge sayfasındaki dersleri satır satır oku ve taslağa çevir."
            }
        } else {
            photoProblem = "Sayfa resme çevrilemedi."
        }
    }
    #endif

    private static let scheduleAsk = "Bu çizelge sayfasındaki dersleri satır satır oku ve taslağa çevir."


    private func setSchedulePhoto(_ on: Bool) {
        schedulePage = on
        let text = chatDraft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if on {
            photoNote = "Çizelge fotoğrafı. Gönderirsen Koç yalnız okur ve taslak açar; başka hiçbir şey yapmaz, takvime sen onaylayınca yazılır."
            if text.isEmpty { chatDraft.wrappedValue = Self.scheduleAsk }
        } else {
            photoNote = nil
            if text == Self.scheduleAsk { chatDraft.wrappedValue = "" }
        }
    }

    private func clearPhoto() {
        selection = CoachScreenModel.PhotoSelection()
        photo = nil
        photoProblem = nil
        photoNote = nil
        schedulePage = false
        #if canImport(PhotosUI) && canImport(UIKit)
        photoLoad?.cancel()
        photoLoad = nil
        photoThumb = nil
        photoItem = nil
        #endif
    }
}




private struct CoachLedgerStartSection: View {
    let model: CoachScreenModel

    var body: some View {
        Section {
            switch model.ledgerStart {
            case .needsOwnerStart:
                if model.canStartLedger {
                    Button("Bu cihazda bütçeyi başlat") { model.startLedger() }
                } else {
                    Label("Önce aşağıda ön ödemeli bakiyeyi ve sınırını işaretle.", systemImage: "circle")
                }
            case .lost:
                Label("Bu cihazın bütçe kaydı kaybolmuş. Bu ayın harcaması bilinmediği için Koç kapalı.", systemImage: "exclamationmark.octagon")
                    .foregroundStyle(Theme.warning)
            default:
                Label("Bütçe kaydı okunamadı. Koç güvenlik için kapalı.", systemImage: "exclamationmark.octagon")
                    .foregroundStyle(Theme.warning)
            }
        } header: { Text("Bu cihazın bütçesi") }
    }
}


struct CoachSettingsSheet: View {
    @Bindable var model: CoachScreenModel
    var link: ClaudeLink? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { Group {


                if !model.unknownEntries.isEmpty {
                    Section {
                        ForEach(model.unknownEntries, id: \.operationID) { entry in
                            Menu {
                                ForEach(model.billingMonths(for: entry), id: \.self) { month in
                                    Menu("Faturada \(month)") {
                                        ForEach(0...200, id: \.self) { lira in
                                            Button("\(lira) TL") { model.resolve(entry, lira: lira, billedMonth: month) }
                                        }
                                    }
                                }
                            } label: {
                                LabeledContent("Ayrılan \(entry.reserved.description)", value: "Gerçek tutarı seç")
                            }
                        }
                    } header: { Text("Sonucu belli olmayan istekler") } footer: {
                        Text("Bir istek gönderildi ama cevabı gelmedi; ücret kesilmiş olabilir, uygulama bunu bilemiyor. O yüzden yeni mesaj bekliyor; yazdıkların ve sohbetin duruyor. Satıra dokun, sağlayıcının kullanım sayfasındaki ayı ve tutarı seç; küsuratı her zaman yukarı yuvarla (0,40 TL → 1 TL). İki aya bölünmüşse toplamı sonraki aya yaz. Kapatılana kadar yeni istek gönderilmez.")
                    }
                }

                Section {
                    if model.hasKey {
                        Label("Anahtar bu cihazda kayıtlı", systemImage: "key.fill")
                        Button("Anahtarı sil", role: .destructive) { model.removeKey() }
                    } else if !model.keyEntryEnabled {
                        Label("Anahtar girişi koç açılınca etkinleşir.", systemImage: "lock")
                            .foregroundStyle(Theme.muted)
                    } else {
                        Button {
                            #if canImport(UIKit)
                            model.pasteKey(UIPasteboard.general.string)
                            #endif
                        } label: { Label("Panodan yapıştır", systemImage: "doc.on.clipboard") }
                    }
                    if let message = model.keyMessage {
                        Text(message).font(.footnote).foregroundStyle(Theme.muted)
                    }
                } header: { Text("API anahtarı") } footer: {
                    Text("Anahtar yalnız bu cihazın anahtar zincirinde durur; yedeğe, iCloud'a ve dışa aktarmaya girmez.")
                }
                if model.ledger == nil { CoachLedgerStartSection(model: model) }

                Section {
                    if model.coachModel == .opus && !model.isRehearsal {
                        Toggle("Kısa mesajlarda Sonnet kullan", isOn: $model.automaticRouting)
                    }
                    Picker("Varsayılan model", selection: $model.coachModel) {
                        ForEach(CoachModel.allCases, id: \.self) { m in
                            Text(m.title + " (" + model.typicalCost(m) + "/mesaj)").tag(m)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: { Text("Varsayılan model") } footer: {
                    Text("Opus seçiliyken otomatik geçişi açabilirsin. Selamlaşma ve bazı basit kayıtlar Sonnet ile gider. Planlar, dersler ve belirsiz mesajlar Opus ile kalır. Sohbete özel model seçimi her zaman önceliklidir. Tutarlar tahminidir.")
                }

                Section {
                    NavigationLink {
                        AppIssuesView(store: model.appIssueStore)
                    } label: {
                        LabeledContent {
                            Text("\(model.appIssueStore.items.count)")
                        } label: { Label("Uygulama önerileri", systemImage: "lightbulb") }
                    }
                } footer: {
                    Text("Koçun uygulama için fark ettikleri. Yalnız bu cihazda durur; kopyalayıp iletebilirsin.")
                }

                if let link {
                    Section {
                        NavigationLink {
                            ClaudeLinkView(link: link)
                        } label: {
                            LabeledContent {
                                Text(link.isPaired ? "Bağlı" : "Kapalı")
                            } label: { Label("Claude bağlantısı", systemImage: "link") }
                        }
                    } footer: {
                        Text("Claude uygulamasından ya da Claude Code'dan konuşurken Claude bu uygulamanın özetini görür ve iş bırakır; iş, uygulama açılınca yapılır.")
                    }
                }

                Section {
                    Toggle("Her mesajdan önce sor", isOn: $model.askBeforeSend)
                } header: { Text("Gönderme") } footer: {
                    Text("Kapalıyken mesajın hemen gider; \"Gönderilsin mi?\" ekranı açılmaz. Aylık sınır ve durma noktası yine geçerlidir; sınıra gelince koç durur.")
                }

                Section {
                    Toggle("Koçun işlerini sormadan yap", isOn: $model.autoRunSmall)
                } header: { Text("Koçun yaptıkları") } footer: {
                    Text("Açıkken koç yazdığı işi \"Yap\"a basmanı beklemeden yapar; beğenmezsen kartın altındaki \"Geri al\" ile geri alırsın. Geri alınamayan ya da önemli adımlar (sohbet silme, sunucu, eşitleme gibi) yine senin \"Yap\"ını bekler.")
                }

                Section {
                    Picker("Aylık sınır", selection: Binding(
                        get: { model.monthlyLimitLira },
                        set: { model.setMonthlyLimit(lira: $0) })) {
                        ForEach(Array(stride(from: 100, through: 500, by: 50)), id: \.self) { Text("\($0) TL").tag($0) }
                    }
                    LabeledContent("Durma noktası", value: model.operatingLimit.description)
                    LabeledContent("Bu ay kullanılan", value: model.used.description)
                    Picker("Dolar kuru", selection: Binding(
                        get: { Int(model.exchange.kurusPerDollar / 100) },
                        set: { model.exchange.kurusPerDollar = Int64($0) * 100 })) {
                        ForEach(30...70, id: \.self) { Text("\($0) TL").tag($0) }
                    }
                    Picker("Vergi", selection: Binding(
                        get: { Int(model.exchange.taxPercent) },
                        set: { model.exchange.taxPercent = Int64($0) })) {
                        ForEach([0, 18, 20, 25], id: \.self) { Text("%\($0)").tag($0) }
                    }
                } header: { Text("Bütçe") } footer: {
                    Text("Uygulama sınırın 20 TL altında durur. Her istekten önce olası en yüksek tutar ayrılır, cevap gelince gerçek tutar yazılır. Kuru ve vergiyi faturana göre ayarla; yüksek tutmak daha güvenli.")
                }

                CoachTimingSection(timings: model.timings)
                if !model.isRehearsal && !model.faults.recorded.isEmpty {
                    CoachFaultSection(faults: model.faults)
                }

                Section {
                    Toggle("Sağlayıcı hesabı ön ödemeli, otomatik yükleme kapalı", isOn: $model.prepaidConfirmed)
                    Toggle("Yüklü bakiye en fazla \(model.balanceCeilingLira) TL", isOn: $model.balanceWithinLimit)
                    Toggle("Riskleri okudum, onaylıyorum", isOn: $model.ownerApproved)
                    CoachDeviceCheckRow(model: model)
                } header: { Text("Onay") } footer: {
                    Text("Anahtar telefonda durduğu için çalınırsa başkası senin hesabından harcama yapabilir. Ön ödemeli bakiye kullan, otomatik yüklemeyi kapat. Üçü birlikte tamamlanınca koç açılır ve anahtar girişi etkinleşir.")
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Yapay zekâ")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
        }
    }
}



struct CoachSendPreview: View {
    let model: CoachScreenModel
    let item: CoachScreenModel.PendingSend

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    if model.waitingForPreviewConnection {
                        Text("Bağlantı bekleniyor. Bağlanınca Gönder’e dokunabilir veya şimdi vazgeçebilirsin.").foregroundStyle(Theme.warning)
                    }
                    LabeledContent("Model", value: item.request.coachModel?.title ?? item.request.model)
                    LabeledContent("En fazla", value: item.maxCost.description)
                    if let web = item.webLine {
                        Text("Web araması " + web).font(.footnote)
                    }
                } footer: {
                    Text("Gerçek tutar genelde bunun çok altındadır; cevap gelince deftere yazılır.")
                }
                Section {
                    Text(item.dataShown)
                        .font(.footnote)
                        .textSelection(.enabled)
                } header: { Text("Gönderilecek bilgiler") } footer: {
                    Text("Yukarıdakiler (izin verdiğin tanışma notların dahil) ve koçun sabit talimatı sağlayıcıya gönderilir. Burada görünmeyen kayıtların gönderilmez.")
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Gönderilsin mi?")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { model.cancelPreview(item.id) } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Gönder") { model.approvePreview(item.id) }
                        .disabled(model.pending?.id != item.id || model.waitingForPreviewConnection)
                }
            }
        }
    }
}

private extension CoachScreenModel {
    var canStartNewChat: Bool {
        canSwitchChats && chats.canStartNewChat(outbox: outbox, spaceLow: chatSpaceLow, cardRunning: !runningCards.isEmpty)
    }
}



struct CoachChatList: View {
    @Bindable var model: CoachScreenModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List { Group {
                Section {
                    Button { model.newChat(); dismiss() } label: { Label("Yeni sohbet", systemImage: "square.and.pencil") }
                        .disabled(!model.canStartNewChat)
                } footer: {
                    if model.chatSpaceLow || model.chats.isFull {
                        Text("Yeni sohbet için önce eski bir sohbeti silerek yer aç.")
                    }
                }
                Section {
                    ForEach(model.chats.byRecent) { chat in
                        Button { model.openChat(chat.id); dismiss() } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(chat.title).foregroundStyle(Theme.text).lineLimit(1)
                                    Text(chat.updatedAt.formatted(.dateTime.day().month().hour().minute()) + " · \(chat.messages.count) mesaj")
                                        .font(.caption).foregroundStyle(Theme.muted)
                                    if let notice = model.outbox.queueNotice(for: chat.id, isCurrent: chat.id == model.chats.currentID) {
                                        Text(notice).font(.caption).foregroundStyle(Theme.warning)
                                    }
                                }
                                Spacer()
                                if chat.id == model.chats.currentID {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                }
                            }
                        }
                        .disabled(!model.canSwitchChats || !model.runningCards.isEmpty)
                        .swipeActions {
                            Button("Sil", role: .destructive) { model.deleteChat(chat.id) }
                                .disabled(!model.canSwitchChats || (chat.id == model.chats.currentID && !model.runningCards.isEmpty))
                        }
                    }
                } footer: {
                    Text("Sohbetler bu cihazda kalır, uygulama kapanınca silinmez. Koçun seni tanıdığı notlar bütün sohbetlerde aynıdır; yeni sohbet yalnız konuşmayı temiz başlatır. En fazla 30 sohbet tutulur; dolunca hiçbiri kendiliğinden silinmez, yenisi için önce birini sen silersin. Eski sohbetteki işlemler kendiliğinden yeniden yapılmaz.")
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Sohbetler")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Kapat") { dismiss() } } }
        }
        .environment(\.locale, Locale(identifier: "tr_TR"))
    }
}



private struct CoachStreamingRow: View {
    let model: CoachScreenModel
    var body: some View { CoachLiveReply(text: model.liveReply) }
}


private struct CoachFaultSection: View {
    let faults: CoachFaultCounts
    @State private var confirming = false

    var body: some View {
        Section {
            ForEach(faults.recorded, id: \.rawValue) { kind in
                LabeledContent(kind.title, value: String(faults.count(kind)))
            }
            Button("Hata sayılarını sıfırla", role: .destructive) { confirming = true }
                .confirmationDialog("Hata sayıları sıfırlansın mı?", isPresented: $confirming, titleVisibility: .visible) {
                    Button("Sıfırla", role: .destructive) { faults.clear() }
                    Button("Vazgeç", role: .cancel) {}
                }
        } header: {
            Text("Koç hataları")
        } footer: {
            Text("Yalnızca bu cihazdaki hata türleri ve sayıları tutulur. Mesajlar ve fotoğraflar bu kayda girmez. Sıfırlamak bütçeyi veya bekleyen istekleri değiştirmez.")
        }
    }
}

#if canImport(UIKit)

private struct CoachSentPhoto: View {
    let messageID: UUID
    let load: () -> Data?
    @State private var image: UIImage?
    @State private var loaded = false
    @State private var expanded = false

    var body: some View {
        Group {
            if let image {
                Button { expanded = true } label: {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(maxWidth: 240, maxHeight: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Gönderilen fotoğrafı aç")
            } else if loaded {
                Label("Fotoğraf bu cihazda bulunmuyor", systemImage: "photo")
                    .font(.footnote).foregroundStyle(Theme.onAccent)
            } else {
                ProgressView().tint(Theme.onAccent)
            }
        }
        .task(id: messageID) {
            image = load().flatMap { UIImage(data: $0) }
            loaded = true
        }
        .sheet(isPresented: $expanded) {
            NavigationStack {
                ScrollView {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit().padding()
                            .accessibilityLabel("Gönderilen fotoğraf")
                    }
                }
                .navigationTitle("Fotoğraf")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Kapat") { expanded = false }
                    }
                }
            }
        }
    }
}
#endif
