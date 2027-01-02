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

    private var hold = StudyFocusLink.Hold(held: UserDefaults.standard.bool(forKey: heldKey)) {
        didSet { UserDefaults.standard.set(hold.held, forKey: Self.heldKey) }
    }
    private init() {}


    private static let scheme: String? = {
        let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
        return types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }.first { $0.hasPrefix("ayumi") }
    }()
    static var isAvailable: Bool { scheme != nil }



    func stopwatchChanged(wasRunning: Bool, isRunning: Bool) {
        if hold.stopwatch(enabled: enabled, wasRunning: wasRunning, isRunning: isRunning) != nil { send() }
    }

    func cameToFront(isRunning: Bool) {
        if hold.cameToFront(isRunning: isRunning) != nil { send() }
    }



    func run(_ step: StudyFocusLink.Step) {
        problem = nil
        Task { @MainActor in await open(step, run: nil) }
    }

    private func send() {
        problem = nil
        sending?.cancel()
        let run = UUID()
        sending = Task { @MainActor in


            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled, let step = hold.leaves(inFront: UIApplication.shared.applicationState == .active, as: run) else { return }
            if await !open(step, run: run) { _ = hold.came(back: .failed(step), of: run, enabled: enabled) }
        }
    }

    @discardableResult
    private func open(_ step: StudyFocusLink.Step, run: UUID?) async -> Bool {
        guard let scheme = Self.scheme, let url = StudyFocusLink.url(step, scheme: scheme, run: run) else { return false }
        if await UIApplication.shared.open(url) { return true }
        problem = "Kestirmeler uygulaması açılamadı."
        return false
    }
    private var sending: Task<Void, Never>?


    func handle(_ url: URL) -> Bool {
        guard let scheme = Self.scheme, let (outcome, run) = StudyFocusLink.outcome(url, scheme: scheme) else { return false }
        if hold.came(back: outcome, of: run, enabled: enabled) != nil { send() }
        if let text = StudyFocusLink.text(outcome) { problem = text }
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
