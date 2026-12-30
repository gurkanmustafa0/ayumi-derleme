import SwiftUI
#if canImport(MemoryAI)
import MemoryAI
#endif






struct CoachDeviceCheckRow: View {
    let model: CoachScreenModel
    @State private var running = false
    @State private var failed: AIRehearsalStep?

    var body: some View {
        Group {
            if model.rehearsalPassed {
                Label("Cihaz denetimi tamam", systemImage: "checkmark.circle.fill")
            } else if let failed {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Cihaz denetimi geçmedi: " + failed.title, systemImage: "xmark.octagon.fill")
                        .foregroundStyle(Theme.warning)
                    Text(failed.detail).font(.footnote).foregroundStyle(Theme.muted)
                    Button("Yeniden denetle") { Task { await check() } }.disabled(running)
                }
            } else {
                Label("Cihaz denetleniyor…", systemImage: "circle.dashed")
            }
        }
        .task { await check() }
    }

    private func check() async {
        guard !running else { return }
        running = true
        defer { running = false }
        failed = await model.checkDevice(store: CoachVault.RehearsalStore())
    }
}
