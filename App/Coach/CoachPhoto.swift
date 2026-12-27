import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif

#if canImport(UIKit)



enum CoachPhoto {
    static func prepare(_ data: Data) -> (image: ClaudeRequest.ImageData, thumbnail: UIImage)? {
        guard let picture = UIImage(data: data),
              let size = CoachImage.scaledSize(width: Double(picture.size.width * picture.scale),
                                               height: Double(picture.size.height * picture.scale)) else { return nil }
        let target = CGSize(width: size.width, height: size.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let small = UIGraphicsImageRenderer(size: target, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: target))
            picture.draw(in: CGRect(origin: .zero, size: target))
        }
        guard let jpeg = small.jpegData(compressionQuality: CoachImage.jpegQuality), !jpeg.isEmpty,
              jpeg.count <= CoachImage.maxBytes else { return nil }
        return (ClaudeRequest.ImageData(jpeg: jpeg), small)
    }
}
#endif



struct AppIssuesView: View {
    let store: AppIssueStore
    @State private var copied: UUID?

    var body: some View {
        List { Group {
            if store.items.isEmpty {
                Text("Koç henüz bir öneri yazmadı.").foregroundStyle(Theme.muted)
            }
            ForEach(store.items) { item in
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.text)
                    Text(item.at.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(Theme.muted)
                    HStack {
                        Button(copied == item.id ? "Kopyalandı" : "Kopyala") {
                            #if canImport(UIKit)
                            UIPasteboard.general.string = item.text
                            #endif
                            copied = item.id
                        }
                        .buttonStyle(.bordered)
                        Button("Sil", role: .destructive) { store.remove(item.id) }.buttonStyle(.bordered)
                    }
                    .controlSize(.small)
                }
                .padding(.vertical, 2)
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .navigationTitle("Uygulama önerileri")
        .safeAreaInset(edge: .bottom) {
            Text("Koçun uygulama için fark ettikleri yalnız bu cihazda durur, hiçbir yere gönderilmez. İstediğini kopyalayıp iletebilirsin.")
                .font(.footnote).foregroundStyle(Theme.muted).padding()
        }
    }
}
