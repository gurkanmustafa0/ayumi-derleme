import SwiftUI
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

    let accept: (CoachSuggestion) -> Bool


    let addMeal: (CoachMeal, UUID) -> Bool


    var recipeMealLine: (CoachMeal) -> String? = { _ in nil }

    var proposeDay: (DayIntent, Date, String) -> TodayScreenModel.DayProposal? = { _, _, _ in nil }

    var confirmDay: (TodayScreenModel.DayProposal) -> Bool = { _ in false }

    var dayMessage: () -> String? = { nil }


    var learn: (String, String?, UUID) -> CoachNoteOutcome = { _, _, _ in .notKept }

    var forget: (UUID) -> Bool = { _ in false }


    var runner: CoachLineRunner = .unavailable

    var undo: CoachUndo? = nil

    var link: ClaudeLink? = nil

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

    @State private var tapID = UUID()
    @State private var draft = ""
    @State private var showSettings = false
    @State private var showChats = false

    @State private var wasLive = false
    @State private var pickPhoto = false
    @State private var showKeyboard = false
    @Environment(\.appSettings) private var appSettings
    @FocusState private var typing: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #if canImport(PhotosUI) && canImport(UIKit)
    @State private var photoItem: PhotosPickerItem?
    @State private var photoThumb: UIImage?
    #endif
    @State private var photo: ClaudeRequest.ImageData?
    @State private var photoProblem: String?

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {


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
                        if let problem = model.chatsProblem {
                            Label(problem, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(Theme.warning)
                        }
                        if let note = model.chatNotice {
                            Text(note).font(.caption).foregroundStyle(Theme.muted)
                        }
                        if model.readOnlySession { readOnlyBanner }


                        LazyVStack(alignment: .leading, spacing: 16) {
                            ForEach(model.bubbles) { bubble in
                                bubbleView(bubble).id(bubble.id)
                            }
                        }
                        if model.isSending {
                            CoachLiveReply(text: model.liveReply).id("yazilan")
                        }
                        CoachOutboxRows(model: model)
                        Color.clear.frame(height: 1).id("son")
                    }
                    .padding()
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                }
                .background(Theme.background)
                .scrollDismissesKeyboard(.interactively)


                .onChange(of: model.bubbles.count) { old, new in
                    guard new > old, let last = model.bubbles.last else { return }

                    if last.fromCoach && wasLive { wasLive = false; return }
                    withAnimation { if last.fromCoach { proxy.scrollTo(last.id, anchor: .top) } else { proxy.scrollTo("son", anchor: .bottom) } }
                }


                .onChange(of: model.liveReply.isEmpty) { _, empty in
                    if !empty { wasLive = true; withAnimation { proxy.scrollTo("yazilan", anchor: .top) } }
                }
                .onChange(of: model.outbox.items.count) { old, new in
                    if new > old { withAnimation { proxy.scrollTo("son", anchor: .bottom) } }
                }
            }
            .safeAreaInset(edge: .bottom) { inputBar }
            .navigationTitle("Koç")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {

                ToolbarItem(placement: .primaryAction) {
                    Button { model.newChat() } label: { Label("Yeni sohbet", systemImage: "square.and.pencil") }
                        .disabled(!model.canSwitchChats || model.bubbles.isEmpty)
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
                            Button(task.title) { model.send(task, context: context()) }.disabled(model.isSending)
                        }
                    }
                }


                ToolbarItem(placement: .secondaryAction) {
                    Button("Bu sohbeti sil", role: .destructive) { model.clear() }
                        .disabled(model.bubbles.isEmpty || !model.canSwitchChats)
                }
            }
            .sheet(isPresented: $showSettings) { CoachSettingsSheet(model: model, link: link) }
            .sheet(isPresented: $showWeekly) { weeklySheet }
            .sheet(item: $model.pending) { item in CoachSendPreview(model: model, item: item) }
            .sheet(isPresented: $showChats) { CoachChatList(model: model) }
            .onChange(of: model.showSettingsRequested, initial: true) { _, asked in
                if asked { model.showSettingsRequested = false; showSettings = true }
            }
            .onAppear {
                model.liveContext = context
                model.learn = learn
                model.runner = runner
                undo?.bindLive(coach: model, link: link)
                if !model.isRehearsal { model.undo = undo }
                model.bringBackKeptReplies()
                model.sendNextQueued()
            }


            .onChange(of: model.preparedPrompt, initial: true) { _, _ in

                if let text = model.takePreparedPrompt() {
                    if model.sendPreparedNow && !model.isSending && model.pending == nil {
                        model.sendPreparedNow = false

                        model.send(.chat, text: text, context: context())
                    } else {


                        model.sendPreparedNow = false
                        draft = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? text : draft + "\n" + text
                    }
                }
            }
        }
    }



    @ViewBuilder private var statusWarnings: some View {
        if !model.gate.isOpen {
            Button { showSettings = true } label: {
                Label("Yapay zekâ kapalı · aç", systemImage: "lock.fill").font(.caption)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.borderless).foregroundStyle(Theme.warning)
        }
        if !model.unknownEntries.isEmpty {
            Label("Sonucu belli olmayan istekler var. Yapay zekâ ayarlarını kontrol et.", systemImage: "exclamationmark.triangle")
                .font(.caption).foregroundStyle(Theme.warning)
        }
        if let message = model.suggestionMessage {
            Text(message).font(.caption).foregroundStyle(Theme.warning)
        }
    }

    private var weeklySheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let report = weeklyReport() {
                        Text("Kayıtlardan öğrendiklerimiz").font(.title2.weight(.semibold))
                        Text("Yalnız mevcut kayıtlar; kayıtsız süreyi zaman kaybı saymıyoruz.")
                            .font(.subheadline).foregroundStyle(Theme.muted)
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

    private var quickActions: some View {
        FlowLayout(spacing: 10) {
            ForEach([CoachTask.morningPlan, .weeklyComment], id: \.self) { task in
                Button(task.title) { model.send(task, context: context()) }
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
    private func bubbleView(_ bubble: CoachScreenModel.Bubble) -> some View {
        let fromCoach = bubble.fromCoach
        VStack(alignment: .leading, spacing: 8) {
            if fromCoach && bubble.note == nil {
                CoachText(text: bubble.text)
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
                    } else {
                        Button("Plana ekle") { model.acceptSuggestion(bubble.id, index: index, add: accept) }
                            .buttonStyle(ThemePrimaryButtonStyle()).controlSize(.small)
                    }
                }
                .padding(10)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 10))
            }
            if let day = bubble.day {
                CoachDayCard(intent: day, receivedAt: bubble.receivedAt, ownerText: bubble.ownerText, isApplied: bubble.dayApplied,
                             propose: proposeDay, confirm: confirmDay, message: dayMessage) { model.dayApplied(bubble.id) }
            }
            ForEach(bubble.cards.filter { $0.state != .dismissed && !$0.items.isEmpty }) { card in
                actionCard(bubble, card)
            }
            if let query = bubble.webOffer {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Deneme olduğu için kendiliğinden aramadım; bu arama da bir şey kaydetmez.")
                        .font(.caption).foregroundStyle(Theme.muted)
                    Button {
                        model.sendWebOffer(bubble.id, context: context())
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
                HStack(alignment: .top) {
                    Image(systemName: item.undone ? "arrow.uturn.backward" : "brain")
                        .foregroundStyle(item.undone ? Theme.muted : Theme.currentAccent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.undone ? "Hafızadan çıkarıldı" : "Hafızaya eklendi")
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                        Text(item.text).font(.subheadline)
                            .strikethrough(item.undone)
                            .foregroundStyle(item.undone ? Theme.muted : Theme.text)
                    }
                    Spacer()
                    if !item.undone {
                        Button("Geri al") { model.undoLearned(bubble.id, index: index, remove: forget) }
                            .buttonStyle(.bordered).controlSize(.small)
                    }
                }
                .padding(10)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 10))
            }
            ForEach(Array(bubble.meals.enumerated()), id: \.offset) { index, meal in
                HStack {
                    VStack(alignment: .leading) {
                        Text(meal.title).font(.subheadline.weight(.semibold))
                        Text(recipeMealLine(meal) ?? Self.mealLine(meal)).font(.caption).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    if bubble.mealsAdded.contains(index) {
                        Label("Eklendi", systemImage: "checkmark").font(.caption).foregroundStyle(Theme.completed)
                    } else {



                        Button("Tamam, ekle") {
                            model.acceptMeal(bubble.id, index: index, edited: meal, add: addMeal)
                        }
                            .buttonStyle(ThemePrimaryButtonStyle()).controlSize(.small)
                    }
                }
                .padding(10)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 14)


        .background {
            let shape = UnevenRoundedRectangle(cornerRadii: .init(topLeading: 18, bottomLeading: fromCoach ? 4 : 18,
                                                                  bottomTrailing: fromCoach ? 18 : 4, topTrailing: 18),
                                               style: .continuous)
            if fromCoach {
                shape.fill(Theme.surface).overlay(shape.strokeBorder(Theme.separator, lineWidth: 0.5))
            } else {
                shape.fill(bubble.note == nil ? Theme.accent : Theme.card)
            }
        }
        .frame(maxWidth: .infinity, alignment: fromCoach ? Alignment.leading : Alignment.trailing)
        .padding(fromCoach ? EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 24)
                           : EdgeInsets(top: 0, leading: 24, bottom: 0, trailing: 0))
    }





    @ViewBuilder
    private func actionCard(_ bubble: CoachScreenModel.Bubble, _ card: CoachActionCard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(card.title)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Spacer()
                if card.isPending, card.items.count > 1 {
                    Text("\(card.selectedCount)/\(card.items.count) seçili").font(.caption).foregroundStyle(Theme.muted)
                }
            }
            if card.isStrong, card.isPending {
                Text("Bu işlem verinin cihazdan çıkması, eşleme ya da geri yükleme gibi önemli bir adım; yalnız sen onaylarsan yapılır.")
                    .font(.caption).foregroundStyle(Theme.warning)

                ForEach(Array(card.items.compactMap(\.command.consentText).enumerated()), id: \.offset) { _, text in
                    Text(text).font(.caption)
                }
            }
            if let q = card.quarantine {
                Text(q.text).font(.caption).foregroundStyle(Theme.warning)
            }
            ForEach(Array(card.items.enumerated()), id: \.offset) { index, item in
                let selected = card.isPending && item.selected
                let finished = item.done == true && !card.undone
                let rowSurface = selected ? Theme.current : (finished ? Theme.completedSurface : Theme.card)
                let rowBorder = card.isPending && item.tier != .a ? Theme.warning : Theme.separator
                HStack(alignment: .top, spacing: 8) {
                    if card.isPending {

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
                    } else if item.done == true {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(card.undone ? Theme.muted : Theme.completed)
                    } else {
                        Image(systemName: item.selected ? "exclamationmark.triangle.fill" : "minus.circle")
                            .foregroundStyle(item.selected ? Theme.warning : Theme.muted)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.command.line(dayName: Self.dayName)).font(.subheadline)
                            .foregroundStyle(Theme.text)
                            .strikethrough(card.undone && item.done == true)
                            .accessibilityHidden(card.isPending)
                        if item.tier != .a, card.isPending {
                            Text(item.tier == .b ? "Büyük değişiklik: yapınca \"Geri al\" ile dönebilirsin."
                                                 : "Önemli adım: yalnız sen onaylarsan.")
                                .font(.caption).foregroundStyle(Theme.warning)
                        }
                        if let why = item.reason, item.done == false {
                            Text(why).font(.caption).foregroundStyle(item.selected ? Theme.warning : Theme.muted)
                        } else if item.done == true, let note = CoachLineResult.split(item.reason).note {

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
            if card.isPending {
                let actionsLayout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(FlowLayout(spacing: 8))
                actionsLayout {
                    Button(card.selectedCount == card.items.count || card.items.count == 1 ? "Yap" : "Seçilenleri yap") {
                        model.runCard(bubble.id, card: card.id)
                    }
                    .buttonStyle(ThemePrimaryButtonStyle()).controlSize(.small)
                    .disabled(card.selectedCount == 0 || card.quarantine != nil || !model.runningCards.isEmpty)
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
            }
            if let note = card.undoNote {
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
        (photo == nil || !model.isSending) && (photo != nil || !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private var inputBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            if photo != nil || photoProblem != nil { photoChip }
            if model.lessonMode || model.chatModelOverride != nil {
                FlowLayout(spacing: 6) {
                    if model.lessonMode { lessonButton }
                    if model.chatModelOverride != nil { chatModelMenu }
                }
            }
            HStack(alignment: .bottom, spacing: 4) {
                toolsMenu
                TextField("Koça yaz…", text: $draft, axis: .vertical)
                    .lineLimit(1...6)
                    .focused($typing)
                    .padding(10)
                    .frame(minHeight: 44)
                    .foregroundStyle(Theme.text)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.separator, lineWidth: 0.5).allowsHitTesting(false))
                Button {
                    let text = draft, image = photo


                    if image == nil {
                        if model.submit(text, id: tapID) { draft = ""; tapID = UUID() }
                        return
                    }
                    typing = false




                    let task = model.task(for: text)
                    model.send(task, text: text, context: context(), image: image,
                               web: task == .lesson && CoachPrompt.looksLikeWeb(text)) {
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
            Button { pickPhoto = true } label: { Label("Fotoğraf ekle", systemImage: "photo") }.disabled(model.isSending)
            #endif
            Button { showKeyboard = true } label: { Label("Ekran klavyesi", systemImage: "keyboard") }
            Button { asksRecovery = true } label: { Label("Toparlanma planı yap", systemImage: "arrow.uturn.forward") }
            Button { showLearned = true } label: { Label("Öğrendiklerim", systemImage: "lightbulb") }
            Toggle(isOn: $model.lessonMode) { Label("Ders modu", systemImage: "book") }.disabled(model.pending != nil)
            Menu { modelChoices } label: { Label("Model: " + model.chatModel.shortName, systemImage: "cpu") }.disabled(model.pending != nil)
        } label: {
            Image(systemName: "plus").font(.body.weight(.semibold)).foregroundStyle(Theme.accent)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Ekle ve seçenekler")
        #if canImport(PhotosUI) && canImport(UIKit)
        .photosPicker(isPresented: $pickPhoto, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in takePhoto(item) }
        #endif
        .sheet(isPresented: $showLearned) {
            NavigationStack { learned().toolbar { ToolbarItem(placement: .cancellationAction) { Button("Kapat") { showLearned = false } } } }
        }
        .task { waitingLessons = newLessons() }
        .onChange(of: showLearned) { _, open in if !open { waitingLessons = newLessons() } }
        .sheet(isPresented: $showKeyboard) { ScreenKeyboardSheet(title: "Koça yaz", initial: draft, multiline: true) { draft = $0 } }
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
        let name: String = model.coachModel.shortName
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
        Text("Yalnız bu sohbet için. Varsayılan: \(model.coachModel.shortName)")
    }

    private var chatModelMenu: some View {
        Menu {
            modelChoices
        } label: {
            VStack(spacing: 2) {
                Label(model.chatModel.shortName, systemImage: "chevron.up.chevron.down")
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
                            ? "\(model.chatModel.shortName), varsayılan"
                            : "\(model.chatModel.shortName), bu sohbete özel")
    }


    private var photoChip: some View {
        HStack(spacing: 8) {
            #if canImport(PhotosUI) && canImport(UIKit)
            if let photoThumb {
                Image(uiImage: photoThumb).resizable().scaledToFill()
                    .frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 8))
            }
            #endif
            if let photoProblem {
                Text(photoProblem).font(.caption).foregroundStyle(Theme.warning)
            } else {
                Text("Fotoğraf bir sonraki mesajla gider (küçültülmüş).").font(.caption).foregroundStyle(Theme.muted)
            }
            Spacer()
            Button { clearPhoto() } label: {
                Image(systemName: "xmark.circle.fill")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(Theme.muted)
            .accessibilityLabel("Fotoğrafı kaldır")
        }
    }

    #if canImport(PhotosUI) && canImport(UIKit)


    private func takePhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task { @MainActor in
            let data = try? await item.loadTransferable(type: Data.self)
            if let data, let prepared = CoachPhoto.prepare(data) {
                photo = prepared.image
                photoThumb = prepared.thumbnail
                photoProblem = nil
            } else {
                photo = nil
                photoThumb = nil
                photoProblem = "Fotoğraf okunamadı ya da çok büyük."
            }
        }
    }
    #endif

    private func clearPhoto() {
        photo = nil
        photoProblem = nil
        #if canImport(PhotosUI) && canImport(UIKit)
        photoThumb = nil
        photoItem = nil
        #endif
    }
}


struct CoachSettingsSheet: View {
    @Bindable var model: CoachScreenModel
    var link: ClaudeLink? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { Group {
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

                Section {
                    Picker("Varsayılan model", selection: $model.coachModel) {
                        ForEach(CoachModel.allCases, id: \.self) { m in
                            Text(m.title + " (" + model.typicalCost(m) + "/mesaj)").tag(m)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: { Text("Varsayılan model") } footer: {
                    Text("Tutarlar ortalama bir koç mesajı için tahmindir. Güçlü model daha iyi düşünür ama daha pahalıdır; yemek ve kısa sohbet için dengeli ya da ucuz model yeter. Yeni sohbetler bu modelle başlar. Bir sohbette yazı kutusunun solundaki + menüsünden yalnız o sohbet için Sonnet ya da Opus seçebilirsin; varsayılan değişmez.")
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
                        Text("Sağlayıcının kullanım sayfasındaki ayı ve tutarı seç; küsuratı her zaman yukarı yuvarla (0,40 TL → 1 TL). İki aya bölünmüşse toplamı sonraki aya yaz. Kapatılana kadar yeni istek gönderilmez.")
                    }
                }

                Section {
                    NavigationLink {
                        AIRehearsalView(coachModel: model.coachModel, exchange: model.exchange, liveGate: model.gate,
                                        onAllPassed: { model.markRehearsalPassed() })
                    } label: { Label("Sentetik AI denemesi", systemImage: "testtube.2") }
                    NavigationLink {
                        AIRehearsalFlowView()
                    } label: { Label("Gerçek ekranla prova", systemImage: "hand.tap") }
                } header: { Text("Deneme") } footer: {
                    Text("İnternete hiçbir şey gitmez, ücret yok. Uydurma verilerle bir koç isteğinin bütün adımlarını bu cihazda dener.")
                }

                Section {
                    Toggle("Sağlayıcı hesabı ön ödemeli, otomatik yükleme kapalı", isOn: $model.prepaidConfirmed)
                    Toggle("Yüklü bakiye en fazla \(model.balanceCeilingLira) TL", isOn: $model.balanceWithinLimit)
                    Toggle("Riskleri okudum, onaylıyorum", isOn: $model.ownerApproved)
                    Label(model.rehearsalPassed ? "Sentetik deneme geçti" : "Sentetik deneme henüz geçmedi",
                          systemImage: model.rehearsalPassed ? "checkmark.circle.fill" : "circle.dashed")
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
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { model.cancelPending() } }
                ToolbarItem(placement: .confirmationAction) { Button("Gönder") { model.confirmPending() } }
            }
        }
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
                }
                Section {
                    ForEach(model.chats.byRecent) { chat in
                        Button { model.openChat(chat.id); dismiss() } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(chat.title).foregroundStyle(Theme.text).lineLimit(1)
                                    Text(chat.updatedAt.formatted(.dateTime.day().month().hour().minute()) + " · \(chat.messages.count) mesaj")
                                        .font(.caption).foregroundStyle(Theme.muted)
                                }
                                Spacer()
                                if chat.id == model.chats.currentID {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                }
                            }
                        }
                        .swipeActions {
                            Button("Sil", role: .destructive) { model.deleteChat(chat.id) }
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
