import Foundation
import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif





enum TUSBooks {

    static func day(_ d: LocalDay, today: LocalDay? = nil) -> String {
        StudyTurkish.shortDate(d, today: today)
    }


    static func minutes(_ m: Int) -> String {
        let h = m / 60, r = m % 60
        if h == 0 { return String(r) + " dk" }
        return r == 0 ? String(h) + " sa" : String(h) + " sa " + String(r) + " dk"
    }

    static func title(_ id: RecordID?, _ catalog: StudyCatalog) -> String {
        guard let id else { return "Kitap" }
        return catalog.sources.first { $0.id == id.rawValue }?.title ?? "Kitap"
    }



    static func name(_ source: StudySourceDraft) -> String {
        let course = source.course.trimmingCharacters(in: .whitespaces)
        if course.isEmpty || source.title.localizedCaseInsensitiveContains(course) { return source.title }
        return course + " · " + source.title
    }

    static func topic(_ id: RecordID?, _ catalog: StudyCatalog) -> String? {
        guard let id else { return nil }
        return catalog.topics.first { $0.id == id.rawValue }?.title
    }

    static func pages(_ span: PageSpan) -> String {
        "sayfa " + String(span.first) + "–" + String(span.last)
    }


    static func subject(_ e: StudyReviewEntry, _ facts: StudyBookFacts) -> String {
        switch e.subject {
        case let .pages(_, span): return String(span.first) + "–" + String(span.last) + ". sayfalar"
        case .topic(let id): return topic(id, facts.catalog) ?? "konu"
        case .source: return "kitabın tamamı"
        case .wrongQuestion: return "yanlış sorular"
        }
    }


    static func progressLine(_ book: StudyBookShelf.Book, _ facts: StudyBookFacts) -> String {
        let percent = book.percent.map { "%" + String($0) + " · " } ?? ""
        switch book.place {
        case .start(let page): return "Başla: sayfa " + String(page)
        case .continueAt(let page): return percent + "sayfa " + StudyTurkish.ablative(page) + " devam"
        case .noPageLeft: return "Kayıtlı sayfalar kitabın sonuna geldi; ilk tur bittiyse işaretle"
        case .firstPassDone:
            var parts: [String] = []
            if let end = book.finishedOn { parts.append("Bitiş " + day(end, today: facts.today)) }
            if let next = book.upcoming.first {
                parts.append("sonraki tekrar " + day(next.dueDay, today: facts.today))
            } else if book.overdue.isEmpty && book.dueToday.isEmpty {
                parts.append("açık tekrar yok")
            }
            return parts.isEmpty ? "Tekrarlarla sürüyor" : parts.joined(separator: " · ")
        case .waiting(let after):
            let state = book.lastDay == nil ? "Başlanmadı" : (book.percent.map { "%" + String($0) } ?? "Başlandı")
            return state + " · " + title(after, facts.catalog) + " bitince"
        case .notStarted: return "Başlanmadı"
        }
    }





    static func reviewLine(_ book: StudyBookShelf.Book, _ facts: StudyBookFacts, held: Bool = false) -> String? {
        var parts: [String] = []
        let due = book.overdue.count + book.dueToday.count
        if held {
            if due > 0 { parts.append(String(due) + " tekrar bekliyor · doldurma bitince başlar") }
        } else if let e = book.overdue.first {
            let days = max(1, facts.today.days(since: e.dueDay))
            parts.append("Tekrar " + String(days) + " gün gecikti · " + subject(e, facts))
        } else if let e = book.dueToday.first {
            parts.append("Bugün tekrar · " + subject(e, facts))
        }
        if !held && due > 1 { parts.append(String(due - 1) + " tekrar daha") }
        if book.wrongQuestionsDue > 0 { parts.append(String(book.wrongQuestionsDue) + " yanlış soru bekliyor") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }


    static func reviewTint(_ book: StudyBookShelf.Book, held: Bool) -> Color {
        if held { return book.wrongQuestionsDue > 0 ? Theme.accent : Theme.muted }
        return book.overdue.isEmpty ? Theme.accent : Theme.warning
    }



    static func recordedStage(_ book: StudyBookShelf.Book, _ facts: StudyBookFacts) -> String? {
        let records = facts.records.filter { $0.sourceID == book.id && $0.day <= facts.today }
        guard let last = records.map(\.day).max() else { return nil }
        let latest = records.filter { $0.day == last }
        let phases = Set(latest.flatMap { $0.secondsByPhase.keys })
        guard !phases.isEmpty else { return "Son kayıt: aşama belirtilmedi" }
        guard phases.count == 1, let phase = phases.first else { return "Son kayıt günü: birden çok aşama" }
        let name: String
        switch phase {
        case .bookFilling: name = "Yeni sayfa (okuma)"
        case .firstLearning: name = "İlk öğrenme / okuma"
        case .video: name = "Video / Doldurma"
        case .questions: name = "Soru çözme"
        case .activeRecall: name = "Aktif hatırlama"
        case .review: name = "Tekrar"
        case .errorAnalysis: name = "Yanlış analizi"
        default: name = "Diğer"
        }
        return latest.contains(where: { $0.secondsByPhase.isEmpty })
            ? "Son kayıt günü: " + name + " · aşaması belirsiz kayıt da var"
            : "Son kayıt günü: " + name
    }




    static func role(_ role: StudyBookShelf.Role, guessed: Bool = false, filling: Bool = false) -> (String, Color)? {
        if filling {
            if case .finished = role {} else { return ("Şimdi dolduruluyor", Theme.currentAccent) }
        }
        switch role {
        case .main: return (guessed ? "Ana kitap (tahminî)" : "Ana kitap", Theme.currentAccent)
        case .queued: return ("Sırada", Theme.muted)
        case .finished: return ("İlk tur bitti", Theme.completed)
        case .unplanned: return nil
        }
    }




    static func read(_ workspace: PilotStudyWorkspace, on day: LocalDay) -> (facts: StudyBookFacts, shelf: StudyBookShelf)? {
        guard let facts = try? StudyBookFacts.read(workspace, on: day) else { return nil }
        return (facts, StudyBookShelf.make(facts))
    }


    static func done(_ shelf: StudyBookShelf) -> Set<UUID> {
        Set(shelf.books.filter(\.isFinished).map(\.id.rawValue))
    }

    static let noPageCount = "Sayfa sayısını eklersen yüzde ve bitiş tahmini görünür."


    static let fillingLine = "Doldurma sürüyor; okuma ve tekrarlar bütün kitaplar dolunca 1. sayfadan başlar."

    static let fillingBookLine = "Doldurma sürüyor; okuma ve tekrarlar bütün kitaplar dolunca başlar."

    static let fillingShelfNote = "Doldurma sürüyor: konu kitaplarında doldurma gösterilir; videoyla doldurulan sayfalar okuma sayılmaz, okuma bütün kitaplar dolunca başlar."



    static func fillingRowLine(_ b: StudyFillProgress.Book?) -> String {
        guard let b else { return "Doldurma sürüyor" }
        if b.isDone { return "Dolduruldu · okuma bütün kitaplar dolunca başlar" }
        var parts: [String] = []
        if let count = TUSFill.countLine(b) { parts.append(count) }
        if let p = b.fillPercent { parts.append("%\(p)") }
        if !b.chapters.isEmpty {
            parts.append(String(b.filledChapters) + "/" + String(b.chapters.count) + " bölüm doldu")
        }
        if let left = b.left {
            parts.append((b.leftIsApproximate ? "~" : "") + StudyBookDelivery.short(left) + " video kaldı")
        }
        return parts.isEmpty ? "Doldurma sürüyor" : "Doldurma · " + parts.joined(separator: " · ")
    }
}


struct TUSDayPlanCard: View {
    let workspace: PilotStudyWorkspace

    var busy = false

    var activeItemID: String? = nil
    var requestedFreeMinutes: Int? = nil
    var validateRequestedFreeMinutes: ((Int) -> Int?)? = nil
    @Binding var freeMinutes: Int?
    let start: @MainActor (StudyDayPlan.Item) -> Void



    var compact = false

    var leadItemID: String? = nil
    @AppStorage(TUSAgenda.reviewMinutesKey) private var reviewMinutes = 20
    @AppStorage(TUSAgenda.blockPagesKey) private var blockPages = 20
    @AppStorage(TUSAgenda.blockMinutesKey) private var blockMinutes = 60
    @AppStorage("tus.dayPlan.useMeasuredPace") private var useMeasuredPace = false
    @Environment(\.plannedStudyMinutes) private var planned
    @State private var showAll = false
    @State private var freeTimeIssue: String?

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 12) {
                if let day = try? LocalDay(planningDayContaining: context.date, in: .current),
                   let read = TUSBooks.read(workspace, on: day) {
                    if let count = (try? workspace.fillProgress(on: day))?.videoCountPlan {
                        countGoalRow(count, catalog: read.facts.catalog)
                    }




                    if let studied = StudyTimeToday.read(from: workspace, on: day).exactMinutes {
                        content(day: day, facts: read.facts, shelf: read.shelf, studied: studied)
                    } else {
                        Label("Bugünün planı", systemImage: "list.number").font(.headline)
                        Label("Çalışma süresi tam doğrulanamadı; kalan süre ve bu süreye göre yeni çalışma önerisi hesaplanmadı.", systemImage: "exclamationmark.triangle")
                            .font(.subheadline).foregroundStyle(Theme.warning)
                        if let cards = workspace.cardDaySummary(on: day), cards.total > 0 {
                            cardRow(cards)
                        }
                        NavigationLink(value: StudyPilotPage.reviews) {
                            Label("Mevcut tekrarları gör", systemImage: "calendar.badge.clock")
                        }.buttonStyle(.bordered)
                    }
                } else {
                    Label("Bugünün planı", systemImage: "list.number").font(.headline)
                    Label("Kayıtlar doğrulanamadı.", systemImage: "exclamationmark.triangle")
                        .font(.subheadline).foregroundStyle(Theme.warning)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        }
    }

    @ViewBuilder
    private func countGoalRow(_ count: StudyFillVideoCountPlan, catalog: StudyCatalog) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label("Bugünkü video adedi: \(count.recordedToday)/\(count.goal)", systemImage: count.remainingGoal == 0 ? "checkmark.circle.fill" : "number.circle")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(count.remainingGoal == 0 ? Theme.completed : Theme.currentAccent)
            if count.remainingGoal == 0 {
                Text("Adet hedefi tamamlandı; süre ve çalışma kayıtları ayrı.").font(.caption)
            } else {
                ForEach(count.assignments, id: \.book) { item in
                    NavigationLink(value: StudyPilotPage.book(item.book.rawValue)) {
                        Text(TUSBooks.title(item.book, catalog) + " · \(item.count) video")
                    }.font(.caption)
                }
                if let id = count.needsCountsFor {
                    NavigationLink(value: StudyPilotPage.book(id.rawValue)) {
                        Text(TUSBooks.title(id, catalog) + " · önce video adetlerini yaz")
                    }.font(.caption)
                } else if count.assignments.reduce(0, { $0 + $1.count }) < count.remainingGoal {
                    Text("Bilinen kalan video adedi günlük hedefinden az.").font(.caption)
                }
            }
            Text("Yalnız bugün ayrıca kaydettiğin adet sayılır; bu hedef dakika veya yeni timer bloğu üretmez.")
                .font(.caption).foregroundStyle(Theme.muted)
        }.padding(10)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
    }

    @ViewBuilder
    private func content(day: LocalDay, facts: StudyBookFacts, shelf: StudyBookShelf, studied: Int) -> some View {


        let dayMinutes: Int? = TUSGoal.today(planned: planned)
        let cards = workspace.cardDaySummary(on: day)

        let freeCeiling: Int? = requestedFreeMinutes.map { min($0, freeMinutes ?? $0) } ?? freeMinutes
        let plan = Self.plan(facts, shelf: shelf, studied: studied, dayMinutes: dayMinutes, freeCeiling: freeCeiling,
                             cards: cards, useMeasuredPace: useMeasuredPace)
        Label(headline(dayMinutes: dayMinutes, studied: studied), systemImage: "list.number").font(.headline)
        if !compact {
            DisclosureGroup("Sayfa önerisi ayarı") {
                Toggle("Kaydedilmiş hızımı önerilerde kullan", isOn: $useMeasuredPace)
                Text("Yeterli kayıt varsa yalnız yeni sayfa önerisi değişir. Çalışma kaydın ve onaylı gün planın değişmez.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }.font(.subheadline)
        }
        if facts.catalog.sources.isEmpty {
            Text("Önce kitaplarını ekle. Plan, kitaplarından ve kayıtlarından hazırlanır.")
                .font(.subheadline).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            NavigationLink(value: StudyPilotPage.catalog) {
                Label("Kitap ekle", systemImage: "plus.circle")
            }
            .buttonStyle(.bordered)
        } else {
            planBody(plan, facts: facts, shelf: shelf, dayMinutes: dayMinutes, cards: cards)
        }
    }



    static func plan(_ facts: StudyBookFacts, shelf: StudyBookShelf, studied: Int, dayMinutes: Int?,
                     freeCeiling: Int? = nil, cards: CardDaySummary?, useMeasuredPace: Bool) -> StudyDayPlan {
        let settings = StudyDayPlan.Settings(reviewMinutes: TUSAgenda.setting(TUSAgenda.reviewMinutesKey, 20, TUSAgenda.reviewChoices),
                                             blockPages: TUSAgenda.setting(TUSAgenda.blockPagesKey, 20, TUSAgenda.pageChoices),
                                             blockMinutes: TUSAgenda.setting(TUSAgenda.blockMinutesKey, 60, TUSAgenda.blockMinuteChoices), useMeasuredPace: useMeasuredPace)


        let cardMinutes = cards?.dayMinutes ?? 0


        let capacity: Int = StudyDayPlan.todayCapacity(dayMinutes: dayMinutes, studied: studied, cardMinutes: cardMinutes)
            ?? (freeCeiling ?? 0)
        return StudyDayPlan.make(facts, shelf: shelf, capacity: capacity, settings: settings)
    }




    @ViewBuilder
    private func cardRow(_ cards: CardDaySummary) -> some View {
        NavigationLink(value: StudyPilotPage.cardStudy) {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.on.rectangle.angled").foregroundStyle(Theme.accent)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Önce kartlar — " + String(cards.total) + " kart").font(.subheadline.weight(.semibold))
                    Text(cardDetail(cards)).font(.caption).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.separator, lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }

    private func cardDetail(_ cards: CardDaySummary) -> String {
        var parts: [String] = []
        if cards.due > 0 { parts.append(String(cards.due) + " tekrar") }
        if cards.new > 0 { parts.append(String(cards.new) + " yeni") }
        parts.append("yaklaşık " + String(cards.estimatedMinutes) + " dk")
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func planBody(_ plan: StudyDayPlan, facts: StudyBookFacts, shelf: StudyBookShelf, dayMinutes: Int?,
                          cards: CardDaySummary?) -> some View {
        if !shelf.planIsSet {
            NavigationLink(value: StudyPilotPage.bookOrder) {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.up.arrow.down").foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Önce kitap sırasını belirle").font(.subheadline.weight(.semibold))
                        Text("Yeni sayfalar sıradaki ilk kitaptan gelir.").font(.caption).foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                .padding(12)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.separator, lineWidth: 0.5))
            }
            .buttonStyle(.plain)
        }
        mainLine(plan, facts: facts, shelf: shelf)
        if plan.needsQuestionCounts, let main = shelf.main {

            NavigationLink(value: StudyPilotPage.book(main.id.rawValue)) {
                HStack(spacing: 10) {
                    Image(systemName: "number.circle").foregroundStyle(Theme.warning)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Soru sayılarını gir").font(.subheadline.weight(.semibold))
                        Text(TUSBooks.title(main.id, facts.catalog) + " soru kitabında Bilmeden Olmaz / Çözmeden Olmaz sayıları eksik; plan bu kitaptan soru çıkaramıyor.")
                            .font(.caption).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                .padding(12)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.warning, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        if !compact || requestedFreeMinutes != nil || freeMinutes != nil {
            freeTimeSuggestion(plan, facts: facts, cards: cards)
        }
        if dayMinutes == nil {
            Text(TUSGoal.notSetText)
                .font(.subheadline).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        if busy && !compact {
            Label("Açık bir sayacın var; önce onu bitirip kaydet.", systemImage: "timer")
                .font(.caption.weight(.medium)).foregroundStyle(Theme.warning)
                .fixedSize(horizontal: false, vertical: true)
        }

        if let dayMinutes, (cards?.total ?? 0) == 0, let empty = emptyText(plan, shelf: shelf, dayMinutes: dayMinutes) {
            Text(empty).font(.subheadline).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let cards, cards.total > 0 {
            cardRow(cards)
        } else if let cards, cards.answered > 0 {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.completed)
                Text("Kartlar bitti (" + String(cards.answered) + " kart)").foregroundStyle(Theme.text)
            }
            .font(.subheadline.weight(.medium))
            .accessibilityElement(children: .combine)
        }
        let shortLimit: Int = compact ? 3 : StudyDayPlan.visibleLimit

        let all: (shown: [StudyDayPlan.Item], more: Int) = plan.visible(limit: showAll ? plan.items.count : shortLimit)
        let visible: (shown: [StudyDayPlan.Item], more: Int) = dayMinutes == nil ? ([], 0) : all
        ForEach(Array(visible.shown.enumerated()), id: \.element.id) { pair in
            row(pair.element, index: pair.offset, count: plan.items.count, facts: facts, guessed: plan.mainIsGuess)
        }
        if visible.more > 0 {
            Button { showAll = true } label: { Text("+" + String(visible.more) + " daha") }
                .font(.subheadline.weight(.medium))
        } else if dayMinutes != nil && showAll && plan.items.count > shortLimit {
            Button { showAll = false } label: { Text("Daha az göster") }
                .font(.subheadline)
        }
        if (dayMinutes ?? 0) > 0, plan.laterReviews > 0 {
            Text(String(plan.laterReviews) + " tekrar bugüne sığmadı. Silinmez; sonraki günlerin planına sırayla girer.")
                .font(.caption).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        if compact {
            NavigationLink(value: StudyPilotPage.plan) {
                Label("Planın tamamı ve ayarları", systemImage: "list.bullet")
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }
        }
    }



    @ViewBuilder
    private func freeTimeSuggestion(_ plan: StudyDayPlan, facts: StudyBookFacts, cards: CardDaySummary?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Boş vaktim var").font(.subheadline.weight(.semibold))
            HStack {
                ForEach([5, 15, 30], id: \.self) { minutes in
                    Button("\(minutes) dk") {
                        if let validateRequestedFreeMinutes, let allowed = validateRequestedFreeMinutes(minutes), allowed > 0 {
                            freeMinutes = min(minutes, allowed); freeTimeIssue = nil
                        } else if validateRequestedFreeMinutes != nil {
                            freeTimeIssue = "Uygun boş zaman doğrulanamadı; Bugün ekranından yenile."
                            freeMinutes = nil
                        } else { freeMinutes = minutes; freeTimeIssue = nil }
                    }
                        .buttonStyle(.bordered)
                        .tint((freeMinutes ?? requestedFreeMinutes) == minutes ? Theme.currentAccent : Theme.muted)
                        .disabled(busy || (requestedFreeMinutes.map { minutes > $0 } ?? false))
                }
            }
            if let freeTimeIssue { Text(freeTimeIssue).font(.caption).foregroundStyle(Theme.warning) }
            let ceiling = requestedFreeMinutes.map { min($0, freeMinutes ?? $0) } ?? freeMinutes
            if let requested = ceiling, (1...30).contains(requested) {
                if busy {
                    Text("Önce açık çalışmayı kaydet.").font(.caption).foregroundStyle(Theme.muted)
                } else if facts.records.contains(where: { $0.day == facts.today && $0.totalSeconds == nil }) {
                    Text("Bugünün bazı çalışma süreleri bilinmiyor; süreden türetilen öneri verilmedi.").font(.caption).foregroundStyle(Theme.muted)
                } else if let cards, cards.total > 0, cards.estimatedMinutes <= requested {
                    if validateRequestedFreeMinutes == nil {
                        cardRow(cards)
                    } else {
                        Text("Kartlar yaklaşık \(cards.estimatedMinutes) dk. Başlamadan önce geçerli boş vaktini kontrol et; aşağıdaki kartlar ekranından açabilirsin.")
                            .font(.caption).foregroundStyle(Theme.muted)
                    }
                } else if let item = plan.items.first(where: { $0.kind.startsTimer && $0.source != nil && $0.minutes <= requested }) {
                    Text(Self.titleText(item, facts: facts) + " · " + Self.detail(item, facts: facts, guessed: plan.mainIsGuess))
                        .font(.caption)
                    Button("Yaklaşık \(item.minutes) dk başla") {
                        if let validateRequestedFreeMinutes {
                            guard let allowed = validateRequestedFreeMinutes(requested), allowed >= item.minutes else {
                                freeTimeIssue = "Boş zaman değişti; güncel süreyi yeniden seç."; return
                            }
                        }
                        freeTimeIssue = nil; start(item)
                    }.buttonStyle(ThemePrimaryButtonStyle())
                    Text("Bu öneri mevcut plandan seçildi; diğer tekrarların vadesi değişmez.")
                        .font(.caption).foregroundStyle(Theme.muted)
                } else {
                    Text("Bu süreye güvenle sığan kayıtlı çalışma yok. Daha uzun bir süre seçebilirsin.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    @ViewBuilder
    private func mainLine(_ plan: StudyDayPlan, facts: StudyBookFacts, shelf: StudyBookShelf) -> some View {
        if plan.fillingActive {

            Text(TUSBooks.fillingLine + (plan.heldReviews > 0
                 ? " Bekleyen " + String(plan.heldReviews) + " tekrar silinmez; doldurma bitince plana girer." : ""))
                .font(.caption).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        } else if let main = shelf.main {
            VStack(alignment: .leading, spacing: 2) {
                Text("Ana kitap: " + TUSBooks.title(main.id, facts.catalog)
                     + (plan.mainIsGuess ? " (tahminî: son çalıştığın kitap)" : "")
                     + (plan.mainBookEnds ? " · bugünkü sayfalarla ilk tur bitiyor" : ""))
                if let finish = main.estimatedFinish {
                    Text("Bu hızla tahmini bitiş: " + StudyTurkish.date(finish))
                } else if main.pageCount == nil {
                    Text(TUSBooks.noPageCount)
                }
            }
            .font(.caption).foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("Ana kitap yok. Yeni sayfalar için kitap sırasını belirle.")
                .font(.caption).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func headline(dayMinutes: Int?, studied: Int) -> String {
        guard let dayMinutes, dayMinutes > 0 else { return "Bugünün planı" }
        if studied <= 0 { return StudyTurkish.durationAdjective(dayMinutes) + " çalışma planın hazır" }
        let left = dayMinutes - studied
        return left > 0 ? "Kalan " + StudyTurkish.duration(left) + " için plan" : "Bugünün planı"
    }

    private func emptyText(_ plan: StudyDayPlan, shelf: StudyBookShelf, dayMinutes: Int) -> String? {
        guard plan.items.isEmpty else { return nil }
        if dayMinutes <= 0 {
            return "Bugünün planında TUS süresi yok. Bekleyen tekrarlar silinmez, sonraki günlere kalır."
        }
        if plan.capacity <= 0 {
            return "Bugünkü hedefine ulaştın. Devam etmek istersen kitabından devam edebilirsin."
        }

        guard plan.later.isEmpty else { return nil }

        if plan.needsQuestionCounts { return nil }

        if plan.fillingActive && plan.capacity >= StudyDayPlan.minimumNewMinutes { return "Kalan bölümlerin video süresi veya video adedi bitti; dolduysa Doldurma'da 'Dolduruldu' diye işaretle." }
        if shelf.main == nil { return "Bugün tekrar yok." }   // "Ana kitap yok" is said above
        return "Bugün için bir şey kalmadı."
    }

    private func label(_ index: Int, _ count: Int, _ item: StudyDayPlan.Item) -> String {
        let step = index == 0 ? "Şimdi yap" : index == count - 1 ? "Son olarak" : "Ardından"
        return step + " — " + TUSBooks.minutes(item.minutes)
    }

    static func titleText(_ item: StudyDayPlan.Item, facts: StudyBookFacts) -> String {
        let book = TUSBooks.title(item.source, facts.catalog)
        if case let .wrongQuestions(count, _) = item.kind {
            let name = item.source.map { TUSWrongs.book($0.rawValue, facts.catalog) } ?? "Atanmamış"
            return name + " · " + String(count) + " yanlış soru"
        }

        if case let .questions(_, count) = item.kind {
            let path = item.topic.flatMap { facts.catalog.topicPath($0.rawValue) } ?? []
            return ([book] + path + [String(count) + " soru"]).joined(separator: " · ")
        }
        return book + (TUSBooks.topic(item.topic, facts.catalog).map { " · " + $0 } ?? "")
    }

    static func detail(_ item: StudyDayPlan.Item, facts: StudyBookFacts, guessed: Bool) -> String {
        var parts: [String] = []
        switch item.kind {
        case let .review(number, late):
            if let p = item.pages { parts.append(String(p.first) + "–" + String(p.last) + ". sayfalar") }
            parts.append(String(number) + ". tekrar")
            if let last = item.lastStudied { parts.append("son çalışma " + TUSBooks.day(last, today: facts.today)) }
            parts.append(late > 0 ? String(late) + " gün gecikti" : "bugün tekrar etmen gerekiyor")
        case .newPages:
            if let p = item.pages { parts.append(TUSBooks.pages(p)) }
            parts.append("yeni sayfalar")
            if guessed { parts.append("tahminî: son çalıştığın kitap") }
        case let .video(left):
            parts.append("video / doldurma")
            if let left { parts.append("bölümde kalan " + StudyBookDelivery.short(left)) }
            if item.topic == nil { parts.append("kitabın tamamı") }
        case .questions:
            parts.append("soru çöz; doğru/yanlış/boş kaydet")
        case let .wrongQuestions(_, late):
            parts.append("yanlış defterinde çöz")
            if late > 0 { parts.append(String(late) + " gün gecikti") }
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func row(_ item: StudyDayPlan.Item, index: Int, count: Int, facts: StudyBookFacts, guessed: Bool) -> some View {
        let highlighted = item.id == activeItemID || (activeItemID == nil && index == 0)
        VStack(alignment: .leading, spacing: 6) {
            Text(label(index, count, item)).font(.caption.weight(.semibold))
                .foregroundStyle(highlighted ? Theme.currentAccent : Theme.muted)
            Text(Self.titleText(item, facts: facts)).font(.subheadline.weight(.semibold))
            Text(Self.detail(item, facts: facts, guessed: guessed)).font(.caption).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if !item.kind.startsTimer {
                NavigationLink(value: StudyPilotPage.wrong) {
                    Label("Yanlış defterinde çöz", systemImage: "book.closed")
                }
                .buttonStyle(.bordered).controlSize(.small)
            } else if item.id == activeItemID {
                Label("Sayaç başladı · bitirince kaydet", systemImage: "timer")
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.currentAccent)
            } else if item.source != nil && item.id == leadItemID {

                EmptyView()
            } else if item.source != nil {
                if index == 0 && !compact {
                    Button { start(item) } label: {
                        Label("Çalışmaya başla", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ThemePrimaryButtonStyle()).disabled(busy)
                } else {
                    Button { start(item) } label: { Label("Bunu başlat", systemImage: "play") }
                        .buttonStyle(.bordered).controlSize(.small).disabled(busy)
                }
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(highlighted ? Theme.current : Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

        .padding(.leading, 15)
        .background(alignment: .leading) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(highlighted ? Theme.currentAccent : Theme.rail)
                .frame(width: 5)
                .accessibilityHidden(true)
        }
    }
}


struct TUSShelfCard: View {
    let workspace: PilotStudyWorkspace
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        TimelineView(.everyMinute) { context in
            if let day = try? LocalDay(planningDayContaining: context.date, in: .current),
               let read = TUSBooks.read(workspace, on: day), !read.shelf.books.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Kitaplarım", systemImage: "books.vertical").font(.headline)
                        Spacer()
                        NavigationLink(value: StudyPilotPage.bookOrder) {
                            Label("Sıra", systemImage: "arrow.up.arrow.down").font(.subheadline)
                        }
                    }


                    let fill = StudyFillProgress.make(read.facts)
                    ForEach(read.shelf.books) { book in
                        NavigationLink(value: StudyPilotPage.book(book.id.rawValue)) {
                            row(book, facts: read.facts, guessed: read.shelf.mainIsGuess,
                                held: fill.holdsReviews(of: book.id), filling: fill.book(book.id))
                        }
                        .buttonStyle(.plain)
                    }
                    if fill.fillingActive {
                        Text(TUSBooks.fillingShelfNote)
                            .font(.caption2).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !read.shelf.planIsSet, read.shelf.main == nil {
                        Text("Ana kitap yok. Yeni sayfalar için kitap sırasını belirle.")
                            .font(.caption2).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if read.shelf.books.contains(where: { $0.pageCount == nil && ($0.role == .main || $0.lastDay != nil) }) {
                        Text(TUSBooks.noPageCount + " Kitaba dokun.")
                            .font(.caption2).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
            }
        }
    }




    private func row(_ book: StudyBookShelf.Book, facts: StudyBookFacts, guessed: Bool, held: Bool,
                     filling: StudyFillProgress.Book?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            TUSBookCover(source: facts.catalog.sources.first { $0.id == book.id.rawValue })
            rowText(book, facts: facts, guessed: guessed, held: held, filling: filling)
        }
        .padding(12)
        .background(book.role == .main ? Theme.current : Theme.background, in: RoundedRectangle(cornerRadius: Theme.tileRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.tileRadius).strokeBorder(Theme.separator, lineWidth: 0.5))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func rowText(_ book: StudyBookShelf.Book, facts: StudyBookFacts, guessed: Bool, held: Bool,
                         filling: StudyFillProgress.Book?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Text(TUSBooks.title(book.id, facts.catalog)).font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                if let badge = TUSBooks.role(book.role, guessed: guessed,
                                                 filling: held && filling.map { !$0.isDone && $0.kind != .questions } == true) {
                    HStack(spacing: 4) {
                        if book.isFinished { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.completed) }
                        Text(badge.0).foregroundStyle(book.isFinished ? Theme.text : badge.1)
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(book.role == .main ? Theme.current : (book.isFinished ? Theme.completedSurface : Theme.background), in: RoundedRectangle(cornerRadius: 8))
                    .fixedSize(horizontal: false, vertical: true)
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
            if held {
                if let p = filling?.fillPercent {
                    HStack {
                        ProgressView(value: Double(p), total: 100)
                            .tint(Theme.currentAccent)
                            .accessibilityLabel("Doldurma ilerlemesi")
                        Text("Doldurma %\(p)").font(.caption.weight(.semibold)).monospacedDigit()
                    }
                }
            } else if let p = book.percent, !book.isFinished {
                HStack {
                    ProgressView(value: Double(p), total: 100)
                        .tint(book.role == .main ? Theme.currentAccent : Theme.accent)
                    Text("%\(p)").font(.caption.weight(.semibold)).monospacedDigit()
                }
            }
            if let stage = TUSBooks.recordedStage(book, facts) {
                Text(stage).font(.caption.weight(.medium)).foregroundStyle(Theme.muted)
            }
            Text(held ? TUSBooks.fillingRowLine(filling) : TUSBooks.progressLine(book, facts))
                .font(.caption).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if let review = TUSBooks.reviewLine(book, facts, held: held) {
                Text(review)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(TUSBooks.reviewTint(book, held: held))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !held, book.role == .main, let finish = book.estimatedFinish {
                Text("Tahmini bitiş: " + StudyTurkish.date(finish))
                    .font(.caption2).foregroundStyle(Theme.muted)
            }
        }
    }
}



struct TUSBookCover: View {
    let source: StudySourceDraft?
    var large = false
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 40

    var body: some View {
        let w: CGFloat = large ? width * 1.5 : width
        Text(Self.initials(source))
            .font((large ? Font.title3 : Font.subheadline).weight(.bold))
            .foregroundStyle(Theme.currentAccent)
            .minimumScaleFactor(0.6).lineLimit(1)
            .frame(width: w, height: w * 1.35)
            .background(Theme.current, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.separator, lineWidth: 0.5))
            .accessibilityHidden(true)
    }


    static func initials(_ source: StudySourceDraft?) -> String {
        guard let source else { return "·" }
        let base: String = source.course.trimmingCharacters(in: .whitespaces).isEmpty ? source.title : source.course
        let words: [Substring] = base.split(whereSeparator: { !$0.isLetter })
        let letters: [Character] = words.prefix(2).compactMap { $0.first }
        if letters.count >= 2 { return String(letters).uppercased(with: Locale(identifier: "tr_TR")) }
        let single: String = String(words.first?.prefix(2) ?? "")
        return single.isEmpty ? "·" : single.uppercased(with: Locale(identifier: "tr_TR"))
    }
}


struct TUSBookDetail: View {
    let workspace: PilotStudyWorkspace
    let source: UUID
    let commit: @MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool

    var startVideo: ((UUID, UUID?) -> Void)? = nil

    var showTimer: (() -> Void)? = nil

    var primary: TUSBookAction? = nil
    @State private var pageText = ""
    @State private var pageMessage: String?
    @FocusState private var pagesFocused: Bool


    @State private var second: StudyRoadmap.Coverage?
    @State private var secondOpen = false


    private struct RoundKey: Equatable {
        let day: LocalDay
        let records: Int
        let finished: Bool
        let held: Bool
    }


    static let maximumPages = 20_000

    var body: some View {
        if let day = try? LocalDay(planningDayContaining: Date(), in: .current),
           let read = TUSBooks.read(workspace, on: day),
           let book = read.shelf.books.first(where: { $0.id.rawValue == source }) {
            sections(book, facts: read.facts, shelf: read.shelf, fill: StudyFillProgress.make(read.facts), day: day)
        } else {
            Section { Label("Kitap ya da kayıtlar doğrulanamadı.", systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning) }
        }
    }

    @ViewBuilder
    private func sections(_ book: StudyBookShelf.Book, facts: StudyBookFacts, shelf: StudyBookShelf,
                          fill: StudyFillProgress, day: LocalDay) -> some View {
        let history = StudyBookHistory.make(facts, source: book.id)


        let held = fill.holdsReviews(of: book.id)
        let filling: StudyFillProgress.Book? = fill.book(book.id)
        let questions = workspace.isQuestionBook(source)






        bookHeader(book, facts: facts, filling: filling, held: held)
            .task(id: RoundKey(day: day, records: facts.records.count, finished: book.isFinished, held: held)) {
                guard book.isFinished, !held, !questions else { second = nil; secondOpen = false; return }
                let roadmap: StudyRoadmap = StudyRoadmap.make(facts, exam: TUSExam.day)
                second = roadmap.books.first { $0.id == book.id }?.second
                secondOpen = roadmap.secondStartsAfter != nil
            }
        Section {
            if !questions {
                TUSBookFillFacts(workspace: workspace, source: source, commit: commit)
            }
            HStack {
                Text("Sayfa sayısı")
                Spacer(minLength: 8)
                TextField("yok", text: $pageText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 110)
                    .focused($pagesFocused)
                    .onSubmit { savePageCount(facts: facts) }
                    .accessibilityIdentifier("book-page-count")
            }
            if let pageMessage {
                Text(pageMessage).font(.caption).foregroundStyle(Theme.warning)
            }
        }
        .onAppear { if pageText.isEmpty, let count = book.pageCount { pageText = String(count) } }

        .onChange(of: pagesFocused) { _, focused in if !focused { savePageCount(facts: facts) } }

        if !questions {
            Section { TUSBookTargetRows(workspace: workspace, source: source, commit: commit) }
        }

        TUSFillSection(workspace: workspace, source: source, commit: commit, startVideo: startVideo, showTimer: showTimer)

        Section {
            if !history.topics.isEmpty {


                DisclosureGroup("Konular") {
                    ForEach(history.topics, id: \.id) { t in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.title).font(.subheadline.weight(t.depth == 0 ? .semibold : .regular))
                                Text(topicLine(t, today: day)).font(.caption).foregroundStyle(Theme.muted)
                            }
                            Spacer(minLength: 8)

                            if let mark = Self.recallMark(t.lastRecall) {
                                Text(mark.name).font(.caption.weight(.semibold)).foregroundStyle(mark.tint)
                            }
                        }
                        .padding(.leading, CGFloat(min(t.depth, 4)) * 14)
                    }
                }
                .accessibilityIdentifier("book-topics")
            }
            DisclosureGroup("Geçmiş") {
                if history.days.isEmpty {
                    Text("Bu kitapta henüz kayıt yok.").foregroundStyle(Theme.muted)
                }
                ForEach(history.days.prefix(60), id: \.day) { d in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(TUSBooks.day(d.day, today: day)).font(.subheadline.weight(.medium))
                        Text(dayLine(d, facts: facts)).font(.caption).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .accessibilityIdentifier("book-history")
            DisclosureGroup("Diğer") {
                otherRows(book, facts: facts, shelf: shelf, fill: fill, held: held, questions: questions, day: day)
            }
            .accessibilityIdentifier("book-other")
        }
    }



    @ViewBuilder
    private func otherRows(_ book: StudyBookShelf.Book, facts: StudyBookFacts, shelf: StudyBookShelf,
                           fill: StudyFillProgress, held: Bool, questions: Bool, day: LocalDay) -> some View {
        TUSBookFillOther(workspace: workspace, source: source, showFillMark: held, commit: commit)
        let showFirstMark = !questions && !held && !secondOpen
        if showFirstMark { firstRoundMark(book, day: day) }
        DisclosureGroup("İstatistik") {
            if let b = fill.book(book.id), !b.chapters.isEmpty, !questions {
                LabeledContent("Dolan bölüm", value: String(b.filledChapters) + " / " + String(b.chapters.count))
            }
            if !held, let count = book.pageCount {
                LabeledContent("Okunan", value: String(book.pagesRead) + " / " + String(count) + " sayfa")
            } else if !held && book.pagesRead > 0 {
                LabeledContent("Okunan", value: String(book.pagesRead) + " sayfa")
            }
            if let end = book.finishedOn {
                LabeledContent("İlk tur bitişi", value: StudyTurkish.date(end))
            }
            if let first = book.firstDay, let last = book.lastDay {
                LabeledContent("Çalışma", value: first == last ? TUSBooks.day(first, today: day)
                               : TUSBooks.day(first, today: day) + " – " + TUSBooks.day(last, today: day))
            }
            if book.minutes > 0 { LabeledContent("Toplam süre", value: TUSBooks.minutes(book.minutes)) }
            if let pace = StudyMeasuredPace.make(records: facts.records, source: book.id, on: day, unit: .answeredQuestions),
               (1...1200).contains(pace.minutesPerTen) {
                LabeledContent("10 soru (tahmin)", value: TodayText.duration(Int(pace.minutesPerTen.rounded())))
            }
            if !book.overdue.isEmpty || !book.dueToday.isEmpty || !book.upcoming.isEmpty {
                LabeledContent("Tekrarlar", value: reviewSummary(book, held: held))
            }
        }
        .accessibilityIdentifier("book-statistics")


        let canMakeMain = !questions && book.role != .main && !book.isFinished
        let otherFirstMark = !showFirstMark && (workspace.bookPlan?.finishedDay(source) != nil || !book.isFinished)
        let otherFillMark = !held && TUSBookFillMark.applies(workspace, source)
        let hasTarget = !questions && workspace.fillStage?.book(source)?.target != nil
        let hasNote = !questions && workspace.fillStage?.book(source)?.remaining != nil && fill.book(book.id)?.isDone == false
        if canMakeMain || otherFirstMark || otherFillMark || hasTarget || hasNote {
            DisclosureGroup("Başka işlemler") {

                if canMakeMain {
                    Button { setPlan { $0.makingMain(source, done: TUSBooks.done(shelf)) } } label: {
                        Label("Ana kitap yap", systemImage: "star")
                    }
                }
                if otherFillMark { TUSBookFillMark(workspace: workspace, source: source, commit: commit) }
                if otherFirstMark { firstRoundMark(book, day: day) }
                if hasNote {
                    Button("Kalanı sil", role: .destructive) {
                        _ = commit { try $0.setRemaining(nil, source: self.source, chapter: nil, on: day) }
                    }
                }
                if hasTarget {
                    Button("Hedef günü kaldır", role: .destructive) {
                        _ = commit { try $0.setBookTarget(nil, source: self.source) }
                    }
                }
            }
            .accessibilityIdentifier("book-more-actions")
        }
    }

    @ViewBuilder private func firstRoundMark(_ book: StudyBookShelf.Book, day: LocalDay) -> some View {
        if workspace.bookPlan?.finishedDay(source) != nil {
            Button { setPlan { $0.unmarking(source) } } label: {
                Label("İlk tur bitti işaretini kaldır", systemImage: "arrow.uturn.backward")
            }
        } else if !book.isFinished {
            Button { setPlan { $0.marking(source, finishedOn: day) } } label: {
                Label("İlk tur bitti", systemImage: "checkmark.seal")
            }
        }
    }





    private func bookHeader(_ book: StudyBookShelf.Book, facts: StudyBookFacts, filling: StudyFillProgress.Book?,
                            held: Bool) -> some View {
        let draft: StudySourceDraft? = workspace.journal.catalog.sources.first { $0.id == source }
        let course: String = draft?.course.trimmingCharacters(in: .whitespaces) ?? ""
        let fillPercent: Int? = held ? filling?.fillPercent : nil
        let inSecond: Bool = !held && book.isFinished && secondOpen && second != nil
        let percent: Int? = held ? fillPercent : (inSecond ? second?.percent : (book.isFinished ? nil : book.percent))
        let line: String = inSecond
            ? "2. tur · " + String(second?.done ?? 0) + " / " + String(second?.total ?? 0) + " sayfa"
            : Self.progressText(book, facts: facts, filling: filling, held: held)

        var behind: [String] = []
        if !held, filling?.kind == .subject, filling?.isDone == true { behind.append("Doldurma bitti") }
        if !held, book.isFinished, inSecond { behind.append("1. tur bitti") }
        return Section {
            HStack(alignment: .center, spacing: 14) {
                TUSBookCover(source: draft, large: true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(course.isEmpty ? "Ders belirtilmedi" : course)
                        .font(.headline).foregroundStyle(course.isEmpty ? Theme.muted : Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    if !line.isEmpty {
                        Text(line).font(.subheadline).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("book-progress-line")
                    }
                    if !behind.isEmpty {
                        Text(behind.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.completed)
                    }
                }
            }
            .listRowSeparator(.hidden)
            if let percent {
                ProgressView(value: Double(percent), total: 100)
                    .tint(Theme.currentAccent)
                    .accessibilityLabel(held ? "Doldurma ilerlemesi" : "Kaydedilmiş sayfa ilerlemesi")
                    .listRowSeparator(.hidden)
            }
            if let primary { primaryRow(primary) }
        }
    }


    static func recallMark(_ recall: RecallRating?) -> (tint: Color, name: String)? {
        switch recall {
        case .one?, .two?: return (Theme.warning, "Zayıf")
        case .three?: return (Theme.text, "Orta")
        case .four?, .five?: return (Theme.completed, "Güçlü")
        case nil: return nil
        }
    }



    static func progressText(_ book: StudyBookShelf.Book, facts: StudyBookFacts, filling: StudyFillProgress.Book?,
                             held: Bool) -> String {
        if let filling, filling.kind == .questions, let day = TUSFill.day() { return TUSFill.summary(filling, today: day) }
        guard held, let filling else { return TUSBooks.progressLine(book, facts) }
        if filling.isDone { return "Dolduruldu" }
        var parts: [String] = []
        if let p = filling.fillPercent { parts.append("%" + String(p) + " doldu") }
        if let left = filling.left { parts.append("kalan " + (filling.leftIsApproximate ? "~" : "") + StudyBookDelivery.short(left)) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func primaryRow(_ primary: TUSBookAction) -> some View {
        if let action = primary.action {
            Button(action: action) {
                Label(primary.title, systemImage: primary.systemImage)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(ThemePrimaryButtonStyle())
        }
        if let note = primary.note {
            Text(note).font(.footnote).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func reviewSummary(_ book: StudyBookShelf.Book, held: Bool) -> String {
        var parts: [String] = []
        let waiting = book.overdue.count + book.dueToday.count
        if held {
            if waiting > 0 { parts.append(String(waiting) + " bekliyor") }
        } else {
            if !book.overdue.isEmpty { parts.append(String(book.overdue.count) + " gecikmiş") }
            if !book.dueToday.isEmpty { parts.append(String(book.dueToday.count) + " bugün") }
        }
        if !book.upcoming.isEmpty { parts.append(String(book.upcoming.count) + " ileride") }
        return parts.joined(separator: " · ")
    }

    private func topicLine(_ t: StudyBookHistory.Topic, today: LocalDay) -> String {
        guard t.days > 0 || t.lastRecall != nil else {
            return t.nextReview.map { "Çalışılmadı · tekrar " + TUSBooks.day($0, today: today) } ?? "Çalışılmadı"
        }
        var parts = [String(t.days) + " gün çalışıldı"]
        if let last = t.lastDay { parts.append("son " + TUSBooks.day(last, today: today)) }
        if let next = t.nextReview { parts.append("sonraki tekrar " + TUSBooks.day(next, today: today)) }
        return parts.joined(separator: " · ")
    }

    private func dayLine(_ d: StudyBookHistory.Day, facts: StudyBookFacts) -> String {
        var parts: [String] = []
        if d.minutes > 0 { parts.append(TUSBooks.minutes(d.minutes)) }
        if !d.pages.isEmpty { parts.append("s. " + d.pages.map { String($0.first) + "–" + String($0.last) }.joined(separator: ", ")) }
        let names = d.topics.compactMap { TUSBooks.topic($0, facts.catalog) }
        if !names.isEmpty { parts.append(names.joined(separator: ", ")) }
        if let q = d.questions { parts.append(String(q.correct) + " doğru / " + String(q.incorrect) + " yanlış / " + String(q.blank) + " boş") }
        if d.reviewsDone > 0 { parts.append(String(d.reviewsDone) + " tekrar tamamlandı") }
        return parts.isEmpty ? "Kayıt" : parts.joined(separator: " · ")
    }

    private func setPlan(_ edit: (PilotBookPlan) -> PilotBookPlan) {
        let base = workspace.bookPlan ?? PilotBookPlan(order: [])
        let next = edit(base)
        _ = commit { try $0.setBookPlan(next) }
    }



    private func savePageCount(facts: StudyBookFacts) {
        let text = pageText.trimmingCharacters(in: .whitespaces)

        guard !text.isEmpty else { pageMessage = nil; return }
        guard let count = Int(text), count > 0, count <= Self.maximumPages else {
            pageMessage = "1 ile " + String(Self.maximumPages) + " arasında bir sayı yaz."
            return
        }
        let catalog = workspace.journal.catalog
        guard let old = catalog.sources.first(where: { $0.id == source }) else { return }
        let recorded = facts.records.filter { $0.sourceID.rawValue == source }.compactMap { $0.pages?.last }.max() ?? 0
        let topics = catalog.topics.filter { $0.sourceID == source }.compactMap(\.lastPage).max() ?? 0
        guard count >= max(recorded, topics) else {
            pageMessage = "Kayıtlarında ya da içindekilerde " + String(max(recorded, topics)) + ". sayfa var; sayfa sayısı bundan az olamaz."
            return
        }
        guard count != old.pageCount else { pageMessage = nil; return }
        let updated = StudySourceDraft(id: old.id, title: old.title, course: old.course, group: old.group, pageCount: count)
        guard let next = try? StudyCatalog(sources: catalog.sources.map { $0.id == source ? updated : $0 }, topics: catalog.topics) else {
            pageMessage = "Sayfa sayısı kaydedilemedi; içindekileri kontrol et."
            return
        }
        if commit({ try $0.updateCatalog(next) }) { pageMessage = nil }
    }
}




struct TUSBookAction {
    let title: String
    let systemImage: String
    var note: String? = nil
    let action: (@MainActor () -> Void)?
}



struct TUSBookOrderEditor: View {
    let workspace: PilotStudyWorkspace
    let commit: @MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool

    private var catalog: StudyCatalog { workspace.journal.catalog }

    private var order: [UUID] { workspace.studyOrder }
    private var progress: StudyFillProgress? { TUSFill.day().flatMap { TUSFill.progress(workspace, on: $0) } }



    private func detail(_ id: UUID, in progress: StudyFillProgress?) -> String? {
        guard let b = progress?.book(RecordID(id)), b.kind == .subject else { return nil }
        if b.isDone { return "Dolduruldu" }
        var parts: [String] = []
        if let p = b.fillPercent { parts.append("%" + String(p)) }
        if let left = b.left { parts.append("kalan " + (b.leftIsApproximate ? "~" : "") + StudyBookDelivery.short(left)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        let progress = self.progress
        Section {
            if order.isEmpty { Text("Sırada kitap yok.").foregroundStyle(Theme.muted) }
            ForEach(Array(order.enumerated()), id: \.element) { pair in
                HStack(spacing: 10) {
                    Text(String(pair.offset + 1) + ".").monospacedDigit().foregroundStyle(Theme.muted)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name(pair.element))
                        if workspace.bookPlan?.finishedDay(pair.element) != nil {
                            Text("İlk tur bitti").font(.caption).foregroundStyle(Theme.completed)
                        } else if let line = detail(pair.element, in: progress) {
                            Text(line).font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                    Spacer()
                    Button(role: .destructive) { remove(pair.element) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Sıradan çıkar")
                }
            }
            .onMove { from, to in
                var next = order
                next.move(fromOffsets: from, toOffset: to)
                save(next)
            }
        }


        if let q = workspace.questionBookLeadingThePlan {
            Section {
                Text("Plan şu an soru kitabında: " + name(q)).foregroundStyle(Theme.muted)
                if !order.isEmpty {
                    Button("Plana konu kitabını ver") { save(order) }
                }
            }
        }

        let rest = catalog.sources.filter { !order.contains($0.id) && !workspace.isQuestionBook($0.id) }
        if !rest.isEmpty {
            Section("Sırada olmayanlar") {
                ForEach(rest, id: \.id) { s in
                    Button { add(s.id) } label: {
                        Label(TUSBooks.name(s), systemImage: "plus.circle")
                    }
                }
            }
        }
    }

    private func name(_ id: UUID) -> String {
        guard let s = catalog.sources.first(where: { $0.id == id }) else { return "Kitap" }
        return TUSBooks.name(s)
    }

    private func save(_ next: [UUID]) {
        _ = commit { try $0.setStudyOrder(next) }
    }

    private func add(_ id: UUID) { save(order + [id]) }
    private func remove(_ id: UUID) { save(order.filter { $0 != id }) }
}
