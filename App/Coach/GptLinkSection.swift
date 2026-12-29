import SwiftUI
#if canImport(MemoryAI)
import MemoryAI
#endif



struct GptLinkSection: View {
    @Bindable var link: ClaudeLink
    @State private var confirmOn = false

    var body: some View {
        Section {
            if let on = link.gptOn {
                Toggle("GPT bağlanabilsin", isOn: Binding(get: { on }, set: { next in
                    if next { confirmOn = true } else { Task { await link.setGpt(false) } }
                }))
                .disabled(link.gptBusy)
                if on, !link.writesOn {
                    Label("\"Claude iş bırakabilsin\" ve \"Günün planı\" yukarıda kapalıyken GPT'nin bıraktıkları da bekler. İkisini de aç.", systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(Theme.warning)
                }
                if on {
                    DisclosureGroup("ChatGPT'yi nasıl bağlarım?") {
                        ForEach(Array(Self.steps.enumerated()), id: \.offset) { Text("\($0.offset + 1). \($0.element)").font(.footnote) }
                    }
                    Group {
                        Toggle("Günün planını görsün", isOn: field(.plan))
                        Toggle("TUS ilerlememi görsün", isOn: field(.study))
                        Toggle("Su, öğün, spor ve bateriyi görsün", isOn: field(.daily))
                    }
                    .disabled(link.gptBusy)
                    if let host = link.server?.host { LabeledContent("ChatGPT'ye yazılacak adres") { Text("https://\(host)/mcp").textSelection(.enabled) } }
                }
            } else {
                LabeledContent("GPT bağlantısı", value: link.realDataToClaude ? "Kapalı" : "Önce veri iznini aç")
            }
            if let m = link.gptMessage { Text(m).font(.footnote).foregroundStyle(Theme.muted) }
        } header: { Text("GPT") } footer: {
            Text("GPT yalnız açtığın alanları okur ve ekleme yapar: iş, ileri güne iş, su, öğün, bateri/İngilizce süresi, antrenman ve \"bunu bana tekrar sor\" soruları. Düzeltemez, silemez, gün planı yazamaz. Uyku, notlar, takvim, kilo ve anahtarlar hiç gitmez. Kapatınca bağlantısı ve bekleyen işleri hemen kesilir; Claude etkilenmez.")
        }
        .task(id: link.realDataToClaude) { await link.loadGpt() }
        .alert("GPT bağlanabilsin mi?", isPresented: $confirmOn) {
            Button("Aç") { Task { await link.setGpt(true) } }
            Button("Vazgeç", role: .cancel) {}
        } message: { Text("ChatGPT'de bağlarken sunucu parolanı tarayıcıda kendin girersin; parolayı sohbete yazma. Paylaşacağın alanları sonra tek tek açarsın.") }
    }



    static let steps = [
        "Bir kez, tarayıcıda: chatgpt.com/plugins sayfasını aç (telefonda da Safari'den açabilirsin; uygulamanın içinde bu ayar olmayabilir).",
        "Artı düğmesinden kendi sunucunu ekle. Ad: Ayumi. Sunucu adresi: aşağıdaki adres. Giriş türü: OAuth.",
        "Uyarıyı onayla, oluştur ve kur. Açılan sayfada sunucu parolanı gir.",
        "Sohbette @ yazıp Ayumi'yi seç, sonra \"bunu bana tekrar sor\" de.",
        "ChatGPT göndermeden önce kendi onayını sorabilir; izin ver. Soru, Ayumi açılınca kartlara girer.",
        "Listede bu seçenek yoksa ChatGPT paketin desteklemiyor olabilir; aynı işi Claude ile yapabilirsin."
    ]

    private func field(_ f: HelperShare.Fields) -> Binding<Bool> {
        Binding(get: { link.gptShare.contains(f) }, set: { on in Task { await link.setGptField(f, on) } })
    }
}
