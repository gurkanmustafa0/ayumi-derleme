import SwiftUI
import UniformTypeIdentifiers
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif




struct DataSafetyView: View {
    let store: PilotFileStore

    let supportedSchema: [OwnerModule: Int]


    let validators: [OwnerModule: (Int, Data) throws -> Void]



    var onDataChanged: (OwnerModule) -> Void


    var holdReason: (OwnerModule) -> String? = { _ in nil }

    @State private var backup = BackupScreenState<RestorePreview>()
    @State private var importing = false
    @State private var status: String?
    @State private var recoverTarget: OwnerModule?
    @State private var restoreTarget: OwnerModule?



    static var exportFolder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("myapp-yedek-hazirlik", isDirectory: true)
    }


    static func cleanUpExports() {
        let fm = FileManager.default
        try? fm.removeItem(at: exportFolder)
        let tmp = fm.temporaryDirectory
        for name in (try? fm.contentsOfDirectory(atPath: tmp.path)) ?? []
        where name.hasPrefix("myapp-yedek-") && name.hasSuffix(".json") {
            try? fm.removeItem(at: tmp.appendingPathComponent(name))
        }
    }

    var body: some View {
        Form { Group {
            if HealthLink.isBuiltIn { HealthSettingsSection() }
            Section {
                Button { prepareExport() } label: { Label("Yedek hazırla", systemImage: "externaldrive.badge.plus") }
                if let exportURL = backup.exportURL {
                    ShareLink(item: exportURL) { Label("Yedeği Dosyalar'a kaydet", systemImage: "square.and.arrow.up") }
                }
            } header: {
                Text("Yedek")
            } footer: {
                Text("Tüm bölümler tek dosyada. Dosya şifresizdir: içindeki kayıtların ve notların açıkça okunabilir. Yalnız kendi Dosyalar'ına kaydet, kimseyle paylaşma. Bu ekrandan çıkınca hazırlık kopyası silinir. Her gün kendiliğinden eklenen işler ve \"bugün yok\" dediklerin de yedeğe girer.")
            }

            Section("Geri yükleme") {
                Button { importing = true } label: { Label("Yedek dosyası seç", systemImage: "doc.badge.arrow.up") }
                if let pending = backup.pending {
                    let p = pending.preview
                    Text("Yedek tarihi: \(p.exportedAt.formatted(date: .abbreviated, time: .shortened))")
                    ForEach(p.modules, id: \.module) { m in
                        LabeledContent(name(m.module), value: m.replacesExisting ? "mevcut verinin yerine geçecek" : "yeni")
                    }
                    if !p.untouched.isEmpty {
                        Text("Dokunulmayacak: \(p.untouched.map(name).joined(separator: ", "))")
                            .foregroundStyle(Theme.muted)
                    }
                    ForEach(p.modules.map(\.module).filter { validators[$0] != nil }, id: \.self) { module in
                        Button("\(name(module)) bölümünü geri yükle (önce yedeklenir)", role: .destructive) { restoreTarget = module }
                    }
                    Text("Her bölüm ayrı geri yüklenir; bir bölüm diğerlerini değiştirmez. Bu cihazın kendi yedeği için kullan. Başka cihaza taşıma şimdilik yalnız uydurma (deneme) verilerle yapılır; gerçek kayıtların taşınması incelemeden sonra açılacak. Rutin için \"bugün yok\" notları son 7 gün saklanır.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                    Button("Vazgeç") { backup.cancelPick() }
                }
            }

            Section {
                ForEach(OwnerModule.allStored.filter { validators[$0] != nil }, id: \.self) { module in
                    Button { recoverTarget = module } label: { Label("\(name(module)): önceki kopyaya dön", systemImage: "clock.arrow.circlepath") }
                }
            } header: {
                Text("Önceki kopya")
            } footer: {
                Text("Bir bölüm açılmazsa son kayıttan önceki haline döner. Şimdiki dosya silinmez.")
            }

            if let status {
                Section { Text(status) }
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .confirmationDialog("Önceki kopyaya dönülsün mü?",
                            isPresented: Binding(get: { recoverTarget != nil }, set: { if !$0 { recoverTarget = nil } }),
                            titleVisibility: .visible, presenting: recoverTarget) { module in
            Button("\(name(module)) son kayıttan önceki haline dönsün", role: .destructive) { recover(module) }
            Button("Vazgeç", role: .cancel) {}
        } message: { module in
            if let date = store.previousGenerationDate(module) {
                Text("\(name(module)) bölümü \(date.formatted(date: .abbreviated, time: .shortened)) tarihli kopyaya döner; sonrasındaki değişiklikler görünmez olur. Şimdiki dosya silinmez, kopyası yanında saklanır.")
            } else {
                Text("\(name(module)) bölümü önceki kopyaya döner. Şimdiki dosya silinmez, kopyası yanında saklanır.")
            }
        }
        .confirmationDialog("Bu bölüm yedekteki haline dönsün mü?",
                            isPresented: Binding(get: { restoreTarget != nil }, set: { if !$0 { restoreTarget = nil } }),
                            titleVisibility: .visible, presenting: restoreTarget) { module in
            Button("\(name(module)) yedekteki haline dönsün", role: .destructive) { restore(module) }
            Button("Vazgeç", role: .cancel) {}
        } message: { module in
            Text("\(name(module)) bölümündeki şimdiki kayıtlar yedektekilerle değişir: yedekten sonra eklediklerin görünmez, yedekten sonra sildiklerin geri gelir. Şimdiki hali önce yedek klasörüne kopyalanır. Yapay zekâ harcama defteri ve anahtar bu işlemden etkilenmez.")
        }
        .onDisappear {
            _ = backup.beginExport()
            Self.cleanUpExports()
        }
        .navigationTitle("Veri ve yedek")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            pickFile(result)
        }
    }

    private func name(_ m: OwnerModule) -> String {
        switch m {
        case .study: return "TUS"
        case .coach: return "Plan"
        case .life: return "Yaşam"
        case .memoryAI: return "Hafıza"
        }
    }

    private func prepareExport() {


        if let old = backup.beginExport() { try? FileManager.default.removeItem(at: old) }
        Self.cleanUpExports()
        do {
            let data = try store.exportAll(supportedSchema: supportedSchema, validators: validators)
            let stamp = Date().formatted(.iso8601.year().month().day())
            try FileManager.default.createDirectory(at: Self.exportFolder, withIntermediateDirectories: true)
            let url = Self.exportFolder.appendingPathComponent("myapp-yedek-\(stamp).json")
            #if os(iOS)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            #else
            try data.write(to: url, options: .atomic)
            #endif
            backup.exported(url)
            status = "Yedek hazır."
        } catch PilotStoreError.invalidExport(let reason) where reason == "export too large" {
            status = "Kayıtlar tek yedek dosyası için çok büyük (en fazla 64 MB); yedek verilmedi. Hiçbir şey değişmedi."
        } catch PilotStoreError.invalidExport(let reason) {

            let module = OwnerModule.allStored.first {
                reason == "\($0.storageName) content rejected" || reason == "\($0.storageName) cannot be checked"
            }
            let prefix = module.map { "\(name($0)) kayıtlarında" } ?? "Kayıtlarda"
            status = prefix + " geçersiz veya doğrulanamayan içerik var; bozuk bir yedek verilmedi. Hiçbir şey değişmedi."
        } catch PilotStoreError.damaged(let module, _) {
            let label = OwnerModule.allStored.first { $0.storageName == module }.map(name)
            let prefix = label.map { "\($0) verisi" } ?? "Bir bölümün verisi"
            status = prefix + " okunamadığı için eksik yedek alınmadı. Önce o bölümü düzelt."
        } catch {
            status = "Yedek hazırlanamadı."
        }
    }

    private func pickFile(_ result: Result<URL, Error>) {

        backup.beginPick()
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {

            let data: Data
            do { data = try PilotFileStore.readLimited(url) } catch {
                status = "Bu dosya çok büyük ya da okunamadı; yedek olarak açılmadı. Hiçbir şey değişmedi."
                return
            }
            let preview: RestorePreview = try store.previewRestore(data, supportedSchema: supportedSchema, validators: validators)
            backup.picked(data, preview)
            status = nil
        } catch PilotStoreError.unsupportedSchema {
            status = "Bu yedek uygulamanın daha yeni bir sürümünden. Önce uygulamayı güncelle."
        } catch PilotStoreError.invalidExport(let reason) where reason.hasSuffix("content rejected") || reason.hasSuffix("cannot be checked") {
            status = "Bu yedekte okunamayan içerik var; geri yüklenmedi. Hiçbir şey değişmedi."
        } catch {
            status = "Bu dosya geçerli bir yedek değil. Hiçbir şey değişmedi."
        }
    }

    private func restore(_ module: OwnerModule) {
        guard let pending = backup.pending, let validate = validators[module] else { return }
        if let why = holdReason(module) { status = why + " Önce kaydet ya da vazgeç; hiçbir şey değişmedi."; return }
        do {
            let copied = try store.restore(module, from: pending.data, preview: pending.preview,
                                           supportedSchema: supportedSchema, validate: validate)
            status = copied == nil ? "\(name(module)) zaten bu yedekle aynı; hiçbir şey değişmedi."
                                   : "\(name(module)) geri yüklendi. Önceki veri yedek klasöründe duruyor."
            onDataChanged(module)


            let fresh: RestorePreview? = try? store.previewRestore(pending.data, supportedSchema: supportedSchema, validators: validators)
            backup.repreviewed(fresh)
        } catch PilotStoreError.stalePreview {
            backup.cancelPick()
            status = "Veri önizlemeden sonra değişti. Dosyayı yeniden seç."
        } catch PilotStoreError.invalidExport {
            status = "\(name(module)) yedeğindeki veri geçerli değil. Hiçbir şey değişmedi."
        } catch {
            status = "Geri yükleme yapılamadı. Mevcut veri yerinde."
        }
    }

    private func recover(_ module: OwnerModule) {
        guard let validate = validators[module], let schema = supportedSchema[module] else { return }
        if let why = holdReason(module) { status = why + " Önce kaydet ya da vazgeç; hiçbir şey değişmedi."; return }
        do {
            try store.restorePreviousGeneration(module, supportedSchema: schema, validate: validate)
            status = "\(name(module)) önceki kopyaya döndü."
            onDataChanged(module)
        } catch PilotStoreError.noPreviousGeneration {
            status = "\(name(module)) için önceki kopya yok."
        } catch PilotStoreError.unsupportedSchema {
            status = "Önceki kopya uygulamanın daha yeni bir sürümünden. Hiçbir şey değişmedi."
        } catch {
            status = "Önceki kopya da okunamadı. Hiçbir şey değişmedi."
        }
    }
}
