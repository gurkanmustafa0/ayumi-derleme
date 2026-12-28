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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(CoachMarkdown.blocks(text).enumerated()), id: \.offset) { _, block in view(block) }
        }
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
    let applied: () -> Void
    @State private var proposal: TodayScreenModel.DayProposal?
    @State private var problem: String?
    @State private var read = false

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
            if let p = proposal {
                Text(p.ahead ? TodayText.dayName(p.day) + " planı" : p.form == .goal ? "Günün hedefi" : "Günün planı").font(.headline).foregroundStyle(Theme.text)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Self.lines(p)) { line in
                        Group {
                            if typeSize.isAccessibilitySize {

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                                        if p.form.showsTimes { clock(line) }
                                        Spacer(minLength: 4)
                                        length(line)
                                    }
                                    Text(line.title).font(.subheadline)
                                }
                            } else {
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    if p.form.showsTimes { clock(line) }
                                    Text(line.title).font(.subheadline)
                                    Spacer(minLength: 4)
                                    length(line)
                                }
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if p.studyMinutes > 0 {
                    LabeledContent("Toplam ders", value: TodayText.duration(p.studyMinutes)).font(.subheadline.weight(.semibold))
                }
                ForEach(notes(p), id: \.self) { Text($0).font(.footnote).foregroundStyle(Theme.muted) }
                if let question = p.question { Text(question).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text) }
                if let problem { Text(problem).font(.subheadline).foregroundStyle(Theme.warning) }
                if isApplied {
                    Label("Uygulandı", systemImage: "checkmark").font(.subheadline).foregroundStyle(Theme.completed)
                } else {
                    Button { apply(p) } label: { Text("Planı uygula").frame(maxWidth: .infinity) }.buttonStyle(ThemePrimaryButtonStyle())
                }
            } else if isApplied {
                Label("Plan uygulandı", systemImage: "checkmark").font(.subheadline).foregroundStyle(Theme.completed)
            } else if read {
                Text(problem ?? "Bu plan artık bu gün için geçerli değil; koça yeniden yaz.").font(.subheadline).foregroundStyle(Theme.muted)
            }
        }
        .foregroundStyle(Theme.text)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .task {
            guard !read, !isApplied else { return }
            proposal = propose(intent, receivedAt, ownerText)
            read = true
        }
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
        problem = message() ?? "Kaydedilemedi."
        if let fresh = propose(intent, receivedAt, ownerText) {
            proposal = fresh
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
                Text(item.text).foregroundStyle(Theme.text)
                    .padding(.vertical, 10).padding(.horizontal, 14)
                    .background(Theme.current, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                HStack(spacing: 14) {
                    if item.phase == .failed {
                        Text(item.reason ?? "Gönderilemedi.").foregroundStyle(Theme.warning)
                        Button("Tekrar dene") { if !model.retryQueued(item.id) { asking = item.id } }
                            .confirmationDialog("Bu mesaj koça ulaşmış olabilir", isPresented: Binding(
                                get: { asking == item.id }, set: { if !$0 { asking = nil } }), titleVisibility: .visible) {
                                Button("Yine de gönder") { model.retryQueued(item.id, knowing: true) }
                                Button("Vazgeç", role: .cancel) {}
                            } message: {
                                Text("Cevabı gelmedi ama ücreti yazılmış olabilir. Yeniden gönderirsen ikinci kez ücretlenebilir. İlk gönderimden hiçbir kayıt yapılmadı.")
                            }
                    } else {
                        Text("Sırada").foregroundStyle(Theme.muted)
                    }
                    Button("İptal") { model.cancelQueued(item.id) }
                }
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
        if hidden != key, let first = brief.lines.first {
            HStack(alignment: .top, spacing: 4) {
                Button { withAnimation(Theme.spring) { open.toggle() } } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).rotationEffect(.degrees(open ? 90 : 0))
                            .foregroundStyle(Theme.muted)
                        VStack(alignment: .leading, spacing: 4) {
                            if open {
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
                .accessibilityLabel(brief.title + ". " + (open ? brief.lines.joined(separator: " ") : first))
                .accessibilityHint(open ? "Kapatmak için dokun" : "Tamamını görmek için dokun")
                Button { hidden = key } label: { Image(systemName: "xmark").font(.footnote.weight(.semibold)).frame(width: 44, height: 44) }
                    .buttonStyle(.plain).foregroundStyle(Theme.muted).accessibilityLabel("Günün gidişatını gizle")
            }
            .padding(.leading, 12)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}


struct CoachLiveReply: View {
    let text: String

    var body: some View {
        if text.isEmpty {
            HStack(spacing: 8) { ProgressView(); Text("Koç yazıyor…").foregroundStyle(Theme.muted) }
        } else {
            CoachText(text: text)
                .padding(.vertical, 10).padding(.horizontal, 14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.trailing, 24)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.updatesFrequently)
        }
    }
}


struct CoachTimingSection: View {
    let timings: [CoachTiming]

    private static func seconds(_ v: Double?) -> String { v.map { String(format: "%.1f sn", $0).replacingOccurrences(of: ".", with: ",") } ?? "—" }

    var body: some View {
        Section {
            if timings.isEmpty {
                Text("Henüz ölçüm yok.").foregroundStyle(Theme.muted)
            } else {
                LabeledContent("İlk sözcük (ortanca)", value: Self.seconds(CoachTiming.median(timings.compactMap(\.firstTextSeconds))))
                LabeledContent("Cevap süresi (ortanca)", value: Self.seconds(CoachTiming.median(timings.map(\.answerSeconds))))
                LabeledContent("Yazma süresi (ortanca)", value: Self.seconds(CoachTiming.median(timings.map(\.writeSeconds))))
                LabeledContent("Giren / çıkan belirteç", value: "\(timings.map(\.inputTokens).reduce(0, +) / timings.count) / \(timings.map(\.outputTokens).reduce(0, +) / timings.count)")
                LabeledContent("Mesaj başına", value: Money(kurus: timings.map(\.costKurus).reduce(0, +) / Int64(timings.count)).description)
            }
        } header: { Text("Hız ve maliyet") } footer: {
            Text("Son \(CoachTiming.kept) mesajdan, bu cihazda ölçülür. İlk sözcük: Gönder'den ekranda ilk yazıya kadar.")
        }
    }
}
