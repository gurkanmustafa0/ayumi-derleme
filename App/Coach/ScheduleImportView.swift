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
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<UUID> = []
    @State private var started = false
    @State private var problem: String?

    private var draft: ScheduleImport.Draft { ScheduleImport.draft(rows: rows, calendar: model.state?.events ?? []) }

    var body: some View {
        let draft = draft
        NavigationStack {
            List {
                Section {
                    Text(Self.summary(draft)).font(.subheadline).foregroundStyle(Theme.muted)
                    if let problem { Text(problem).font(.subheadline).foregroundStyle(Theme.warning) }
                }
                if !draft.addable.isEmpty {
                    Section("Eklenebilir") {
                        ForEach(draft.addable) { entry in
                            Button {
                                if chosen.contains(entry.id) { chosen.remove(entry.id) } else { chosen.insert(entry.id) }
                            } label: {
                                HStack(alignment: .firstTextBaseline) {
                                    Image(systemName: chosen.contains(entry.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(chosen.contains(entry.id) ? Theme.accent : Theme.muted)
                                    Self.row(entry)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(chosen.contains(entry.id) ? .isSelected : [])
                        }
                    }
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
                if !draft.alreadyThere.isEmpty {
                    Section("Takvimde zaten var") { ForEach(draft.alreadyThere) { Self.row($0) } }
                }
            }
            .navigationTitle("Çizelge taslağı")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Takvime ekle (\(chosen.intersection(draft.addable.map(\.id)).count))") { add(draft) }
                        .disabled(chosen.intersection(draft.addable.map(\.id)).isEmpty)
                }
            }
            .onAppear {
                guard !started else { return }
                started = true
                chosen = Set(draft.addable.map(\.id))
            }
        }
    }

    private func add(_ draft: ScheduleImport.Draft) {
        let events = ScheduleImport.events(draft, chosen: chosen)
        guard !events.isEmpty else { return }
        if model.addSchedule(events) { dismiss() } else { problem = model.message ?? "Eklenemedi. Hiçbir şey değişmedi." }
    }

    private static func summary(_ draft: ScheduleImport.Draft) -> String {
        var parts = ["\(draft.entries.count) satır okundu"]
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
        return "\(day) · \(start)–\(end)" + (row.code.map { " · " + $0 } ?? "")
    }
}

#if canImport(PDFKit) && canImport(UIKit)



enum SchedulePDF {
    static let pageLimit = 60

    struct Read {
        let pages: [String]
        let document: PDFDocument
        var hasText: Bool { pages.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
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
#endif
