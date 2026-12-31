import SwiftUI
import UIKit
import StudyDomain
import SharedKernel





struct TUSPromptSheet: View {
    let workspace: PilotStudyWorkspace

    var day: LocalDay? = nil
    @State private var chosen: LocalDay?
    @State private var copied = false
    @Environment(\.dismiss) private var dismiss

    private var readDays: [LocalDay]? {
        guard let records = try? workspace.journal.projection().records else { return nil }
        return Set(records.map(\.day)).sorted(by: >)
    }

    var body: some View {
        NavigationStack {
            List { content(readDays) }
                .navigationTitle("TUS soru promptu")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } } }
                .onChange(of: chosen) { _, _ in copied = false }
        }
    }

    @ViewBuilder private func content(_ days: [LocalDay]?) -> some View {
        if let days, let day = (chosen ?? self.day).flatMap({ days.contains($0) ? $0 : nil }) ?? days.first {
            Section("Çalışma günü") {
                Picker("Gün", selection: Binding(get: { day }, set: { chosen = $0 })) {
                    ForEach(days, id: \.self) { Text($0.description).tag($0) }
                }
            }
            if let brief = try? StudyPromptBrief.read(workspace: workspace, day: day) {
                Section("Prompta girecek çalışmaların") {
                    ForEach(brief.topics) { Text($0.label) }
                    if brief.unlabelledCount > 0 {
                        Text("\(brief.unlabelledCount) kayıtta konu veya sayfa yok; sohbette sana sorulur.")
                            .foregroundStyle(Theme.muted)
                    }
                }
                Section {
                    Button {
                        UIPasteboard.general.string = brief.prompt
                        copied = true
                    } label: { Label(copied ? "Kopyalandı" : "Promptu kopyala", systemImage: copied ? "checkmark" : "doc.on.doc") }
                    ShareLink(item: brief.prompt) { Label("Promptu paylaş", systemImage: "square.and.arrow.up") }
                } footer: {
                    Text("ChatGPT veya Claude sohbetine yapıştır ya da paylaş. Kendiliğinden bir şey gönderilmez. Promptta yalnız seçtiğin günün ders, kitap, konu ve sayfaları vardır; notların ve sürelerin yoktur.")
                }
                Section("Prompt") { Text(brief.prompt).font(.footnote).textSelection(.enabled) }
            } else {
                Text("TUS kayıtları okunamadı; yeniden açıp dene.")
            }
        } else {
            Text(days == nil ? "TUS kayıtları okunamadı; yeniden açıp dene." : "Henüz kaydedilmiş TUS çalışması yok.")
        }
    }
}
