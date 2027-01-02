import SwiftUI
import Observation
#if canImport(StudyDomain)
import StudyDomain
#endif





@MainActor @Observable
final class StudyFocusRunner {
    static let shared = StudyFocusRunner()
    private static let enabledKey = "tus.focusShortcut.enabled", heldKey = "tus.focusShortcut.held"

    var enabled = UserDefaults.standard.bool(forKey: enabledKey) {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.enabledKey) }
    }

    var problem: String?

    private var held = UserDefaults.standard.bool(forKey: heldKey) {
        didSet { UserDefaults.standard.set(held, forKey: Self.heldKey) }
    }
    private init() {}


    private static let scheme: String? = {
        let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
        return types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }.first { $0.hasPrefix("ayumi") }
    }()
    static var isAvailable: Bool { scheme != nil }



    func stopwatchChanged(wasRunning: Bool, isRunning: Bool) {
        guard let step = StudyFocusLink.step(enabled: enabled, held: held, wasRunning: wasRunning, isRunning: isRunning) else { return }
        run(step)
    }



    func cameToFront(isRunning: Bool) {
        if held, !isRunning { run(.off) }
    }

    func run(_ step: StudyFocusLink.Step) {
        guard let scheme = Self.scheme, let url = StudyFocusLink.url(step, scheme: scheme) else { return }
        problem = nil

        held = step == .on
        Task { @MainActor in


            try? await Task.sleep(nanoseconds: 700_000_000)
            guard UIApplication.shared.applicationState == .active else {
                if step == .on { held = false } else { held = true }
                return
            }
            if await !UIApplication.shared.open(url) {
                held = false
                problem = "Kestirmeler uygulaması açılamadı."
            }
        }
    }


    func handle(_ url: URL) -> Bool {
        guard let scheme = Self.scheme, let outcome = StudyFocusLink.outcome(url, scheme: scheme) else { return false }
        if case .done = outcome { return true }
        if outcome.step == .on { held = false }
        problem = StudyFocusLink.text(outcome)
        return true
    }
}


struct StudyFocusSettingsView: View {
    @State private var runner = StudyFocusRunner.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        List { Group {
            Section {
                Toggle("Kronometreyle Odak", isOn: $runner.enabled)
            } footer: {
                Text("Kronometre başlayınca Odak açılır, duraklatınca ya da bitirince kapanır. Kestirmeler uygulaması bir an görünür.")
            }
            Section {
                step(1, "Kestirmeler'de yeni kestirme aç, “odak” diye ara ve Odak ayarlama eylemini ekle.")
                step(2, "Odağını seç, “Aç” kalsın. Kestirmenin adını “Odak aç” yaz.")
                step(3, "Aynısından bir tane daha yap, “Kapat” seç. Adını “Odak kapat” yaz.")
                Button("Yeni kestirme aç", systemImage: "plus") {
                    if let url = URL(string: "shortcuts://create-shortcut") { openURL(url) }
                }
            } header: { Text("Bir kez kur") }
            Section {
                Button("“Odak aç”ı dene") { runner.run(.on) }
                Button("“Odak kapat”ı dene") { runner.run(.off) }
            } header: { Text("Dene") } footer: {
                if let problem = runner.problem { Text(problem).foregroundStyle(Theme.warning) }
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .navigationTitle("Kronometreyle Odak")
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(String(number)).font(.headline).foregroundStyle(Theme.accent).monospacedDigit()
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
