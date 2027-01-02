import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif


struct CoachText: View {
    let text: String

    var live = false

    var charts: [String: [String]] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(CoachMarkdown.blocks(text, live: live, charts: charts).enumerated()), id: \.offset) { _, block in view(block) }
        }
        .lineSpacing(3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Theme.text)
    }

    @ViewBuilder private func view(_ block: CoachMarkdown.Block) -> some View {
        switch block {
        case let .heading(level, t):
            Text(CoachView.formatted(t)).font(level <= 1 ? .title3.weight(.bold) : level == 2 ? .headline : .subheadline.weight(.bold))
                .padding(.top, 4).accessibilityAddTraits(.isHeader)
        case let .bullet(depth, t): item("•", t, depth)
        case let .numbered(depth, number, t): item(number + ".", t, depth)
        case let .table(header, rows): table(header, rows)
        case .code(let t):
            ScrollView(.horizontal, showsIndicators: false) { Text(t).font(.callout.monospaced()).padding(10) }
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        case .visual(.chart(let chart)): CoachChartView(chart: chart)
        case .visual(.diagram(let diagram)): CoachDiagramView(diagram: diagram)
        case .quote(let t):
            HStack(spacing: 10) {
                Capsule().fill(Theme.separator).frame(width: 3)
                Text(CoachView.formatted(t)).foregroundStyle(Theme.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .rule: Divider()
        case .text(let t): Text(CoachView.formatted(t)).textSelection(.enabled)
        }
    }

    private func item(_ mark: String, _ t: String, _ depth: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(mark).monospacedDigit().foregroundStyle(Theme.muted)
            Text(CoachView.formatted(t)).textSelection(.enabled)
        }
        .padding(.leading, CGFloat(depth) * 16)
        .accessibilityElement(children: .combine)
    }

    private func table(_ header: [String], _ rows: [[String]]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 8) {
                GridRow { ForEach(header.indices, id: \.self) { Text(CoachView.formatted(header[$0])).font(.subheadline.weight(.bold)) } }
                Divider()
                ForEach(rows.indices, id: \.self) { r in
                    GridRow {
                        ForEach(rows[r].indices, id: \.self) { c in
                            Text(CoachView.formatted(rows[r][c])).font(.subheadline).frame(maxWidth: 220, alignment: .leading)
                        }
                    }
                }
            }
            .padding(12)
        }
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}




struct CoachDayCard: View {
    let intent: DayIntent
    let receivedAt: Date
    let ownerText: String
    let isApplied: Bool
    let propose: (DayIntent, Date, String) -> TodayScreenModel.DayProposal?
    let confirm: (TodayScreenModel.DayProposal) -> Bool
    let message: () -> String?
    var report: (CoachPlanPreview?) -> Void = { _ in }
    var takeOvernight: (LocalDay) -> Bool = { _ in false }
    let applied: () -> Void

    var checked: (Bool) -> Void = { _ in }





    var wakeAllowed: () -> Bool = { false }
    var wake: (DayIntent, Date, String) -> WakeRecordConfirmation? = { _, _, _ in nil }
    var confirmWake: (WakeRecordConfirmation) -> TodayScreenModel.WakeTap = { _ in .notWritten }
    @State private var wakeShown: WakeRecordConfirmation?
    @State private var wakeResult: String?

    var fix: ((String) -> Bool)? = nil
    @State private var asked = false
    @State private var proposal: TodayScreenModel.DayProposal?
    @State private var problem: String?
    private struct Source: Equatable {
        let intent: DayIntent
        let receivedAt: Date
        let ownerText: String
    }
    private var source: Source { Source(intent: intent, receivedAt: receivedAt, ownerText: ownerText) }
    private struct WakeSource: Equatable { let source: Source; let allowed: Bool }
    @State private var loaded: Source?
    private var read: Bool { loaded == source }

    private struct Line: Identifiable {
        let id: String
        let start: Int
        let minutes: Int
        let title: String

        var loose = false
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    private func clock(_ line: Line) -> some View {
        Text(line.loose ? "–" : TodayText.clock(line.start)).font(.subheadline.weight(.semibold)).monospacedDigit().fixedSize().frame(minWidth: 46, alignment: .leading)
            .accessibilityLabel(line.loose ? "Acıkınca" : TodayText.clock(line.start))
    }
    private func length(_ line: Line) -> some View {
        Text((line.loose ? "acıkınca · " : "") + TodayText.duration(line.minutes)).font(.subheadline).monospacedDigit().foregroundStyle(Theme.muted)
    }


    private static func shown(_ title: String) -> String { title == DayIntent.studyTitle ? "TUS çalışması" : title }


    private static func lines(_ p: TodayScreenModel.DayProposal) -> [Line] {
        let names = Dictionary(p.input.fixed.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        let meals = p.form.showsTimes ? CoachPilotState.mealIDs(in: p.input) : []
        let work = p.plan.items.map {
            Line(id: "t\($0.taskID.rawValue)", start: $0.range.start, minutes: $0.range.duration, title: Self.shown(p.title($0.taskID)),
                 loose: meals.contains($0.taskID.rawValue))
        }
        let fixed = p.plan.blocks.enumerated().compactMap { i, b -> Line? in
            guard b.kind != .completed, let name = names[b.id.rawValue] else { return nil }
            return Line(id: "f\(i)", start: b.range.start, minutes: b.range.duration, title: name)
        }
        return (work + (p.form.showsTimes ? fixed : [])).sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if read, !isApplied, let p = proposal, p.draft.isReturned {
                returned(p)
            } else if read, let p = proposal {
                Text(p.ahead ? TodayText.dayName(p.day) + " planı" : p.form == .goal ? "Günün hedefi" : "Günün planı").font(.headline).foregroundStyle(Theme.text)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Self.lines(p)) { line in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                if p.form.showsTimes { clock(line) }
                                Spacer(minLength: 4)
                                length(line)
                            }
                            Text(line.title).font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if p.studyMinutes > 0 {
                    LabeledContent("Plandaki ders", value: TodayText.duration(p.studyMinutes)).font(.subheadline.weight(.semibold))
                }
                let allNotes = notes(p)
                let additions = allNotes.filter { $0.hasSuffix(": ekleniyor") }
                ForEach(allNotes.filter { !$0.hasSuffix(": ekleniyor") }, id: \.self) {
                    Text($0).font(.footnote).foregroundStyle(Theme.muted)
                }
                if !additions.isEmpty {
                    DisclosureGroup("Eklenen işlerin ayrıntıları") {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(additions, id: \.self) { Text($0).font(.footnote) }
                        }
                    }
                    .font(.footnote).foregroundStyle(Theme.muted)
                }
                if let question = p.draft.blockingConflict ?? p.question { Text(question).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text) }
                if let problem { Text(problem).font(.subheadline).foregroundStyle(Theme.warning) }
                if isApplied {
                    Label("Uygulandı", systemImage: "checkmark").font(.subheadline).foregroundStyle(Theme.completed)
                } else {
                    Button { apply(p) } label: { Text("Planı uygula").frame(maxWidth: .infinity) }.buttonStyle(ThemePrimaryButtonStyle())
                        .disabled(p.draft.blockingConflict != nil)
                }
            } else if isApplied {
                Label("Plan uygulandı", systemImage: "checkmark").font(.subheadline).foregroundStyle(Theme.completed)
            } else if read {
                Text(problem ?? "Bu plan artık bu gün için geçerli değil; koça yeniden yaz.").font(.subheadline).foregroundStyle(Theme.muted)
            }
                    wakeLine
        }
        .foregroundStyle(Theme.text)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .task(id: WakeSource(source: source, allowed: wakeAllowed())) {


            wakeResult = nil
            wakeShown = wakeAllowed() ? wake(intent, receivedAt, ownerText) : nil
        }
        .task(id: source) {
            guard !Task.isCancelled, !read, !isApplied else { return }
            proposal = propose(intent, receivedAt, ownerText)
            problem = proposal == nil ? message() : nil
            loaded = source
            checked(proposal.map { !$0.draft.isReturned && $0.draft.blockingConflict == nil } ?? false)
            if let p = proposal, p.ahead, takeOvernight(p.day),
               p.draft.canSaveOvernight(question: p.question, overflow: !p.plan.overflow.isEmpty,
                                        placedStudy: p.studyMinutes) {
                apply(p)
            } else {
                report(proposal.map(Self.snapshot))
            }
        }
    }



    @ViewBuilder private var wakeLine: some View {
        if let result = wakeResult {
            Text(result).font(.footnote).foregroundStyle(Theme.muted)
        } else if let w = wakeShown, wakeAllowed() {
            let clock = TodayText.clock(w.minute)
            HStack(spacing: 8) {
                Text("Bugün (\(TodayText.dayName(w.day))) kalkış saatin \(clock) olarak kaydedilsin mi?")
                    .font(.footnote).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button("Kaydet") {
                    guard wakeAllowed() else { wakeShown = nil; return }
                    switch confirmWake(w) {
                    case .outcome(.saved(let receipt)): wakeResult = "Kalkış \(TodayText.clock(receipt.savedMinute)) kaydedildi."
                    case .outcome(.alreadyRecorded): wakeResult = "Kalkış saatin \(clock) olarak kayıtlı."
                    case .outcome(.stale): wakeResult = "Kayıt bu arada değişti; kalkış saati yazılmadı."
                    case .outcome(.dayChanged): wakeResult = "Gün değişti; kalkış saati yazılmadı."
                    case .outcome(.invalidClock): wakeResult = "Bu saat şu an için geçerli değil; kalkış saati yazılmadı."
                    case .notWritten: wakeResult = "Kaydedilemedi; kalkış saati yazılmadı."
                    case .writtenThenChanged(let now):
                        wakeResult = "Kalkış \(clock) yazıldı, sonra değişti; şu an kayıtlı: \(now.map(TodayText.clock) ?? "yok")."
                    case .unknown: wakeResult = "Kaydın sonucu doğrulanamadı. Uygulamayı yeniden açıp kontrol et; o zamana dek yeniden deneme."
                    }
                    wakeShown = nil
                }
                .font(.footnote.weight(.semibold)).frame(minHeight: 44)
            }
        }
    }



    private func returned(_ p: TodayScreenModel.DayProposal) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Bu plan uygulanamaz").font(.headline)
            ForEach(Array(intent.tasks.enumerated()), id: \.offset) { _, t in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(t.start ?? "–").font(.subheadline.weight(.semibold)).monospacedDigit().fixedSize()
                    Text(Self.shown(t.title)).font(.subheadline)
                    Spacer(minLength: 4)
                    Text(TodayText.duration(t.minutes)).font(.subheadline).monospacedDigit().foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .combine)
            }
            let reasons = p.draft.problems.isEmpty ? [p.draft.blockingConflict ?? ""] : p.draft.problems
            ForEach(Array(reasons.enumerated()), id: \.offset) { _, line in
                Text(line).font(.subheadline).foregroundStyle(Theme.warning)
            }
            Text("Şu anki planın değişmedi.").font(.footnote).foregroundStyle(Theme.muted)
            if let fix, !p.draft.problems.isEmpty {
                Button {
                    asked = fix(DayIntent.fixRequest(p.draft.problems, said: ownerText))
                } label: { Text("Koç düzeltsin").frame(maxWidth: .infinity) }
                    .buttonStyle(ThemePrimaryButtonStyle()).disabled(asked)
            }
        }
    }



    private static func snapshot(_ p: TodayScreenModel.DayProposal) -> CoachPlanPreview {

        guard !p.draft.isReturned else { return CoachPlanPreview(date: p.day.description, rows: [], studyMinutes: 0) }
        let study = Set(p.studyIDs.map { "t\($0)" })
        let rows = lines(p).map { line -> CoachPlanPreview.Row in
            let kind: CoachPlanPreview.Kind
            if line.id.hasPrefix("f") { kind = .fixed }
            else if study.contains(line.id) { kind = .study }
            else {
                switch line.title {
                case "Bateri", "Bateri dersi": kind = .practice
                case "Antrenman", "Spor": kind = .exercise
                case "Akşam yemeği", "Öğle yemeği", "Yemek": kind = .meal
                default: kind = .other
                }
            }
            let clock = p.form.showsTimes && !line.loose ? TodayText.clock(line.start) : nil
            return .init(kind, clock: clock, minutes: line.minutes)
        }
        return CoachPlanPreview(date: p.day.description, rows: rows, studyMinutes: p.studyMinutes)
    }

    private func notes(_ p: TodayScreenModel.DayProposal) -> [String] {
        var out = p.draft.assumptions + p.draft.notes
        if !p.plan.overflow.isEmpty {
            out.append("Sığmayan: " + p.plan.overflow.map { p.title($0.taskID) + " (" + TodayText.overflow($0.reason) + ")" }.joined(separator: ", "))
        }
        if let line = p.shortfallLine { out.append(line) }
        return out.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    private func apply(_ p: TodayScreenModel.DayProposal) {
        if confirm(p) { problem = nil; applied(); return }
        proposal = nil
        report(nil)
        checked(false)
        problem = message() ?? "Kaydedilemedi."
        if let fresh = propose(intent, receivedAt, ownerText) {
            proposal = fresh
            checked(!fresh.draft.isReturned && fresh.draft.blockingConflict == nil)
            report(Self.snapshot(fresh))
            problem = (problem ?? "") + " Plan şu ana göre yenilendi; bakıp yeniden uygula."
        }
    }
}



struct CoachOutboxRows: View {
    @Bindable var model: CoachScreenModel

    @State private var asking: UUID?

    var body: some View {
        ForEach(model.outbox.items.filter { $0.phase != .sending && $0.chat == model.chats.currentID }) { item in
            VStack(alignment: .trailing, spacing: 4) {
                Text(item.selfStart == true ? CoachSelfStart.caption : item.text).foregroundStyle(Theme.text)
                    .padding(.vertical, 10).padding(.horizontal, 14)
                    .background(Theme.current, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                if item.delivery == nil {
                    Text("Bu eski mesajın modu bilinmiyor. Tekrar denersen mesajın içeriği ve şu anki Ders ayarı kullanılacak.")
                        .font(.footnote).foregroundStyle(Theme.warning)
                }
                if item.readOnlyAtEnqueue == nil {
                    Text("Bu eski mesajla kayıt yapılmaz. Kayıt için yeni mesaj yaz.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
                if item.phase == .failed {
                    Text(item.reason ?? "Gönderilemedi.")
                        .font(.footnote).foregroundStyle(Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if model.unknownEntries.isEmpty {
                    Text(model.queuePath == .offline ? "Bağlantı bekleniyor. 15 dk geçerse tekrar soracağım." : "Sırada")
                        .font(.footnote).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(alignment: .center, spacing: 14) {
                    if item.phase == .failed, item.selfStart == true {

                        if !model.unknownEntries.isEmpty {
                            Button("Ücreti kontrol et") { model.showSettingsRequested = true }.frame(minHeight: 44)
                        }
                    } else if item.phase == .failed {
                        Button(model.unknownEntries.isEmpty ? "Tekrar dene" : "Ücreti kontrol et") {
                            model.retryQueued(item.id) { asking = item.id }
                        }
                            .frame(minHeight: 44)
                            .confirmationDialog("Bu mesaj koça ulaşmış olabilir", isPresented: Binding(
                                get: { asking == item.id }, set: { if !$0 { asking = nil } }), titleVisibility: .visible) {
                                Button("Yine de gönder") { model.retryQueued(item.id, knowing: true) }
                                Button("Vazgeç", role: .cancel) {}
                            } message: {
                                Text("Cevabı gelmedi ama ücreti yazılmış olabilir. Yeniden gönderirsen ikinci kez ücretlenebilir. İlk gönderimden hiçbir kayıt yapılmadı.")
                            }
                    } else if !model.unknownEntries.isEmpty {
                        Button("Ücreti kontrol et") { model.showSettingsRequested = true }
                            .frame(minHeight: 44)
                    }
                    Button(item.selfStart == true ? "Kapat" : "İptal") { model.cancelQueued(item.id) }.frame(minHeight: 44)
                        .fixedSize()
                }
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .font(.footnote)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, 24)
        }
    }
}


struct CoachBriefCard: View {
    let brief: CoachBriefing.Brief
    @AppStorage("coach.brief.hidden") private var hidden = ""
    @State private var open = false
    let day: String


    var body: some View {
        let key = day + brief.moment.rawValue
        let shown = open
        if hidden != key, let first = brief.lines.first {
            VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 4) {
                Button { withAnimation(Theme.spring) { open.toggle() } } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).rotationEffect(.degrees(shown ? 90 : 0))
                            .foregroundStyle(Theme.muted)
                        VStack(alignment: .leading, spacing: 4) {
                            if shown {
                                Text(brief.title).fontWeight(.semibold)
                                ForEach(brief.lines, id: \.self) { Text($0) }
                            } else { Text(first).lineLimit(1) }
                        }
                        Spacer(minLength: 0)
                    }
                    .font(.subheadline).foregroundStyle(Theme.text)
                    .padding(.vertical, 12).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(brief.title + ". " + (shown ? brief.lines.joined(separator: " ") : first))
                .accessibilityHint(shown ? "Kapatmak için dokun" : "Tamamını görmek için dokun")
                Button { hidden = key } label: { Image(systemName: "xmark").font(.footnote.weight(.semibold)).frame(width: 44, height: 44) }
                    .buttonStyle(.plain).foregroundStyle(Theme.muted).accessibilityLabel("Günün gidişatını gizle")
            }
            }
            .padding(.leading, 12)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}


struct CoachLiveReply: View {
    let text: String

    var body: some View {
        let visible = CoachMarkdown.liveText(text)
        if visible.isEmpty {
            HStack(spacing: 8) { ProgressView(); Text("Koç yazıyor…").foregroundStyle(Theme.muted) }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                CoachText(text: visible, live: true)
                Text(CoachReplyStatus.coming).font(.footnote).foregroundStyle(Theme.muted)
            }
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.updatesFrequently)
        }
    }
}


struct CoachTimingSection: View {
    let timings: [CoachTiming]

    private static func seconds(_ v: Double?) -> String { CoachTiming.durationLabel(v) }

    var body: some View {
        Section {
            if timings.isEmpty {
                Text("Henüz ölçüm yok.").foregroundStyle(Theme.muted)
            } else {
                LabeledContent("Kuyrukta bekleme", value: Self.seconds(CoachTiming.median(timings.compactMap(\.queueSeconds))))
                LabeledContent("İstek hazırlığı", value: Self.seconds(CoachTiming.median(timings.compactMap(\.preparationSeconds))))
                let chunks = timings.compactMap(\.measuredFirstChunk)
                let texts = timings.compactMap(\.measuredFirstText)
                LabeledContent("İlk metin parçası (\(chunks.count)/\(timings.count))", value: Self.seconds(CoachTiming.median(chunks)))
                LabeledContent("İlk okunabilir metin (\(texts.count)/\(timings.count))", value: Self.seconds(CoachTiming.median(texts)))
                let delays = timings.compactMap(\.timeToReadableChunk)
                if !delays.isEmpty {
                    LabeledContent("İlk parçadan okunabilir metne (\(delays.count)/\(timings.count))",
                                   value: Self.seconds(CoachTiming.median(delays)))
                }
                let tracked = timings.compactMap(\.incomplete)
                if !tracked.isEmpty {
                    LabeledContent("Eksik yanıt", value: "\(tracked.filter { $0 }.count) / \(tracked.count)")
                }
                ForEach(CoachModel.allCases, id: \.self) { choice in
                    let group = timings.filter { $0.model == choice.rawValue && $0.incomplete != true }
                    if !group.isEmpty {
                        LabeledContent("\(choice.shortName) · \(group.count) yanıt",
                                       value: Self.seconds(CoachTiming.median(group.map(\.answerSeconds))))
                    }
                }
                LabeledContent("Cevap süresi (ortanca)", value: Self.seconds(CoachTiming.median(timings.map(\.answerSeconds))))
                LabeledContent("Cihaza kaydetme", value: Self.seconds(CoachTiming.median(timings.map(\.writeSeconds))))
                LabeledContent("Ortalama giren / çıkan belirteç", value: "\(timings.map(\.inputTokens).reduce(0, +) / timings.count) / \(timings.map(\.outputTokens).reduce(0, +) / timings.count)")
                LabeledContent("Yanıt başına ortalama", value: Money(kurus: timings.map(\.costKurus).reduce(0, +) / Int64(timings.count)).description)
            }
        } header: { Text("Hız ve maliyet") } footer: {
            Text("Bu cihazda en fazla son \(CoachTiming.kept) yanıtın ortanca süreleri gösterilir. Kuyruk ve hazırlık ayrıdır. Onay bekleme süresi sayılmaz. İlk metin ve yanıt süreleri çağrı başladığında ölçülür. Akış sürelerinin yanında ölçülen yanıt sayısı ve toplam sayı yer alır. İlk parça biçimlendirme içerebilir. İlk parçadan okunabilir metne kadar geçen süre aynı yanıt içinde ölçülür. Bu fark yalnızca iki zamanı da ölçülen yanıtlardan hesaplanır. Model satırları bilinen eksik yanıtları dışlar. Bağlantı hataları dahil değildir.")
        }
    }
}
