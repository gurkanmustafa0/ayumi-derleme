import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif







@MainActor
enum AIRehearsalSession {
    static let server = AIRehearsalFlowTransport()
    private static var shared: CoachScreenModel?
    static var model: CoachScreenModel {
        if let shared { return shared }
        let made = CoachScreenModel(rehearsal: server)
        shared = made
        return made
    }
}

struct AIRehearsalFlowView: View {
    private var server: AIRehearsalFlowTransport { AIRehearsalSession.server }
    @State private var model: CoachScreenModel?
    @State private var behavior: AIRehearsalFlowTransport.Behavior = .answer
    @State private var sends = 0
    @State private var message: String?

    var body: some View {
        Form { Group {
            Section {
                Label("SENTETİK PROVA · İNTERNET YOK", systemImage: "hand.tap").font(.headline)
                Text("Gerçek koç ekranının mantığı ve gerçek önizleme kullanılır, ama karşıda sahte bir sunucu vardır. Uydurma anahtar, uydurma plan, ayrı bir prova defteri. Gerçek anahtar, gerçek defter ve yapay zekâ kapısı değişmez.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
                LabeledContent("Paket", value: BuildStamp.commit)
                LabeledContent("Sahte sunucuya giden istek", value: "\(sends)")
                Picker("Sunucu ne yapsın?", selection: $behavior) {
                    Text("Cevap versin").tag(AIRehearsalFlowTransport.Behavior.answer)
                    Text("Bağlantı kopsun").tag(AIRehearsalFlowTransport.Behavior.lost)
                    Text("Takılı kalsın").tag(AIRehearsalFlowTransport.Behavior.hang)
                }
                .onChange(of: behavior) { _, next in server.behavior = next }
            }

            if let model {
                Section {
                    Button {
                        model.send(.tired, context: AIRehearsal.syntheticContext)
                    } label: { Label("Örnek mesajı hazırla", systemImage: "paperplane") }
                    .disabled(model.isSending || model.pending != nil)
                    if model.isSending { HStack { ProgressView(); Text("Sahte sunucu bekleniyor…") } }
                    ForEach(model.bubbles) { bubble in
                        Text((bubble.fromCoach ? "Koç: " : "Sen: ") + bubble.text)
                            .font(.footnote)
                            .foregroundStyle(bubble.note != nil ? Theme.warning : Color.primary)
                    }
                } header: { Text("Akış") }

                Section {
                    if let ledger = model.ledger {
                        if ledger.entries.isEmpty { Text("Kayıt yok").foregroundStyle(Theme.muted) }
                        ForEach(ledger.entries, id: \.operationID) { entry in
                            LabeledContent(state(entry.state), value: (entry.actual ?? entry.reserved).description)
                        }
                        ForEach(model.unknownEntries, id: \.operationID) { entry in
                            Button("Belirsiz kaydı 0 TL olarak kapat") {
                                model.resolve(entry, lira: 0, billedMonth: entry.month)
                            }
                        }
                    } else {
                        Label("Prova defteri okunamadı; gönderim kapalı.", systemImage: "exclamationmark.octagon")
                            .foregroundStyle(Theme.warning)
                    }
                    Button("Provayı sıfırla", role: .destructive) {
                        message = model.resetRehearsal() ? "Prova defteri silindi." : "Sıfırlanamadı (istek sürüyorsa bekle)."
                    }
                    if let message { Text(message).font(.footnote) }
                } header: { Text("Prova defteri (Keychain, ayrı kayıt)") }
            }

            Section {
                Text("1. \"Cevap versin\" → Örnek mesajı hazırla → önizlemede **Vazgeç**. Sayaç değişmemeli, defter boş kalmalı.")
                Text("2. Tekrar hazırla → **Gönder**. Sayaç 1 artmalı, koç cevabı görünmeli, kayıt \"kapandı\" olmalı.")
                Text("3. \"Takılı kalsın\" → hazırla → Gönder → uygulamayı tamamen kapat (yukarı kaydır). Aç, buraya gel: kayıt \"belirsiz\" olmalı ve yeni mesaj gönderilmemeli (sayaç 0'da kalmalı).")
                Text("4. Belirsizi kapat → \"Bağlantı kopsun\" → hazırla → Gönder: kayıt \"belirsiz\", sayaç 1 artar. Bir daha dene: gönderilmemeli.")
                Text("5. Bitince **Provayı sıfırla**. Her adımın ekran görüntüsünü gönder.")
            } header: { Text("Adımlar") }
                .font(.footnote)
        }.listRowBackground(Theme.card) }
        .themedList()
        .navigationTitle("Gerçek ekranla prova")
        .sheet(item: Binding(get: { model?.pending }, set: { if $0 == nil { model?.cancelPending() } })) { item in
            if let model { CoachSendPreview(model: model, item: item) }
        }
        .task {
            if model == nil { model = AIRehearsalSession.model }
            behavior = server.behavior
            while !Task.isCancelled {
                sends = server.sends
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }
    }

    private func state(_ s: AIBudgetLedger.State) -> String {
        switch s {
        case .pending: return "bekliyor"
        case .unknown: return "belirsiz (ayrılmış)"
        case .settled: return "kapandı"
        case .released: return "iade (ücret yok)"
        }
    }
}
