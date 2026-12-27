import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif





struct ScreenKeyboardButton: View {
    @Binding var text: String
    var title = "Yaz"
    var multiline = true
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            Image(systemName: "keyboard")
                .imageScale(.large)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Ekran klavyesi")
        .sheet(isPresented: $open) {
            ScreenKeyboardSheet(title: title, initial: text, multiline: multiline) { text = $0 }
        }
    }
}

struct ScreenKeyboardSheet: View {
    let title: String
    let multiline: Bool
    let done: (String) -> Void
    @State private var keyboard: ScreenKeyboard
    @Environment(\.dismiss) private var dismiss

    init(title: String, initial: String, multiline: Bool, done: @escaping (String) -> Void) {
        self.title = title
        self.multiline = multiline
        self.done = done
        _keyboard = State(initialValue: ScreenKeyboard(text: multiline ? initial : initial.replacingOccurrences(of: "\n", with: " "),
                                                       allowsNewline: multiline))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                ScrollView {
                    Text(keyboard.text.isEmpty ? "Yazmaya başla…" : keyboard.text)
                        .foregroundStyle(keyboard.text.isEmpty ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal)
                keys
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Tamam") { done(keyboard.text); dismiss() }.bold() }
            }
        }
    }

    @ViewBuilder private var keys: some View {
        VStack(spacing: 6) {
            if keyboard.layer == .letters {
                row(ScreenKeyboard.letterRows[0])
                row(ScreenKeyboard.letterRows[1])
                HStack(spacing: 6) {
                    special(keyboard.shifted ? "arrow.up.circle.fill" : "arrow.up", label: "Büyük harf") { keyboard.toggleShift() }
                    ForEach(ScreenKeyboard.letterRows[2], id: \.self) { key in letter(key) }
                    special("delete.left", label: "Sil") { keyboard.backspace() }
                }
            } else {
                row(ScreenKeyboard.symbolRows[0])
                row(ScreenKeyboard.symbolRows[1])
                HStack(spacing: 6) {
                    ForEach(ScreenKeyboard.symbolRows[2], id: \.self) { key in letter(key) }
                    special("delete.left", label: "Sil") { keyboard.backspace() }
                }
            }
            HStack(spacing: 6) {
                Button(keyboard.layer == .letters ? "123" : "abc") { keyboard.toggleLayer() }
                    .buttonStyle(.bordered).frame(minHeight: 54).font(.title3)
                Button("boşluk") { keyboard.space() }
                    .buttonStyle(.bordered).frame(maxWidth: .infinity, minHeight: 54).font(.title3)
                if multiline {
                    special("return", label: "Satır sonu") { keyboard.newline() }
                }
                Button("Temizle", role: .destructive) { keyboard.clear() }
                    .buttonStyle(.bordered).frame(minHeight: 54)
            }
        }
    }

    private func row(_ keys: [String]) -> some View {
        HStack(spacing: 6) { ForEach(keys, id: \.self) { letter($0) } }
    }

    private func letter(_ key: String) -> some View {
        Button { keyboard.type(key) } label: {
            Text(keyboard.shown(key)).font(.title2).frame(maxWidth: .infinity, minHeight: 54)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(keyboard.shown(key))
    }

    private func special(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3).frame(minWidth: 44, maxWidth: .infinity, minHeight: 54)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(label)
    }
}
