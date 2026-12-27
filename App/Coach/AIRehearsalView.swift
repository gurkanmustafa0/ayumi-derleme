import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif




struct AIRehearsalView: View {
    let coachModel: CoachModel
    let exchange: AIExchange
    let liveGate: AIGate

    var onAllPassed: () -> Void = {}
    @State private var steps: [AIRehearsalStep] = []
    @State private var running = false
    @State private var ranAt: Date?

    var body: some View {
        Form { Group {
            Section {
                Label("SENTETİK ÇEKİRDEK PROVA", systemImage: "testtube.2").font(.headline)
                Text("İnternete hiçbir şey gitmez, ücret oluşmaz. Uydurma anahtar ve uydurma plan kullanılır. Gerçek anahtar, gerçek bütçe defteri ve gerçek yapay zekâ kapısı değişmez.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
                LabeledContent("Model", value: coachModel.title)
                LabeledContent("Paket", value: BuildStamp.commit)
                Button {
                    Task { await run() }
                } label: {
                    Label(steps.isEmpty ? "Denemeyi başlat" : "Yeniden dene", systemImage: "play.fill")
                }
                .disabled(running)
                if running { ProgressView() }
            }

            if !steps.isEmpty {
                Section {
                    ForEach(steps) { step in
                        VStack(alignment: .leading, spacing: 4) {
                            Label(step.title, systemImage: icon(step.outcome))
                                .foregroundStyle(color(step.outcome))
                                .font(.body.weight(.semibold))
                            Text(step.detail).font(.footnote).foregroundStyle(Theme.muted)
                        }
                    }
                } header: {
                    Text(summary)
                } footer: {
                    if let ranAt {
                        Text("Paket \(BuildStamp.commit) · \(ranAt.formatted(date: .abbreviated, time: .standard)). Bu ekranın görüntüsünü Codex'e gönderebilirsin.")
                    }
                }

                Section {
                    ForEach(AIRehearsal.notProven, id: \.self) { Label($0, systemImage: "circle.dashed") }
                } header: {
                    Text("Bu prova bunları kanıtlamaz")
                } footer: {
                    Text("Hepsi geçerse yapay zekânın cihaz testi koşulu tamamlanır. Bu maddeler gerçek kullanımda izlenir.")
                }
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .navigationTitle("Sentetik deneme")
    }

    private var summary: String {
        let passed = steps.filter { $0.outcome == .passed }.count
        let failed = steps.filter { $0.outcome == .failed }.count
        return failed == 0 ? "\(passed)/\(steps.count) adım geçti" : "\(failed) adım BAŞARISIZ"
    }

    private func run() async {
        running = true
        let result: [AIRehearsalStep] = await AIRehearsal.run(model: coachModel, exchange: exchange,
                                                              liveGate: liveGate, store: CoachVault.RehearsalStore())
        steps = result
        ranAt = Date()
        if !result.isEmpty, result.allSatisfy({ $0.outcome == .passed }) { onAllPassed() }
        running = false
    }

    private func icon(_ o: AIRehearsalStep.Outcome) -> String {
        switch o {
        case .passed: return "checkmark.circle.fill"
        case .failed: return "xmark.octagon.fill"
        case .notRun: return "minus.circle"
        }
    }

    private func color(_ o: AIRehearsalStep.Outcome) -> Color {
        switch o {
        case .passed: return Theme.completed
        case .failed: return Theme.warning
        case .notRun: return .secondary
        }
    }
}
