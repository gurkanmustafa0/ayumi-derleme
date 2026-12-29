import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(SyncContracts)
import SyncContracts
#endif



struct DeviceSyncSection: View {
    @Environment(DeviceSync.self) private var sync: DeviceSync?
    @State private var confirmReset = false

    @State private var emptyAnswer: EmptyAnswer?

    struct EmptyAnswer: Identifiable {
        let module: SyncModule
        let keepingOtherDevice: Bool
        let seen: SyncReviewToken?
        let text: String
        var id: String { SyncModules.name(module) }
    }

    private func answer(_ module: SyncModule, keepingOtherDevice: Bool, seen: SyncReviewToken?) {
        guard let sync else { return }
        if let text = sync.emptyWouldReplace(module, keepingOtherDevice: keepingOtherDevice) {
            emptyAnswer = EmptyAnswer(module: module, keepingOtherDevice: keepingOtherDevice, seen: seen, text: text)
        } else {
            sync.resolve(module, keepingOtherDevice: keepingOtherDevice, seen: seen)
        }
    }

    var body: some View {
        if let sync {
            Section {
                Toggle("Bu cihazı öbür cihazla eşitle", isOn: Binding(get: { sync.enabled }, set: { sync.setEnabled($0) }))
                    .disabled(sync.replicaProblem != nil || sync.preparingFirstLook || sync.firstLook != nil)
                if sync.preparingFirstLook {
                    Label("İki taraftaki kayıtlar okunuyor; hiçbir şey gönderilmiyor…", systemImage: "hourglass").font(.footnote)
                }
                if sync.enabled {
                    LabeledContent("Son eşitleme", value: sync.lastRun.map { ClaudeLinkView.clock.string(from: $0) } ?? "henüz yok")
                    if sync.waitingToSend > 0 {
                        Text("Gönderilmeyi bekleyen \(sync.waitingToSend) bölüm var; bağlantı gelince gider.").font(.footnote).foregroundStyle(Theme.muted)
                    }
                    Button {
                        Task { await sync.run() }
                    } label: {
                        if sync.isRunning { ProgressView() } else { Label("Şimdi eşitle", systemImage: "arrow.triangle.2.circlepath") }
                    }
                    .disabled(sync.isRunning || sync.serverWiped != nil)
                    Toggle("Koç sohbetleri de eşitlensin", isOn: Binding(get: { sync.chatEnabled }, set: { sync.setChatEnabled($0) }))
                    Text(Self.chatNote).font(.footnote).foregroundStyle(Theme.muted)
                }
                if let problem = sync.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning).font(.footnote)
                }
                if let broken = sync.replicaProblem {
                    Label(broken, systemImage: "exclamationmark.octagon").foregroundStyle(Theme.warning).font(.footnote)
                }
                if sync.replicaProblem != nil || sync.switches.started {
                    Button("Eşitleme kaydını sıfırla", role: .destructive) { confirmReset = true }
                        .disabled(sync.isRunning)
                }
                ForEach(sync.quarantined, id: \.module) { item in
                    Text("\(PilotDocumentRules.title(item.module)): \(item.why) Bu bölüm bu turda eşitlenmedi, olduğu gibi duruyor.")
                        .font(.footnote).foregroundStyle(Theme.warning)
                }
                ForEach(sync.waiting, id: \.module) { item in
                    Text("\(PilotDocumentRules.title(item.module)) bekliyor: \(item.why) Kaydedince ya da vazgeçince eşitlenir; bu arada ne gönderilir ne de üstüne yazılır.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
            } header: { Text("İki cihazda ortak veri") } footer: {
                Text(Self.explanation)
            }
            .confirmationDialog("Eşitleme kaydı sıfırlansın mı?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Önce yedek al, sonra sıfırla", role: .destructive) { sync.resetState() }
            } message: {
                Text("Bu cihazdaki veriler silinmez; yedek dosyası alınır ve doğrulanır, alınamazsa sıfırlanmaz. Sonra eşitlemeyi açınca iki tarafı yeniden gösterip sana sorar.")
            }

            if let preview = sync.firstLook {
                FirstSyncChoiceSection(sync: sync, preview: preview)
            }

            if sync.joinWaiting != nil {
                Section {
                    Text("Bu sunucu daha önce silinmiş. Bu cihaz yeni olabilir ya da eşitleme kaydı sıfırlanmış eski bir cihaz olabilir; ikisinde de bir şey kendiliğinden gönderilmez.")
                        .font(.footnote)
                    Button("Bu cihazdaki verilerle katıl") { sync.joinServer() }
                        .buttonStyle(ThemePrimaryButtonStyle())
                    Button("Katılma, eşitlemeyi kapat") { sync.leaveAfterWipe() }
                        .buttonStyle(.bordered)
                    Button("Baştan seç: iki tarafı göster") { sync.startOverWithChoice() }
                        .buttonStyle(.bordered)
                } header: { Text("Senin kararın gerekiyor") } footer: {
                    Text("\"Katıl\" önce bu cihazın yedeğini alır ve doğrular. Sunucuda başka kayıt varsa üstüne yazılmaz; farklıysa sana sorulur. \"Baştan seç\" yedek alır, iki taraftaki kayıtları gösterir ve ilk eşitlemedeki gibi seçtirir.")
                }
            }

            if sync.serverWiped != nil {
                Section {
                    Text("Sunucudaki veriler silinmiş (başka cihazdan ya da sen). Bu cihazdaki kayıtlar kendiliğinden geri yüklenmez; Claude'a özet gönderme de durdu.")
                        .font(.footnote)
                    Button("Bu cihazdakileri yeniden yükle") { sync.restartFromThisDevice() }
                        .buttonStyle(ThemePrimaryButtonStyle())
                    Button("Hiçbir şey yükleme, eşitlemeyi kapat") { sync.leaveAfterWipe() }
                        .buttonStyle(.bordered)
                    Button("Baştan seç: iki tarafı göster") { sync.startOverWithChoice() }
                        .buttonStyle(.bordered)
                } header: { Text("Senin kararın gerekiyor") } footer: {
                    Text("\"Yeniden yükle\" önce bu cihazın yedeğini alır ve doğrular. \"Baştan seç\" de yedek alır, sonra iki taraftaki kayıtları gösterip ilk eşitlemedeki gibi seçtirir.")
                }
            }

            if !sync.questions.isEmpty {
                Section {
                    ForEach(sync.questions, id: \.self) { module in
                        let seen = sync.shown(module)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(PilotDocumentRules.title(module)).font(.headline)
                            Text("Bu bölümü iki cihazda da değiştirmişsin. Hangisi kalsın?")
                                .font(.footnote).foregroundStyle(Theme.muted)
                            NotesMadeTwice(sync: sync, module: module)
                            if let size = sync.sizes(module) {
                                Text("Bu cihazda \(Self.kb(size.mine)), öteki cihazda \(Self.kb(size.theirs)) veri var.")
                                    .font(.footnote).foregroundStyle(Theme.muted)
                            }
                            Button("Bu cihazdakini koru") { answer(module, keepingOtherDevice: false, seen: seen) }
                                .buttonStyle(ThemePrimaryButtonStyle())
                            Button("Öteki cihazdakini al") { answer(module, keepingOtherDevice: true, seen: seen) }
                                .buttonStyle(.bordered)
                        }
                        .padding(.vertical, 4)
                        .disabled(sync.isRunning)
                    }
                } header: { Text("Senin kararın gerekiyor") } footer: {
                    Text("Seçmediğin sürüm silinmez: önce \"Kenara alınanlar\" listesine yazılır, oradan geri alabilirsin.")
                }
                .alert("Boş sürüm dolu olanın yerine geçsin mi?", isPresented: Binding(get: { emptyAnswer != nil },
                                                                                  set: { if !$0 { emptyAnswer = nil } }),
                       presenting: emptyAnswer) { pending in
                    Button("Evet, boş olan kalsın", role: .destructive) {
                        sync.resolve(pending.module, keepingOtherDevice: pending.keepingOtherDevice, seen: pending.seen)
                    }
                    Button("Vazgeç", role: .cancel) {}
                } message: { pending in
                    Text(pending.text + " Kenardakinden geri alabilirsin.")
                }
            }

            if !sync.archive.isEmpty {
                Section {
                    ForEach(sync.archive) { entry in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("\(PilotDocumentRules.title(entry.module)) · \(entry.fromOtherDevice ? "öteki cihazın sürümü" : "bu cihazın sürümü")")
                                .font(.subheadline)
                            Text("\(ClaudeLinkView.clock.string(from: entry.date)) · \(Self.kb(entry.bytes))").font(.caption).foregroundStyle(Theme.muted)
                            HStack {
                                Button("Geri al") { sync.restore(entry) }.buttonStyle(.bordered)
                                Button("Sil", role: .destructive) { sync.discard(entry) }.buttonStyle(.bordered)
                            }
                        }
                    }
                } header: { Text("Kenara alınanlar") } footer: {
                    Text("\"Geri al\" o sürümü bu cihaza yazar (şimdiki hâli \"Veri → önceki kopya\"ya geçer) ve sonraki eşitlemede öbür cihaza gider. Deneme döneminde (uydurma veriyle) kenara alınanlar burada gösterilmez; gerçek verinin üstüne yazılamaz.")
                }
            }
        }
    }

    private static func kb(_ bytes: Int) -> String { bytes < 1024 ? "\(bytes) bayt" : "\(bytes / 1024) KB" }


    static let explanation = "Açınca bu cihazdaki Bugün, Yaşam, TUS ve koçun notları kendi Cloudflare sunucuna kopyalanır ve öbür cihazla eşitlenir. Kopyalar şifrelenmez (karar 0008): sunucu senin hesabında durur, başkasıyla paylaşılmaz. API anahtarı, harcama defteri ve fotoğraflar hiç gönderilmez. İlk açışta iki taraftaki kayıtları gösterir; sen seçmeden hiçbir şey gönderilmez. İki cihazda da aç. Birinde yaptığın değişiklik, internet ve arka plan izin verdikçe öbürüne genelde bir iki dakikada gider. Aynı bölümü iki cihazda ayrı ayrı değiştirirsen hiçbirini ezmez, sana sorar. TUS'ta açık bir oturum ya da yarım bir giriş varken TUS bekler; kaydedince gider. Sunucudaki kopyaları silmek için aşağıdaki \"Sunucudaki verileri sil\"."

    static let chatNote = "Kapalıyken sohbetler yalnız bu cihazda kalır. Açınca iki cihazın sohbetleri birleşir: mesaj kaybolmaz, sildiğin sohbet geri gelmez, eklediğin öğün ya da yaptığın komut öbür cihazda da yapıldı görünür ve tekrar çalışmaz. Yalnız yazılar gider; fotoğraf gitmez. Çok uzarsa öbür cihaza en eski mesajlar gitmez, bu cihazda kalır. İki cihazda da açman gerekir."
}



struct FirstSyncChoiceSection: View {
    let sync: DeviceSync
    let preview: SyncFirstPreview

    @State private var confirming: SyncFirstChoice?

    private func choose(_ choice: SyncFirstChoice) {
        if sync.replacementLines(choice).isEmpty {
            Task { await sync.startFirst(choice) }
        } else {
            confirming = choice
        }
    }

    var body: some View {
        Section {
            Text("İlk eşitleme. Aşağıda iki taraftaki kayıtlar var; sen seçmeden hiçbir şey gönderilmez ya da değişmez.")
                .font(.footnote)
            ForEach(preview.looks, id: \.module) { look in FirstSyncRow(look: look) }
            ForEach(preview.blockers, id: \.self) { why in
                Label(why, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning).font(.footnote)
            }
            Button("Bu cihazdakiler geçerli olsun") { choose(.thisDevice) }
                .buttonStyle(ThemePrimaryButtonStyle()).disabled(!canChoose)
            Button("Öteki cihazdakiler geçerli olsun") { choose(.otherDevice) }
                .buttonStyle(.bordered).disabled(!canChoose || preview.serverIsEmpty)
            Button("Birleştir") { Task { await sync.startFirst(.merge) } }
                .buttonStyle(.bordered).disabled(!canChoose)
            Button("Vazgeç", role: .cancel) { sync.cancelFirstStart() }
        } header: { Text("Hangi cihazın verisi geçerli?") } footer: {
            Text("Önce bu cihazın yedeği alınır ve doğrulanır. \"Bu cihazdakiler\": öteki cihazın farklı olan bölümleri önce \"Kenara alınanlar\"a yazılır, sonra bu cihazdakiler gider. \"Öteki cihazdakiler\": bu cihazın farklı bölümleri önce kenara alınır, sonra öteki cihazdakiler buraya yazılır. \"Birleştir\": yalnız bir tarafta olan bölüm o taraftan alınır, aynı olanlar değişmez, iki tarafta farklı olanları tek tek sorar. Boş taraf (yeni kurulumda uygulamanın kendi eklediği de boş sayılır) hiçbir zaman dolu tarafın üstüne yazılmaz; hangisini seçersen seç dolu taraf kalır.")
        }
        .confirmationDialog("Şunlar değişecek", isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                            titleVisibility: .visible, presenting: confirming) { choice in
            Button("Evet, böyle başlasın", role: .destructive) { Task { await sync.startFirst(choice) } }
            Button("Vazgeç", role: .cancel) {}
        } message: { choice in
            Text(sync.replacementLines(choice).joined(separator: "\n") + "\nKenara alınanları sonra geri alabilirsin.")
        }
    }

    private var canChoose: Bool { preview.blockers.isEmpty && !sync.isRunning }
}

private struct FirstSyncRow: View {
    let look: SyncFirstLook

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(PilotDocumentRules.title(look.module)).font(.headline)
            Text("Bu cihaz: " + Self.text(look.here, look.module)).font(.footnote)
            Text("Öteki cihaz (sunucu): " + Self.text(look.server, look.module)).font(.footnote)
            if look.same {
                Text("İkisi aynı; değişmez.").font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .padding(.vertical, 2)
    }

    private static func text(_ side: SyncFirstLook.Side, _ module: SyncModule) -> String {
        switch side {
        case .empty: return "boş"
        case .blank: return "boş (yalnız uygulamanın kendi eklediği)"
        case let .document(doc): return PilotDocumentRules.summary(module, doc)
        case let .unusable(why): return why
        }
    }
}



private struct NotesMadeTwice: View {
    let sync: DeviceSync
    let module: SyncModule
    @State private var notes: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                Text("\"\(note)\" notunu iki cihazda ayrı işe çevirmişsin ya da ne kalacağına iki ayrı cevap vermişsin. Seçmediğin cihazdaki öbür yeni plan değişiklikleri de kenara alınır; kart ya da hatırlatıcıya çevirdiysen o ayrıca durur, Aklıma geldi sorar.")
                    .font(.footnote)
            }
        }
        .task { notes = await sync.notesMadeTwice(module) }
    }
}
