import SwiftUI
#if canImport(CoachDomain)
import CoachDomain
#endif
#if canImport(SharedKernel)
import SharedKernel
#endif

#if canImport(StudyDomain)
import StudyDomain
#endif



struct RecoveryCard: View {
    let plan: RecoveryPlan?

    let running: CoachMemory.Recovery?
    var state: CoachPilotState? = nil

    var fell = false

    var asked = false
    let today: LocalDay
    let apply: (RecoveryPlan) -> Bool
    let undo: (UUID) -> Void

    var ask: (Bool) -> Void = { _ in }
    @AppStorage("coach.recovery.hidden") private var hidden = ""
    @State private var open = false
    @State private var asksUndo = false
    @State private var problem: String?

    var body: some View {
        if let running {
            let from = running.normalFrom.flatMap { try? CoachPilotState.day(fromKey: $0) }
            row(fell ? "Toparlanma planı iki gündür tutmadı. İstersen yenisini yapalım."
                     : "Toparlanma planı günlerinde." + (from.map { " Normal düzen: " + TodayText.dayName($0) + "." } ?? "")) { open = true }
                .sheet(isPresented: $open) { written(running) }
        } else if let plan, asked || hidden != today.description {
            row(asked ? "Toparlanma planı hazır: \(plan.reviewCount) gecikmiş tekrar." : "\(plan.missed) gündür düzenli TUS çalışması yok. Toparlanma planı hazır.") { open = true }
                .sheet(isPresented: $open) { sheet(plan) }
        } else if asked {
            HStack(alignment: .top) {
                Text("Toparlanacak bir şey görünmüyor: gecikmiş tekrar yok, ders günlerin sürüyor. Ana kitabın seçili değilse önce TUS'tan seç.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
                Button("Kapat") { ask(false) }.font(.subheadline)
            }
        }
    }


    private func written(_ r: CoachMemory.Recovery) -> some View {
        let days = r.added.keys.compactMap { try? CoachPilotState.day(fromKey: $0) }.filter { $0 >= today }.sorted()
        return NavigationStack {
            List {
                ForEach(days, id: \.description) { d in
                    let rec = state?.record(for: d), ids = Set(r.added[d.description] ?? []), done = Set((rec?.completed ?? []).map(\.taskID))
                    Section(TodayText.dayName(d)) {
                        ForEach((rec?.tasks ?? []).filter { ids.contains($0.id) }, id: \.id) { t in
                            LabeledContent(t.title, value: done.contains(t.id) ? "yapıldı" : TodayText.duration(t.minutes))
                        }
                        if let first = r.reviews?[d.description] {
                            ForEach(Array(first.enumerated()), id: \.offset) { Text("\($0.offset + 1). \($0.element)").font(.footnote).foregroundStyle(Theme.muted) }
                        }
                    }.listRowBackground(Theme.card)
                }
                Section {
                    Button(fell ? "Planı kaldır ve yenisini yap" : "Planı geri al", role: fell ? nil : .destructive) { asksUndo = true }
                } footer: { Text("Dokunmadığın toparlanma işleri günlerden kalkar. Yaptıkların, başladıkların, saatini ya da sırasını değiştirdiklerin ve bütün tekrarların kalır.") }
                    .listRowBackground(Theme.card)
            }
            .themedList()
            .navigationTitle("Toparlanma").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Kapat") { open = false } } }
            .confirmationDialog("Toparlanma planı kaldırılsın mı?", isPresented: $asksUndo, titleVisibility: .visible) {
                Button("Kaldır", role: .destructive) { open = false; undo(r.id); if fell { ask(true) } }
                Button("Vazgeç", role: .cancel) {}
            }
        }
    }

    func asking(_ ask: @escaping (Bool) -> Void) -> RecoveryCard {
        var card = self
        card.ask = ask
        return card
    }

    private func row(_ text: String, act: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Text(text).font(.subheadline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Bak", action: act).buttonStyle(.bordered).controlSize(.small)
        }
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func sheet(_ plan: RecoveryPlan) -> some View {
        NavigationStack {
            List {
                Section {
                    Text(summary(plan)).font(.subheadline)
                    if plan.isGuess { Text("Son haftalarda kayıt az; günlük süreyi 4 saat varsaydım.").font(.footnote).foregroundStyle(Theme.muted) }
                }.listRowBackground(Theme.card)
                ForEach(plan.lines) { line in
                    Section(TodayText.dayName(line.day)) {
                        if line.away { Text("İzin ya da şehir dışı").foregroundStyle(Theme.muted) }
                        else if line.studyMinutes == 0 && line.jobs.isEmpty { Text("Bu gün zaten dolu.").foregroundStyle(Theme.muted) }
                        if line.bookMinutes >= 5, let book = plan.book { LabeledContent(book, value: TodayText.duration(line.bookMinutes)) }
                        if line.reviewMinutes >= 5 {
                            LabeledContent(line.reviews.isEmpty ? "Tekrarlar" : "Tekrarlar, \(line.reviews.count) gecikmiş", value: TodayText.duration(line.reviewMinutes))
                            ForEach(line.reviews) { Text($0.title).font(.footnote).foregroundStyle(Theme.muted) }
                        }
                        ForEach(line.jobs) { LabeledContent($0.title, value: TodayText.duration($0.minutes)) }
                    }.listRowBackground(Theme.card)
                }
                if let problem { Text(problem).foregroundStyle(Theme.warning).listRowBackground(Theme.card) }
            }
            .themedList()
            .navigationTitle("Toparlanma").navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                Button {
                    if apply(plan) { open = false } else { problem = "Yazılamadı; hiçbir şey değişmedi. Yeniden dene." }
                } label: { Text("Günlere yaz").frame(maxWidth: .infinity) }
                    .buttonStyle(ThemePrimaryButtonStyle()).padding()
                    .frame(maxWidth: 560)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Kapat") { open = false } }
                ToolbarItem(placement: .topBarTrailing) { Button(asked ? "Vazgeç" : "Bugün gösterme") { hidden = today.description; open = false; ask(false) } }
            }
        }
    }

    private func summary(_ p: RecoveryPlan) -> String {
        var out: [String] = []
        if p.reviewCount > 0 { out.append("\(p.reviewCount) gecikmiş tekrar, önem sırasıyla günlere dağıtıldı; hiçbiri silinmez ya da yapılmış sayılmaz.") }
        if p.lines.first?.day != today { out.append("Bugün geç oldu; plan yarın başlıyor.") }
        out.append("İlk günler daha hafif.")
        if let from = p.normalFrom { out.append("Normal düzene dönüş: \(TodayText.dayName(from)).") }
        else if p.left > 0 { out.append("Üç haftada \(p.left) tekrar sığmıyor; normal güne dönüş tarihi veremiyorum.") }
        return out.joined(separator: " ")
    }
}



@MainActor
final class RecoveryCache {
    private var key: (PilotStudyWorkspace, CoachPilotState, LocalDay)?
    private var plans: [String: RecoveryPlan?] = [:]

    func read(_ w: PilotStudyWorkspace, _ s: CoachPilotState, _ d: LocalDay, _ half: Int, _ asked: Bool, _ make: () -> RecoveryPlan?) -> RecoveryPlan? {
        if !(key.map { $0.2 == d && $0.0 == w && $0.1 == s } ?? false) { plans = [:]; key = (w, s, d) }
        let name = "\(half)\(asked)"
        if let known = plans[name] { return known }
        let plan = make()
        plans[name] = .some(plan)
        return plan
    }
}
