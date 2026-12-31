import SwiftUI
#if canImport(PDFKit)
import PDFKit
#endif
#if canImport(UIKit)
import UIKit
#endif
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif









struct ScheduleDraftSheet: View {
    @Bindable var model: LifePilotScreenModel
    let rows: [ScheduleImport.Row]

    var notes: [String] = []

    var outside: (LocalDay) -> [ScheduleImport.Kept]? = { _ in nil }
    @Environment(\.dismiss) private var dismiss

    @State private var chosen = ScheduleImport.Picks()
    @State private var started = false
    @State private var problem: String?
    @State private var added: String?

    private func draft() -> ScheduleImport.Draft? {
        model.state.map { ScheduleImport.draft(rows: rows, state: $0, outside: outside) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let draft = draft() { list(draft) } else {
                    Text("Yaşam kayıtları okunamadı; taslak hazırlanamadı.").foregroundStyle(Theme.warning).padding()
                }
            }
            .navigationTitle("Çizelge taslağı")
            .alert("Dersler kaydedildi, plan uymuyor", isPresented: Binding(get: { added != nil }, set: { if !$0 { added = nil; model.eventPlanWarning = nil; dismiss() } })) {
                Button("Tamam") { added = nil; model.eventPlanWarning = nil; dismiss() }
            } message: { Text(added ?? "") }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    let count = picked(draft()).count
                    Button("Takvime ekle (\(count))") { add() }.disabled(count == 0)
                }
            }
            .onAppear {
                guard !started, let draft = draft() else { return }
                started = true
                chosen = ScheduleImport.Picks(draft.addable)
            }
        }
    }

    private func picked(_ draft: ScheduleImport.Draft?) -> [ScheduleImport.Entry] {
        (draft?.entries ?? []).filter { $0.canAdd && chosen.has($0) }
    }

    @ViewBuilder
    private func list(_ draft: ScheduleImport.Draft) -> some View {
        let changed = draft.asked.filter { if case .changed = $0.status { return true } else { return false } }
        let removed = draft.asked.filter { $0.status == .removedEarlier }
        let over = draft.asked.filter { $0.status == .new }
        let his = draft.alreadyThere.filter { if case .editedByHim = $0.status { return true } else { return false } }
        let same = draft.alreadyThere.filter { $0.status == .same }
        List {
            Section {
                Text(Self.summary(draft)).font(.subheadline).foregroundStyle(Theme.muted)
                ForEach(notes, id: \.self) { Text($0).font(.caption).foregroundStyle(Theme.muted) }
                if draft.cut > 0 {
                    Text("En çok \(ScheduleImport.rowLimit) satır alınır; \(draft.cut) satır taslakta yok.").font(.caption).foregroundStyle(Theme.warning)
                }
                if let problem { Text(problem).font(.subheadline).foregroundStyle(Theme.warning) }
            }
            pickable("Eklenebilir", draft.addable, footer: nil)
            pickable("Çakışan ya da denetlenemeyen", over, footer: "Bunlar seçili gelmez. Yine de eklemek istediğini kendin seç.", all: true)
            pickable("Çizelgede değişmiş", changed, footer: "Seçersen takvimdeki kayıt çizelgedeki yeni hâline çevrilir.")
            pickable("Daha önce silmiştin", removed, footer: "Seçmezsen geri gelmez.")
            if !his.isEmpty {
                Section {
                    ForEach(his) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Self.row(entry)
                            if case .editedByHim(let now) = entry.status {
                                Text("Takvimde sen değiştirdin: \(now). Çizelgedeki saat geri getirilmez.")
                                    .font(.caption).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                } header: { Text("Senin düzelttiklerin") }
            }
            if !draft.unclear.isEmpty {
                Section {
                    ForEach(draft.unclear) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Self.row(entry)
                            Text(entry.problems.map(\.text).joined(separator: " · "))
                                .font(.caption).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } header: { Text("Belirsiz, eklenmeyecek") } footer: {
                    Text("Bunları doğrusunu bilerek Takvim'den kendin ekleyebilirsin.")
                }
            }
            if !same.isEmpty {
                Section("Takvimde zaten var") { ForEach(same) { Self.row($0) } }
            }
        }
    }

    @ViewBuilder
    private func pickable(_ title: String, _ entries: [ScheduleImport.Entry], footer: String?, all: Bool = false) -> some View {
        if !entries.isEmpty {
            Section {
                ForEach(entries) { entry in
                    Button {
                        chosen.toggle(entry)
                    } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Image(systemName: chosen.has(entry) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(chosen.has(entry) ? Theme.accent : Theme.muted)
                            VStack(alignment: .leading, spacing: 2) {
                                Self.row(entry)
                                if case .changed(let was) = entry.status {
                                    Text("Takvimdeki: \(was)").font(.caption).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                                }
                                if !entry.problems.isEmpty {
                                    Text(entry.problems.map(\.text).joined(separator: " · "))
                                        .font(.caption).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen.has(entry) ? .isSelected : [])
                }
                if all, entries.count > 1 {
                    Button("Bu bölümdekilerin hepsini seç") { chosen.add(entries) }
                }
            } header: { Text(title) } footer: { if let footer { Text(footer) } }
        }
    }

    private func add() {
        problem = nil




        guard let draft = draft(), !chosen.seen.isEmpty else { return }
        let stale = chosen.stale(in: draft)
        guard stale.isEmpty else {
            chosen.dropStale(in: draft)
            problem = "Seçtiğin \(stale.count) satır sen seçtikten sonra değişti. Hiçbir şey yazılmadı; listeye yeniden bakıp seç."
            return
        }
        if model.addSchedule(rows: rows, chosen: chosen.seen, outside: outside) {


            if let warning = ScheduleImport.afterAdd(planWarning: model.eventPlanWarning) { added = warning } else { dismiss() }
        }
        else { problem = model.message ?? "Eklenemedi. Hiçbir şey yazılmadı." }
    }

    private static func summary(_ draft: ScheduleImport.Draft) -> String {
        var parts = ["\(draft.entries.count) ders satırı"]
        if let span = draft.span { parts.append(span.lowerBound == span.upperBound ? "\(span.lowerBound)" : "\(span.lowerBound) – \(span.upperBound)") }
        if draft.repeated > 0 { parts.append("\(draft.repeated) satır iki kez yazılmıştı, bir kez sayıldı") }
        return parts.joined(separator: " · ") + ". Onaylamadan takvime hiçbir şey yazılmaz."
    }

    private static func row(_ entry: ScheduleImport.Entry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.title.isEmpty ? "(adı okunamadı)" : entry.title).font(.subheadline).foregroundStyle(Theme.text)
            Text(when(entry.row)).font(.caption).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private static func when(_ row: ScheduleImport.Row) -> String {
        let day = row.day.map { "\($0)" } ?? "tarih ?"
        func clock(_ minute: Int?) -> String { minute.map { String(format: "%02d:%02d", $0 / 60, $0 % 60) } ?? "?" }
        let start = clock(row.start), end = clock(row.end)
        return "\(day) · \(start)–\(end)" + (row.code.map { " · " + $0 } ?? "") + " · \(row.page). sayfa"
    }
}

#if canImport(PDFKit) && canImport(UIKit)



enum SchedulePDF {
    static let pageLimit = 60

    struct Read: Identifiable {
        let id = UUID()
        let pages: [String]
        let document: PDFDocument
        func hasText(_ index: Int) -> Bool { !pages[index].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var hasText: Bool { pages.indices.contains(where: hasText) }

        var allText: Bool { pages.indices.allSatisfy(hasText) }
    }

    static func read(_ url: URL) -> Read? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), data.count <= 30_000_000, let document = PDFDocument(data: data),
              !document.isLocked, document.pageCount > 0, document.pageCount <= pageLimit else { return nil }
        let pages = (0..<document.pageCount).map { document.page(at: $0)?.string ?? "" }
        return Read(pages: pages, document: document)
    }


    static func picture(_ document: PDFDocument, page index: Int) -> Data? {
        guard let page = document.page(at: index) else { return nil }
        let box = page.bounds(for: .mediaBox)
        guard box.width > 1, box.height > 1 else { return nil }
        let scale = min(4, 2000 / max(box.width, box.height))
        let size = CGSize(width: box.width * scale, height: box.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.cgContext.translateBy(x: 0, y: size.height)
            context.cgContext.scaleBy(x: scale, y: -scale)
            page.draw(with: .mediaBox, to: context.cgContext)
        }
        return image.jpegData(compressionQuality: 0.9)
    }
}




struct SchedulePagePicker: View {
    let pdf: SchedulePDF.Read
    let openText: () -> Void
    let attach: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if pdf.hasText {
                    Section {
                        Button("Yazısı okunan sayfalardan taslak aç") { dismiss(); openText() }
                    } footer: { Text("Taranmış sayfalardaki dersler bu taslakta olmaz; onları aşağıdan tek tek Koç'a okutabilirsin.") }
                }
                Section {
                    ForEach(pdf.pages.indices, id: \.self) { index in
                        if pdf.hasText(index) {
                            LabeledContent("\(index + 1). sayfa", value: "yazısı okunuyor")
                        } else {
                            Button { dismiss(); attach(index) } label: {
                                LabeledContent("\(index + 1). sayfa", value: "taranmış · Koç'a göster")
                            }
                        }
                    }
                } header: { Text("Sayfalar") } footer: {
                    Text("Seçtiğin sayfa mesajına resim olarak eklenir. Sen göndermeden hiçbir yere gitmez; gönderirsen Koç yalnız okur ve taslak açar.")
                }
            }
            .navigationTitle("Çizelge sayfaları")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } } }
        }
    }
}
#endif
