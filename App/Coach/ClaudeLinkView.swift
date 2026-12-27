import SwiftUI
#if canImport(CoachDomain)
import CoachDomain
#endif
#if canImport(UIKit)
import UIKit
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif



struct ClaudeLinkView: View {
    @Bindable var link: ClaudeLink
    @State private var confirmWipe = false
    @State private var confirmUnpair = false
    @State private var pairingText = ""
    @State private var preview: String?
    @State private var confirmWrites = false

    private func toggle(_ part: ClaudeLink.Share) -> Binding<Bool> {
        Binding(get: { link.share.contains(part) },
                set: { on in if on { link.share.insert(part) } else { link.share.remove(part) } })
    }

    var body: some View {
        Form { Group {


            if let left = link.leftSummaryDelete {
                Section {
                    Label(ClaudeBridge.summaryDeleteUnverified, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Theme.warning)
                    Text(((left.server?.host).map { "Sunucu: \($0). " } ?? "")
                         + "Claude onu hâlâ okuyabilir. Aynı sunucuya yeniden bağlanırsan silme yeniden denenir; ya da \"Sunucudaki verileri sil\"i kullan.")
                        .font(.caption).foregroundStyle(Theme.muted)
                    Button("Anladım, uyarıyı kaldır") { link.dismissLeftSummaryDelete() }
                }
            }
            if link.isPaired {
                ClaudeConsentSection(link: link)
            }
            if link.isPaired {
                DeviceSyncSection()
                Section {
                    LabeledContent("Sunucu", value: link.server?.host ?? "")
                    LabeledContent("Son eşitleme", value: link.lastSync.map { Self.clock.string(from: $0) } ?? "henüz yok")

                    if !link.realDataToClaude {
                        Label("Claude'a şu an veri gitmiyor; anahtar kapalıyken yalnız özet silme isteği gider. Açmak için yukarıdaki \"Gerçek verilerim Claude'a gitsin\"i aç.",
                              systemImage: "info.circle")
                            .foregroundStyle(Theme.muted)
                    }
                    if let problem = link.problem {
                        Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning)
                    }
                    Button {
                        Task { await link.sync(force: true) }
                    } label: {
                        if link.isSyncing { ProgressView() } else { Label("Şimdi eşitle", systemImage: "arrow.triangle.2.circlepath") }
                    }
                    .disabled(link.isSyncing)
                } header: { Text("Bağlı") } footer: {
                    Text("\"Gerçek verilerim Claude'a gitsin\" açıksa, uygulama açıkken dakikada bir: Claude'un bıraktığı bugünkü işleri yapar, sonucu ve günün özetini gönderir. Uygulama kapalıyken bekler; açınca yapar. Anahtar kapalıyken veri gönderilmez, Claude'dan bir şey alınmaz; yalnız özet silme isteği gider (içinde veri yok).")
                }

                Section {
                    Toggle("Claude iş bırakabilsin", isOn: Binding(
                        get: { link.writesAllowed },
                        set: { on in if on { confirmWrites = true } else { link.writesAllowed = false } }))
                    if link.writesAllowed {
                        Toggle("Her birini ayrıca onaylayayım", isOn: Binding(
                            get: { link.askEach }, set: { link.askEach = $0 }))
                    }
                    if link.writesAllowed && !link.share.contains(.plan) {
                        Label("Çalışması için aşağıda \"Günün planı\" açık olmalı.", systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundStyle(Theme.warning)
                    }
                } header: { Text("Claude iş bırakabilsin mi") } footer: {
                    Text(link.askEach
                         ? "Görev, takvim olayı, antrenman işareti ve küçük TUS kayıtları (süresiz kayıt, yanlış soru, tekrar, dolduruldu) doğrudan eklenir; diğer işler (su, öğün, uyku, yapılan iş, düzeltme, silme, gün planı) Bugün'de \"Claude'dan gelenler\"de tek tek onayını bekler. Her iş en fazla bir kez, yalnız kendi gününde yapılır."
                         : "Claude'a \"Myapp'e gönder\" demen yeterli: gelen her iş onay beklemeden yapılır; silme, uyku, sabah planı, gün kapanışı ve gün planı dahil. Silinen geri gelmez. Gün planını Bugün'de \"Claude'dan gelenler\"den tek dokunuşla geri alabilirsin. Her iş en fazla bir kez, yalnız kendi gününde yapılır.")
                }
                .alert("Claude iş bırakabilsin mi?", isPresented: $confirmWrites) {
                    Button("Aç") { link.writesAllowed = true }
                    Button("Vazgeç", role: .cancel) {}
                } message: {
                    Text("Claude'a açıkça \"gönder\" dediğin her iş onay beklemeden yapılır: görev, su, öğün, uyku, gün planı, düzeltme ve silme dahil. Silinen geri gelmez. İstediğin an buradan kapatırsın.")
                }

                Section {
                    Toggle("Günün planı, listesi, uykum ve haftam", isOn: toggle(.plan))
                    Toggle("TUS çalışma kayıtlarım (son 7 gün, notlarıyla)", isOn: toggle(.study))
                    Toggle("Takvimim (yaklaşan olaylar)", isOn: toggle(.calendar))
                    Toggle("Koçun öğrendiği notlarım", isOn: toggle(.notes))
                    Button { preview = link.summary(link.share)?.text ?? "Özet hazır değil." } label: {
                        Label("Gönderilecek metni göster", systemImage: "eye")
                    }
                } header: { Text("Claude'a ne gidecek") } footer: {
                    Text("Kapalı olan bölüm hiç gönderilmez; özette \"paylaşılmıyor\" yazar. Claude'un iş bırakması için Plan açık olmalı. Claude yalnız bu metni okur; kayıtların aslı cihazda kalır.")
                }

                if !link.awaitingApproval.isEmpty {
                    Section {
                        ForEach(link.awaitingApproval) { e in ClaudeApprovalRow(entry: e, link: link) }
                    } header: { Text("Onayını bekleyenler") }
                }
                Section {
                    let entries = link.doneToday.filter { $0.awaiting == nil }
                    if entries.isEmpty {
                        Text("Bugün Claude'dan bir şey gelmedi.").foregroundStyle(Theme.muted)
                    } else {
                        ForEach(entries.reversed()) { e in ClaudeEntryRow(entry: e, link: link) }
                    }
                } header: { Text("Bugün Claude'dan gelenler") }


                let tomorrow = link.doneTomorrow.filter { $0.awaiting == nil }
                if !tomorrow.isEmpty {
                    Section {
                        ForEach(tomorrow.reversed()) { e in ClaudeEntryRow(entry: e, link: link) }
                    } header: { Text("Yarın için Claude'dan gelenler") }
                }

                Section {
                    if link.inboxBroken {
                        Text("Claude'dan gelenlerin dosyası okunamıyor; yeni gelenler alınmıyor.").foregroundStyle(Theme.warning)
                        Button("Gelen kutusunu sıfırla", role: .destructive) { link.resetInbox() }
                    } else if link.deliveries.isEmpty {
                        Text("Claude'dan gelen içindekiler ya da kart destesi yok.").foregroundStyle(Theme.muted)
                    } else {
                        ForEach(link.deliveries) { d in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(d.book.isEmpty ? "İçindekiler" : d.book).font(.headline)
                                Text(d.isCardDeck ? "Kart destesi · \(d.cardCount) kart · TUS sekmesinde, Ekle'ye basınca eklenir"
                                                  : "\(d.lineCount) satır · TUS sekmesi, toplu içindekiler kutusunda")
                                    .font(.caption).foregroundStyle(Theme.muted)
                            }
                        }
                    }
                    if link.waitingOnServer > 0 {
                        Text("Sunucuda \(link.waitingOnServer) gönderi daha bekliyor; alınınca burada görünür.").font(.caption).foregroundStyle(Theme.warning)
                    }
                } header: { Text("Claude'un gönderdikleri") } footer: {
                    Text("Gelenler yalnız bekler. TUS sekmesinde önizlemeyi görüp onaylamadıkça hiçbir şey eklenmez.")
                }

                Section {
                    Button("Sunucudaki verileri sil", role: .destructive) { confirmWipe = true }
                    Button("Bağlantıyı kaldır", role: .destructive) { confirmUnpair = true }
                } footer: {
                    Text("Sunucuda yukarıda açtığın bölümlerin özeti, Claude'un bıraktığı işler ve iki cihaz eşitlemesini açtıysan kayıtlarının (ve açtıysan koç sohbetlerinin) şifresiz kopyası durur. \"Sunucudaki verileri sil\" bunların hepsini siler ve bağlantıyı kaldırır; yeniden göndermek için bilerek yeniden bağlanırsın. Kayıtların aslı bu cihazda kalır. Cloudflare'in kendi eski yedeklerinin ve günlüklerinin silindiği doğrulanmadı.")
                }
            } else {
                Section {
                    TextField("myapp1 https://… mya_…", text: $pairingText, axis: .vertical)
                        .lineLimit(1...4)
                        .autocorrectionDisabled()
                        #if canImport(UIKit)
                        .textInputAutocapitalization(.never)
                        #endif
                    #if canImport(UIKit)
                    Button { pairingText = UIPasteboard.general.string ?? "" } label: {
                        Label("Panodan al", systemImage: "doc.on.clipboard")
                    }
                    #endif
                    Button {
                        if link.pair(pairingText) { pairingText = "" }
                    } label: { Label("Bağlan", systemImage: "link") }
                    .disabled(pairingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: { Text("Bağlan") } footer: {
                    Text("Sunucunun kurulum sayfasındaki \"myapp1 …\" satırını yukarıdaki kutuya yapıştır (kutuya basılı tut → Yapıştır) ya da \"Panodan al\"a bas. Adres ve anahtar birlikte gelir; anahtar yalnız bu cihazda saklanır. Bağlanmak tek başına hiçbir şey göndermez: Claude'a bir şey gitmesi için bağlandıktan sonra \"Gerçek verilerim Claude'a gitsin\"i ayrıca açarsın; iki cihaz eşitlemesi de yalnız sen açarsan başlar.")
                }
            }
            if let message = link.message {
                Section { Text(message).font(.footnote) }
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .navigationTitle("Claude bağlantısı")
        .sheet(item: Binding(get: { preview.map(PreviewText.init) }, set: { preview = $0?.text })) { p in
            NavigationStack {
                ScrollView { Text(p.text).font(.footnote).textSelection(.enabled).padding() }
                    .navigationTitle("Gönderilecek metin")
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Kapat") { preview = nil } } }
            }
        }
        .confirmationDialog("Sunucudaki özet, bekleyen işler ve eşitleme kopyaları silinsin mi?", isPresented: $confirmWipe, titleVisibility: .visible) {
            Button("Sil", role: .destructive) { Task { await link.wipeServer() } }
        }
        .confirmationDialog("Bu cihazın bağlantısı kaldırılsın mı?", isPresented: $confirmUnpair, titleVisibility: .visible) {
            Button("Kaldır", role: .destructive) { link.unpair() }
        }
    }

    static let clock: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMM HH:mm"
        return f
    }()
}

private struct PreviewText: Identifiable {
    let text: String
    var id: String { text }
}

struct ClaudeEntryRow: View {
    let entry: ClaudeBridge.Ledger.Entry
    var link: ClaudeLink? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: entry.reason == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(entry.reason == nil ? Theme.completed : Theme.warning)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.line).font(.subheadline)
                if let link, link.isForTomorrow(entry) {
                    Text(entry.reason == nil ? "Yarının planı olarak kaydedildi; bugünün planı değişmedi."
                                             : "Yarın için").font(.caption).foregroundStyle(Theme.muted)
                }
                if let reason = entry.reason { Text(reason).font(.caption).foregroundStyle(Theme.warning) }

                if let note = entry.note { Text(note).font(.caption).foregroundStyle(Theme.warning) }
                if let link, link.canUndo(entry) {
                    Button("Geri al") { link.undo(entry) }
                        .buttonStyle(.bordered).controlSize(.small)
                }
            }
        }
    }
}


struct ClaudeApprovalRow: View {
    let entry: ClaudeBridge.Ledger.Entry
    let link: ClaudeLink
    @State private var dayShown: DayShown?
    @State private var dayProblem: String?

    private var isDayPlan: Bool { entry.awaiting?.kind == .dayPlan }
    private var isDeletion: Bool {
        guard let c = entry.awaiting else { return false }
        return ClaudeBridge.isDeletion(c)
    }
    private var note: String {
        if isDayPlan {

            if let r = entry.reason, r != ClaudeBridge.awaitingReason { return r }
            if link.isForTomorrow(entry) {
                return "Claude sohbetinde hazırlanan yarının planı; görüp onaylarsan yarına kaydedilir, bugün değişmez."
            }
            return "Claude sohbetinde hazırlanan gün planı; görüp onaylarsan uygulanır."
        }
        if isDeletion { return "Claude silmek istiyor; yalnız bunu onaylarsan silinir." }
        return "Claude bıraktı; onaylarsan yapılır."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(entry.line, systemImage: isDayPlan ? "calendar.badge.clock" : "hand.raised").font(.subheadline)
            Text(note).font(.caption).foregroundStyle(Theme.muted)
            if link.twin(of: entry) != nil {
                Label("Aynısı bugün bir kez daha geldi; ikisini de onaylarsan iki kez eklenir.", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(Theme.warning)
            }
            if let dayProblem { Text(dayProblem).font(.caption).foregroundStyle(Theme.warning) }


            if let off = link.approvalOffNote { Text(off).font(.caption).foregroundStyle(Theme.warning) }
            HStack {
                if isDayPlan {
                    Button("Planı gör") { showDay() }.buttonStyle(ThemePrimaryButtonStyle())
                        .disabled(link.dayIntent(of: entry) == nil || !link.mayApprove)
                } else {
                    Button("Onayla") { link.decide(entry.id, approve: true) }.buttonStyle(ThemePrimaryButtonStyle())
                        .disabled(!link.mayApprove)
                }
                Button("Vazgeç", role: .cancel) { link.decide(entry.id, approve: false) }.buttonStyle(.bordered)
            }
            .controlSize(.small)
            if isDayPlan, link.dayIntent(of: entry) == nil {
                Text("Plan okunamadı; Claude'dan yeniden göndermesini iste.").font(.caption).foregroundStyle(Theme.warning)
            }
        }
        .padding(.vertical, 2)
        .sheet(item: $dayShown) { shown in
            DayProposalSheet(shown: shown, refresh: { link.proposeWaitingDay(shown.intent, for: entry) },
                             confirm: { p in link.approveDay(entry.id, p) },
                             message: { link.message ?? link.dayMessage() }) {}
        }
    }

    private func showDay() {
        guard let intent = link.dayIntent(of: entry) else { return }
        guard let p = link.proposeWaitingDay(intent, for: entry) else {
            dayProblem = link.dayMessage() ?? "Plan şu an hazırlanamıyor."
            return
        }
        dayProblem = nil


        dayShown = DayShown(bubbleID: UUID(), intent: intent, madeAt: Date(), ownerText: "", proposal: p)
    }
}


struct ClaudeInboxCard: View {
    let link: ClaudeLink

    var body: some View {
        let entries = (link.doneToday + link.doneTomorrow).filter { $0.awaiting == nil }
        let waiting = link.awaitingApproval


        let note = waiting.isEmpty ? nil : link.decisionNote
        if !entries.isEmpty || !waiting.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("Claude'dan gelenler", systemImage: "sparkles").font(.headline)


                if let note {
                    Label(note, systemImage: "exclamationmark.triangle")
                        .font(.subheadline).foregroundStyle(Theme.warning)
                }
                ForEach(waiting) { e in ClaudeApprovalRow(entry: e, link: link) }
                ForEach(entries.suffix(6).reversed()) { e in ClaudeEntryRow(entry: e, link: link) }
                if let problem = link.problem {
                    Text(problem).font(.caption).foregroundStyle(Theme.warning)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.area(.tus).opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        }
    }
}




private struct ClaudeConsentSection: View {
    @Bindable var link: ClaudeLink
    @State private var confirmReal = false
    @State private var showMore = false

    var body: some View {
        Section {
            Toggle("Gerçek verilerim Claude'a gitsin", isOn: Binding(
                get: { link.realDataToClaude },
                set: { on in if on { confirmReal = true } else { link.realDataToClaude = false } }))
        } header: { Text("Claude'a ne gitsin") } footer: {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Self.bullets, id: \.self) { (line: String) in
                    Text("• " + line)
                }

                Button(showMore ? "Daha az" : "Daha fazla") { showMore.toggle() }
                    .font(.footnote.weight(.semibold))
                if showMore {
                    Text(Self.note)
                }
            }
        }
        .alert("Gerçek verilerin Claude'a gitsin mi?", isPresented: $confirmReal) {
            Button("Evet, gitsin") { link.realDataToClaude = true }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text(Self.note)
        }
    }


    static let bullets: [String] = [
        "Gider: aşağıda seçtiğin bölümlerin özeti ve Claude'un bıraktığı işlerin sonucu. Kendi Cloudflare sunucundan geçer, şifrelenmez.",
        "Hiç gitmez: API anahtarı, harcama defteri, fotoğraflar.",
        "Kapatınca: tek bir silme isteği gider (içinde veri yok); sunucudaki son özet silinir.",
        "Kapalıyken başka hiçbir şey gitmez; Claude'dan iş ya da gönderi alınmaz."
    ]

    static let note = "Açınca aşağıda seçtiğin bölümlerin özeti (plan, liste, TUS kayıtları, takvim, koçun notları), Claude'un bıraktığı işlerin sonucu ve kart/içindekiler gönderileri kendi Cloudflare sunucundan geçer; şifrelenmez. API anahtarı, harcama defteri ve fotoğraflar gitmez. Kapatınca uygulama sunucuya tek bir silme isteği gönderir (içinde veri yok): sunucudaki son özet silinir ve Claude onu artık okuyamaz; iki cihaz bağlıysa öbürünün özeti de silinir, o cihazda anahtar açıksa kendi özetini yeniden gönderir. Silinemezse burada yazar ve her eşitlemede yeniden denenir. Claude'a daha önce bildirilmiş iş sonuçları sunucuda kalır; hepsini silmek için \"Sunucudaki verileri sil\". Kapalıyken başka hiçbir şey gitmez, Claude'dan iş ya da gönderi alınmaz."
}



struct DayShown: Identifiable {
    var id: UUID { proposal.id }
    let bubbleID: UUID
    let intent: DayIntent
    let madeAt: Date
    let ownerText: String
    let proposal: TodayScreenModel.DayProposal
}



struct DayProposalSheet: View {
    let shown: DayShown
    let refresh: () -> TodayScreenModel.DayProposal?
    let confirm: (TodayScreenModel.DayProposal) -> Bool
    let message: () -> String?
    let applied: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var current: TodayScreenModel.DayProposal?
    @State private var problem: String?

    var body: some View {
        let p = current ?? shown.proposal
        NavigationStack {
            List { Group {
                if let problem { Section { Text(problem).foregroundStyle(Theme.warning) } }
                if p.ahead {

                    Section { Text("Yarına kaydedilir; bugünün listesi ve planı değişmez. 05:00'ten sonra Bugün'de görünür.") }
                }
                if !p.draft.assumptions.isEmpty || !p.draft.notes.isEmpty {
                    Section("Bilmen gerekenler") {
                        ForEach(p.draft.assumptions, id: \.self) { Label($0, systemImage: "lightbulb") }
                        ForEach(p.draft.notes, id: \.self) { Label($0, systemImage: "info.circle") }
                    }
                }
                let planChanges = p.diff.map(TodayText.diffSummary) ?? []
                if !p.draft.changes.isEmpty || !planChanges.isEmpty {
                    Section {
                        ForEach(p.draft.changes, id: \.self) { Text($0) }
                        ForEach(planChanges, id: \.self) { Text($0).foregroundStyle(Theme.muted) }
                    } header: { Text("Değişecekler") } footer: {
                        Text("Bitmiş, kilitli ve şu an süren işe dokunulmaz. Hiçbir iş kendiliğinden ertesi güne geçmez.")
                    }
                }
                Section("Plan · Enerji: \(TodayText.dayType(p.plan.dayType))") {
                    if p.plan.items.isEmpty {
                        Text("Yerleştirilecek iş yok.").foregroundStyle(Theme.muted)
                    }
                    ForEach(p.plan.items, id: \.taskID) { item in
                        HStack(spacing: 14) {
                            Text(TodayText.range(item.range)).font(.body.monospacedDigit().weight(.semibold))
                            Text(p.title(item.taskID))
                            Spacer()
                            if p.studyIDs.contains(item.taskID.rawValue) {
                                Text("TUS").font(.caption.weight(.bold)).foregroundStyle(Theme.area(.tus))
                            }
                        }
                    }
                }
                if !p.plan.overflow.isEmpty {
                    Section {
                        ForEach(p.plan.overflow, id: \.taskID) { o in
                            LabeledContent(p.title(o.taskID), value: TodayText.overflow(o.reason))
                        }
                    } header: { Text("Sığmayanlar") } footer: { Text("Hiçbir iş silinmez; listede bekler.") }
                }
                if !p.plan.conflicts.isEmpty {
                    Section("Kararını bekleyenler") {
                        ForEach(Array(p.plan.conflicts.enumerated()), id: \.offset) { _, c in
                            Text(TodayText.conflict(c, title: { p.title($0) }))
                        }
                    }
                }
                Section {
                    LabeledContent("Toplam ders", value: TodayText.duration(p.studyMinutes))
                    if let line = p.shortfallLine {
                        Text(line).font(.footnote).foregroundStyle(Theme.muted)
                    }
                }
                Section {
                    Button {
                        if confirm(p) {
                            applied()
                            dismiss()
                        } else {
                            problem = message() ?? "Kaydedilemedi."
                            current = refresh()
                        }
                    } label: {
                        Label("Planı uygula", systemImage: "checkmark.circle.fill")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(ThemePrimaryButtonStyle())
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } footer: {
                    Text("Uymayan yer varsa vazgeç ve koça yaz: “sporu yarına al”, “şu iş 2 saat”, “16:00'da başlıyorum”.")
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle(p.ahead ? "Yarının planı" : "Günün planı")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
            }
        }
    }
}
