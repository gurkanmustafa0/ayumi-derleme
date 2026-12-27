import SwiftUI
import Observation
#if canImport(UIKit)
import UIKit
#endif



@MainActor
@Observable
final class NotificationPermissionState {
    static let shared = NotificationPermissionState()

    var denied = false
}



struct NotificationDeniedCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Bildirim izni iOS Ayarlar'da kapalı", systemImage: "bell.slash")
                .font(.headline)
            Text("Bildirimler burada açık ama iOS izin vermiyor; hiçbir hatırlatma gelmez.")
                .font(.subheadline).foregroundStyle(Theme.muted)
            #if canImport(UIKit)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            } label: {
                Label("Ayarlar'ı aç", systemImage: "gear")
            }
            .buttonStyle(ThemePrimaryButtonStyle())
            #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.card)
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(Theme.warning.opacity(0.3), lineWidth: 1)
        }
    }
}
