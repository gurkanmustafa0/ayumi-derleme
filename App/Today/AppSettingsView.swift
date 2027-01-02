import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif





enum AppSettingsRoute: Hashable {
    case notifications, data, appearance, focus
}



struct AppSettingsAction {
    let isPresented: Bool
    let open: (AppSettingsRoute?) -> Void
}

private struct AppSettingsActionKey: EnvironmentKey {
    static let defaultValue: AppSettingsAction? = nil
}

extension EnvironmentValues {
    var appSettings: AppSettingsAction? {
        get { self[AppSettingsActionKey.self] }
        set { self[AppSettingsActionKey.self] = newValue }
    }
}



private struct WaitingApprovalsKey: EnvironmentKey { static let defaultValue = 0 }
extension EnvironmentValues {
    var waitingApprovals: Int {
        get { self[WaitingApprovalsKey.self] }
        set { self[WaitingApprovalsKey.self] = newValue }
    }
}



struct AppSettingsButton: View {
    var fallback: (() -> Void)?
    @Environment(\.appSettings) private var appSettings
    @Environment(\.waitingApprovals) private var waiting

    var body: some View {
        if appSettings != nil || fallback != nil {
            Button {
                if let appSettings { appSettings.open(nil) } else { fallback?() }
            } label: {
                Image(systemName: "gearshape")
                    .font(.body.weight(.medium))
                    .frame(width: 44, height: 44)
                    .overlay(alignment: .topTrailing) {
                        if waiting > 0 {
                            Text("\(waiting)").font(.caption2.weight(.bold)).foregroundStyle(Theme.onBad)
                                .frame(minWidth: 16, minHeight: 16).background(Theme.bad, in: Capsule()).offset(x: -4, y: 6)
                        }
                    }
                    .contentShape(Rectangle())
            }
            .foregroundStyle(Theme.muted)
            .accessibilityLabel(waiting > 0 ? "Ayarlar, onayını bekleyen \(waiting) iş" : "Ayarlar")
        }
    }
}






struct AppSettingsSheet: View {
    @Environment(\.waitingApprovals) private var waiting
    @Binding var path: [AppSettingsRoute]

    let planSettings: () -> AnyView
    let notifications: () -> AnyView
    let data: () -> AnyView

    var saveTheme: (ThemeBook) -> String? = { _ in nil }

    var coachSettings: (() -> AnyView)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var showPlan = false
    @State private var showCoach = false

    var body: some View {
        NavigationStack(path: $path) {
            List { Group {
                Section("Plan") {
                    Button { showPlan = true } label: {
                        Label("Plan ayarları", systemImage: "slider.horizontal.3")
                    }
                    .foregroundStyle(Theme.text)
                }
                if StudyFocusRunner.isAvailable {
                    Section("TUS") {
                        NavigationLink(value: AppSettingsRoute.focus) {
                            Label("Kronometreyle Odak", systemImage: "moon")
                        }
                    }
                }
                Section("Bildirimler") {
                    NavigationLink(value: AppSettingsRoute.notifications) {
                        Label("Bildirimler", systemImage: "bell.badge")
                    }
                }
                Section {
                    NavigationLink(value: AppSettingsRoute.data) {
                        Label("Veri ve yedek", systemImage: "externaldrive")
                    }
                } header: {
                    Text("Veri ve yedek")
                } footer: {
                    Text("Yedek, geri yükleme, önceki kopyaya dönüş ve varsa Apple Sağlık bağlantısı. Geri yükleme kendi onayını sorar.")
                }
                Section("Görünüm") {
                    NavigationLink(value: AppSettingsRoute.appearance) {
                        Label("Tema Stüdyosu", systemImage: "paintpalette")
                    }
                }
                if coachSettings != nil {
                    Section {
                        Button { showCoach = true } label: {
                            Label("Koç ve yapay zekâ", systemImage: "cpu")
                        }
                        .foregroundStyle(Theme.text)
                        .badge(waiting > 0 ? Text("\(waiting) onay bekliyor") : nil)
                    } header: {
                        Text("Koç")
                    } footer: {
                        Text("API anahtarı, model, bütçe, Claude bağlantısı ve cihaz eşitlemesi. Ücret ve güvenlik kapıları aynen geçerli.")
                    }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Ayarlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } }
            }
            .navigationDestination(for: AppSettingsRoute.self) { route in


                destination(route).navigationBarTitleDisplayMode(.inline)
            }
            .sheet(isPresented: $showPlan) { planSettings() }
            .sheet(isPresented: $showCoach) { coachSettings?() }
        }
    }

    @ViewBuilder
    private func destination(_ route: AppSettingsRoute) -> some View {
        switch route {
        case .notifications: notifications()
        case .data: data()
        case .focus: StudyFocusSettingsView()
        case .appearance:
            ThemeStudioView(save: saveTheme)
        }
    }
}
