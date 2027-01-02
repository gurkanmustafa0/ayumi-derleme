import Foundation
import SwiftUI
import StudyDomain
import SharedKernel





struct TUSMockExamSection: View {
    let workspace: PilotStudyWorkspace

    private var entries: [MockExams.Entry]? {
        guard let projection = try? workspace.journal.projection() else { return nil }
        let wrongs = (try? workspace.notebook())?.wrongNotes ?? []
        return MockExams.list(records: projection.records, catalog: workspace.journal.catalog, wrongNotes: wrongs)
    }

    var body: some View {
        Section {
            if let entries {
                if entries.isEmpty {
                    Text("Henüz deneme yok. Kaydederken doğru ve yanlış sayısını yazınca çıkan \"Deneme sınavı\"nı aç ya da \"Deneme\" türünde kaynak seç.")
                        .foregroundStyle(Theme.muted)
                }
                ForEach(entries) { entry in
                    NavigationLink {
                        TUSDayWrongsView(workspace: workspace, day: entry.day, title: entry.title)
                    } label: {
                        row(entry)
                    }
                }
            } else {
                Text("Kayıtlar doğrulanamadı.")
            }
        } header: { Text("Denemeler") } footer: {
            Text("Net = doğru − yanlış/4. Bir denemeye dokununca o günün yanlışları açılır.")
        }
    }

    private func row(_ entry: MockExams.Entry) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                Text(TUSBooks.day(entry.day, today: try? LocalDay(planningDayContaining: Date(), in: .current))
                     + " · D \(entry.correct) · Y \(entry.incorrect) · B \(entry.blank)")
                    .font(.caption).foregroundStyle(Theme.muted)
                Text(entry.wrongCount > 0 ? "\(entry.wrongCount) yanlış not" : "Yanlış notu yok")
                    .font(.caption2).foregroundStyle(Theme.muted)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("Net " + MockExams.netText(entry.net)).font(.body.weight(.semibold)).monospacedDigit()
                if let change = entry.change {
                    Text((change > 0 ? "+" : "") + MockExams.netText(change))
                        .font(.caption).monospacedDigit()
                        .foregroundStyle(change > 0 ? Theme.completed : change < 0 ? Theme.warning : Color.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}


struct TUSDayWrongsView: View {
    let workspace: PilotStudyWorkspace
    let day: LocalDay
    let title: String

    private static func reasonName(_ reason: PilotWrongReason) -> String {
        switch reason {
        case .knowledgeGap: return "Bilgi eksiği"
        case .confusion: return "Karıştırma"
        case .attention: return "Dikkat"
        case .time: return "Süre"
        case .other: return "Diğer"
        }
    }

    var body: some View {
        let catalog = workspace.journal.catalog
        let wrongs = ((try? workspace.notebook())?.wrongNotes ?? []).filter { (try? $0.day.value()) == day }
        List { Group {
            if wrongs.isEmpty {
                Text("Bu gün yazılmış yanlış yok. Yanlışları TUS → Yanlışlar bölümünden ekleyebilirsin.")
                    .foregroundStyle(Theme.muted)
            }
            ForEach(wrongs, id: \.id) { w in
                VStack(alignment: .leading, spacing: 4) {
                    Text(TUSWrongs.book(w.sourceID, catalog) + " · " + TUSWrongs.topic(w.topicID, catalog))
                        .font(.subheadline.weight(.semibold))
                    Text(Self.reasonName(w.reason)).font(.caption).foregroundStyle(Theme.muted)
                    if !w.note.isEmpty { Text(w.note) }
                }
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .navigationTitle(title)
    }
}
