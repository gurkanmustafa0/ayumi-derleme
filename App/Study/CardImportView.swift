import Foundation
import SwiftUI
import UniformTypeIdentifiers
#if canImport(StudyDomain)
import StudyDomain
#endif



struct ClaudeDeckInput: Identifiable {
    let id: String
    let name: String
    let count: Int
    let data: Data
}







@MainActor
struct CardImportView: View {
    let workspace: PilotStudyWorkspace
    let commit: @MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool
    var claudeDeck: ClaudeDeckInput? = nil

    var onAdded: @MainActor () -> Bool = { true }

    @State private var choosingFile = false
    @State private var selection: StudyCardImportSelection?

    @State private var pending: (data: Data, format: DeckImport.Format)?
    @State private var deletedDeckNotice = false

    @State private var size: CardImportSize?
    @State private var message: String?

    @State private var added = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List { Group {
                if let claudeDeck {
                    Section {
                        Text(verbatim: "Claude'dan kart destesi: " + StudyCardImportSelection.displayText(claudeDeck.name)
                             + " — " + String(claudeDeck.count) + " kart")
                            .font(.headline)
                    } footer: {
                        Text("Önizlemeye bak. \"Ekle\"ye basmadan hiçbir kart eklenmez. Ön yüzü destedekiyle aynı olan kart ikinci kez eklenmez.")
                    }
                } else {
                    Section {
                        Button {
                            selection = nil
                            message = nil
                            deletedDeckNotice = false
                            choosingFile = true
                        } label: {
                            Label(selection == nil ? "Dosya seç" : "Başka dosya seç", systemImage: "doc.badge.plus")
                        }
                    } footer: {
                        Text("Anki'den: Dosya › Dışa aktar › \"Düz metin notlar (.txt)\". Ayrıca bu uygulamanın JSON ve CSV deste dosyaları. En çok 2 MB ve 5000 kart.")
                    }
                }
                if deletedDeckNotice {
                    Section {
                        Text("Bu deste daha önce silinmişti, o yüzden kendiliğinden geri eklenmez.")
                        Button("Yine de yeniden ekle") { prepareAgain() }
                    }
                }
                if let state = selection {
                    previewSections(state)
                }
                if let message {
                    Section { Text(verbatim: message) }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle(claudeDeck == nil ? "Kart yükle" : "Claude'dan kart destesi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } }
            }
            .onAppear { prepareClaudeDeck() }
            .fileImporter(isPresented: $choosingFile,
                          allowedContentTypes: [.plainText, .tabSeparatedText, .json, .commaSeparatedText]) { result in
                switch result {
                case .success(let url): prepare(url)
                case .failure:
                    selection = nil
                    message = "Dosya açılamadı. Yeniden seç."
                }
            }
        }
    }

    @ViewBuilder
    private func previewSections(_ state: StudyCardImportSelection) -> some View {
        let preview = state.preview
        Section {
            LabeledContent("Deste") { Text(verbatim: StudyCardImportSelection.displayText(preview.deck.title)) }
            if preview.fileLabelsAreDisplayOnly {
                LabeledContent("Dosya dersi") { Text(verbatim: StudyCardImportSelection.displayText(preview.courseLabel)) }
                LabeledContent("Dosya konusu") { Text(verbatim: StudyCardImportSelection.displayText(preview.topicLabel)) }
                Text("Dosya etiketleri desteyi bir kitap veya konuya otomatik bağlamaz. Kaynak göstermek için kaynak bilgisini cevap metnine yaz.")
                    .font(.caption).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if preview.createsDeck {
                Text(preview.revivesDeletedDeck ? "Silinen deste yeni olarak eklenecek." : "Yeni deste olarak eklenecek.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            if preview.unarchivesDeck {
                Text("Bu deste arşivde; eklenirse arşivden çıkar.")
                    .font(.caption).foregroundStyle(Theme.warning)
            }
            if let size {
                LabeledContent("Deste boyutu", value: TUSCards.kilobytes(size.deckBytes))
                if size.fits && size.overSyncBudget {
                    Text(TUSCards.bigDeckNote).font(.caption).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            LabeledContent("Eklenecek kart", value: String(state.insertionCount))
            if !preview.conflicts.isEmpty {
                LabeledContent("Değişen kart", value: String(preview.conflicts.count))
            }
            if preview.unchanged > 0 { LabeledContent("Aynı kalan", value: String(preview.unchanged)) }
            if preview.blocked > 0 {
                Text("Daha önce silinen ya da arşivlenen " + String(preview.blocked) + " kart eklenmeyecek.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            if preview.duplicatesInFile > 0 {
                Text((claudeDeck == nil ? "Dosyada" : "Gelen destede") + " iki kez geçen " + String(preview.duplicatesInFile) + " not bir kez alındı.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            if preview.skippedCards > 0 {
                Text("Bir yüzü boş kalan " + String(preview.skippedCards) + " not alınmadı.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            if preview.tooLongCards > 0 {
                Text("Bir yüzü çok uzun olan " + String(preview.tooLongCards) + " not alınmadı (bir yüz en çok 8 KB, yaklaşık 4000 Türkçe harf).")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            if preview.skippedMedia > 0 {
                Text("Ses ve resimler alınmadı (" + String(preview.skippedMedia) + ").")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        } header: { Text("Önizleme") }

        if let size, !size.fits {
            Section {
                Label(TUSCards.tooLargeText(size), systemImage: "exclamationmark.triangle")
                    .font(.subheadline).foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        if state.hasControlWarning {
            Section("Metin uyarısı") {
                Text("Dosyada görünmeyen ya da yazı yönünü değiştiren karakterler var. Önizlemede [U+…] olarak gösterilir; kart metni değiştirilmez.")
                    .font(.subheadline)
                if !preview.controlWarningRows.isEmpty {
                    Text("Uyarılı kart: " + String(preview.controlWarningRows.count)).font(.caption)
                }
                Toggle("Gördüm, devam et", isOn: Binding(
                    get: { selection?.warningAcknowledged ?? false },
                    set: { selection?.acknowledgeWarning($0) }))
            }
        }

        if !preview.conflicts.isEmpty {
            Section {
                Button(state.replacementCount == preview.conflicts.count ? "Hiçbirini güncelleme" : "Hepsini güncelle") {
                    let all = state.replacementCount != preview.conflicts.count
                    for conflict in preview.conflicts { replace(conflict.incoming.id, selected: all) }
                }
                ForEach(preview.conflicts, id: \.incoming.id) { conflict in
                    VStack(alignment: .leading, spacing: 8) {
                        facePair("Şimdiki", front: conflict.existing.front, back: conflict.existing.back)
                        facePair(claudeDeck == nil ? "Dosyadaki" : "Claude'un", front: conflict.incoming.front, back: conflict.incoming.back)
                        Toggle("Bu kartı güncelle", isOn: Binding(
                            get: { selection?.replacing.contains(conflict.incoming.id) ?? false },
                            set: { replace(conflict.incoming.id, selected: $0) }))
                    }
                }
            } header: { Text("Değişen kartlar") } footer: {
                Text("Seçmediğin kart olduğu gibi kalır. Güncellenen kartın tekrar tarihi ve geçmişi değişmez.")
            }
        }

        if !preview.newCards.isEmpty {
            Section("Yeni kartlar") {
                ForEach(preview.newCards.prefix(30), id: \.id) { card in
                    facePair(nil, front: card.front, back: card.back)
                }
                if preview.newCards.count > 30 {
                    Text("ve " + String(preview.newCards.count - 30) + " kart daha").font(.caption).foregroundStyle(Theme.muted)
                }
            }
        }

        Section {
            Button {
                confirm()
            } label: {
                Text(state.insertionCount + state.replacementCount == 0 && !preview.createsDeck
                     ? "Değişiklik yok" : (claudeDeck == nil ? "Kartları ekle" : "Ekle"))
                    .font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(ThemePrimaryButtonStyle())
            .disabled(!state.canConfirm || (state.insertionCount + state.replacementCount == 0 && !preview.createsDeck)
                      || size?.fits == false)
            Button("Vazgeç", role: .cancel) {

                if claudeDeck != nil { dismiss(); return }
                selection = nil
                message = nil
            }
        } footer: {
            if claudeDeck != nil && state.insertionCount + state.replacementCount == 0 && !preview.createsDeck {
                Text("Bu kartların hepsi destede zaten var. TUS ekranında \"Reddet\" ile gelen kutusundan kaldırabilirsin.")
            } else {
                Text("Yeni kartlar günde en çok 20 tane olarak gelir.")
            }
        }
    }

    private func facePair(_ label: String?, front: String, back: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let label { Text(label).font(.caption.weight(.semibold)).foregroundStyle(Theme.muted) }
            Text(verbatim: StudyCardImportSelection.displayText(front)).font(.subheadline.weight(.medium)).lineLimit(4)
            Text(verbatim: StudyCardImportSelection.displayText(back)).font(.caption).foregroundStyle(Theme.muted).lineLimit(4)
        }
    }

    private func prepare(_ url: URL) {
        selection = nil
        size = nil
        message = nil
        deletedDeckNotice = false
        let format: DeckImport.Format
        switch url.pathExtension.lowercased() {
        case "json": format = .json
        case "csv": format = .csv
        case "txt", "tsv": format = .ankiText(fileName: url.lastPathComponent)
        default:
            message = "Bu dosya türü okunamıyor. Anki .txt, JSON ya da CSV dosyası seç."
            return
        }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let data = try DeckImport.readBounded(handle)
            pending = (data, format)
            try makePreview(data, format: format, allowDeleted: false)
        } catch StudyCardImport.Failure.deletedDeck(_) {
            deletedDeckNotice = true
        } catch {
            message = Self.problem(error)
        }
    }


    private func prepareClaudeDeck() {
        guard let claudeDeck, pending == nil, !added else { return }
        let format = SentCardDeck.format(name: claudeDeck.name)
        pending = (claudeDeck.data, format)
        do {
            try makePreview(claudeDeck.data, format: format, allowDeleted: false)
        } catch StudyCardImport.Failure.deletedDeck(_) {
            deletedDeckNotice = true
        } catch {
            message = Self.problem(error)
        }
    }

    private func prepareAgain() {
        guard let pending else { return }
        deletedDeckNotice = false
        do {
            try makePreview(pending.data, format: pending.format, allowDeleted: true)
        } catch {
            message = Self.problem(error)
        }
    }

    private func makePreview(_ data: Data, format: DeckImport.Format, allowDeleted: Bool) throws {
        let preview = try workspace.previewCardImport(data, format: format, allowDeletedDeck: allowDeleted)
        selection = StudyCardImportSelection(preview: preview)
        size = try? workspace.cardImportSize(preview, syncEnabled: TUSCards.syncEnabled)
    }

    private func replace(_ id: String, selected: Bool) {
        do { try selection?.setReplacement(id, selected: selected) }
        catch { selection = nil; message = "Önizleme yenilenmeli. " + reopenHint }
    }

    private func confirm() {
        guard let state = selection else { return }
        do {
            let ids = try state.confirmedReplacements()

            var copy = workspace
            let sync = TUSCards.syncEnabled
            let outcome = try copy.importCards(state.preview, replacing: ids, syncEnabled: sync)
            guard commit({ _ = try $0.importCards(state.preview, replacing: ids, syncEnabled: sync) }) else { return }
            selection = nil
            pending = nil
            var parts: [String] = []
            if outcome.inserted > 0 { parts.append(String(outcome.inserted) + " kart eklendi") }
            if outcome.updated > 0 { parts.append(String(outcome.updated) + " kart güncellendi") }
            var text = parts.isEmpty ? "Değişiklik yok." : parts.joined(separator: ", ") + "."
            if claudeDeck != nil {
                added = true
                text += " Deste: " + state.preview.deck.title + "."

                if !onAdded() {
                    text += " Gelen kutusundan kaldırılamadı; TUS ekranında \"Reddet\" ile kaldırabilirsin, kartlar destede kalır."
                }
            }
            message = text
        } catch StudyCardImport.Failure.staleWorkspace {
            selection = nil
            message = "Kartlar bu arada değişti. " + reopenHint
        } catch PilotCardError.tooLargeForSync(let found) {
            size = found
            message = TUSCards.tooLargeText(found)
        } catch PilotCardError.tooLargeForDevice(let found) {
            size = found
            message = TUSCards.tooLargeText(found)
        } catch {
            selection = nil
            message = "Kartlar eklenemedi. Hiçbir şey değişmedi."
        }
    }

    private var reopenHint: String {
        claudeDeck == nil ? "Dosyayı yeniden seç." : "Kapatıp önizlemeyi yeniden aç."
    }

    private static func problem(_ error: Error) -> String {
        if let failure = error as? DeckImport.Failure {
            switch failure {
            case .tooLarge: return "Dosya 2 MB'tan büyük. Desteyi parçalara bölüp ayrı ayrı yükle."
            case .invalidCount: return "Dosyada kart bulunamadı ya da 5000'den fazla kart var. Anki'den \"Düz metin notlar (.txt)\" olarak dışa aktar."
            case .invalidEncoding: return "Dosya okunamadı (UTF-8 metin olmalı)."
            case .unsupportedVersion: return "Bu deste dosyasının sürümü desteklenmiyor."
            case .duplicateID(let row): return "Dosyada aynı kart iki kez var (kart " + String(row) + ")."
            case .invalidCard(let row): return "Kart " + String(row) + " okunamadı (boş ya da çok uzun)."
            case .malformedCSV(let row), .mixedDeck(let row): return "CSV satırı " + String(row) + " okunamadı."
            default: return "Dosya beklenen biçimde değil."
            }
        }
        if let failure = error as? StudyCardImport.Failure, case .catalogIdentityCollision = failure {
            return "Dosya kaydedilemedi. Hiçbir şey değişmedi."
        }
        return "Dosya okunamadı. Hiçbir şey değişmedi."
    }
}
