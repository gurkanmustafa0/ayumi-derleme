import SwiftUI
import UIKit
#if canImport(SharedKernel)
import SharedKernel
#endif




struct ThemeStudioView: View {

    let save: (ThemeBook) -> String?

    @State private var editingDark = false
    @State private var name = ""
    @State private var problem: String?
    @State private var pendingSave: Task<Void, Never>?
    @State private var askReset = false
    @Environment(\.colorScheme) private var scheme

    private var book: ThemeBook { ThemeStore.shared.book }
    private var palette: ThemePalette { editingDark ? book.dark : book.light }

    var body: some View {
        List { Group {
            Section {
                Picker("Görünüm", selection: Binding(get: { book.mode }, set: { mode in change { $0.mode = mode } })) {
                    Text("Sistem").tag(ThemeBook.Mode.system)
                    Text("Açık").tag(ThemeBook.Mode.light)
                    Text("Koyu").tag(ThemeBook.Mode.dark)
                }
                .pickerStyle(.segmented)
                Picker("Düzenlenen palet", selection: $editingDark) {
                    Text("Açık palet").tag(false)
                    Text("Koyu palet").tag(true)
                }
                .pickerStyle(.segmented)
            } footer: { Text("Açık ve koyu görünümün paletleri ayrıdır.") }
            Section("Önizleme") { ThemePreview(palette: palette).listRowInsets(EdgeInsets()) }
            Section("Hazır temalar") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(ThemePalette.presets, id: \.name) { preset in
                            swatch(preset.name, preset.palette) { apply(preset.palette) }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            if !book.shownSaved.isEmpty {
                Section("Temalarım") {
                    ForEach(book.shownSaved) { saved in
                        Button { apply(saved.palette) } label: {
                            HStack { Text(saved.name).foregroundStyle(Theme.text); Spacer(); dots(saved.palette) }
                                .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button("Sil", role: .destructive) { change { $0.remove(saved.id, at: Date().timeIntervalSinceReferenceDate) } }
                        }
                        .accessibilityHint("Temayı uygula")
                    }
                }
            }
            Section {
                ForEach(ThemePalette.Slot.allCases, id: \.self) { slot in
                    ThemeColorRow(title: slot.title, color: palette[slot]) { color in edit { $0[slot] = color } }
                }
            } header: { Text("Renkler") } footer: {
                Text("Yazılar, okunabilsin diye kendiliğinden koyulaşır ya da açılır.")
            }
            Section {
                HStack {
                    TextField("Tema adı", text: $name).submitLabel(.done).onSubmit(saveNamed)
                    Button("Kaydet", action: saveNamed)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Button("Varsayılana dön") { askReset = true }
            } header: { Text("Bu paleti sakla") } footer: {
                if let problem { Text(problem).foregroundStyle(Theme.warning) }
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Tema Stüdyosu")
        .onAppear { editingDark = scheme == .dark }
        .onDisappear { flush() }
        .confirmationDialog("Bu palet Ayumi varsayılanına dönsün mü?", isPresented: $askReset, titleVisibility: .visible) {
            Button("Varsayılana dön") { apply(editingDark ? .midnight : .ayumi) }
        } message: { Text("Kaydettiğin temalar silinmez.") }
    }

    private func dots(_ p: ThemePalette) -> some View {
        HStack(spacing: 4) {
            ForEach([ThemePalette.Slot.active, .tus, .drums, .sport, .food], id: \.self) { slot in
                Circle().fill(Color(UIColor(rgb: p[slot].rgb))).frame(width: 14, height: 14)
            }
        }
        .accessibilityHidden(true)
    }

    private func swatch(_ title: String, _ p: ThemePalette, action: @escaping () -> Void) -> some View {
        let on = palette == p
        return Button(action: action) {
            VStack(spacing: 8) {
                dots(p)
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Color(UIColor(rgb: p.background.text.rgb)))
            }
            .padding(12)
            .background(Color(UIColor(rgb: p.background.rgb)), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(on ? Theme.accent : Theme.separator, lineWidth: on ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func apply(_ p: ThemePalette) { edit { $0 = p } }

    private func edit(_ body: (inout ThemePalette) -> Void) {
        change { if editingDark { body(&$0.dark) } else { body(&$0.light) } }
    }



    private func change(_ body: (inout ThemeBook) -> Void) {
        var next = book
        body(&next)
        guard next != book else { return }
        next.changedAt = Date().timeIntervalSinceReferenceDate
        ThemeStore.shared.show(next)
        pendingSave?.cancel()
        pendingSave = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            pendingSave = nil
            problem = save(ThemeStore.shared.book)
        }
    }

    private func flush() {
        guard let waiting = pendingSave else { return }
        waiting.cancel()
        pendingSave = nil
        _ = save(ThemeStore.shared.book)
    }

    private func saveNamed() {
        var next = book
        do {
            try next.save(palette, as: name, id: UUID(), at: Date().timeIntervalSinceReferenceDate)
        } catch ThemeBook.Problem.tooMany {
            problem = "En fazla \(ThemeBook.savedLimit) tema saklanır; önce birini sil."; return
        } catch {
            problem = "Tema adı 1–\(ThemeBook.nameLimit) harf olmalı."; return
        }
        ThemeStore.shared.show(next)
        problem = save(next)
        if problem == nil { name = "" }
    }
}



private struct ThemeColorRow: View {
    let title: String
    let color: ThemeColor
    let set: (ThemeColor) -> Void
    @State private var text = ""
    @FocusState private var typing: Bool

    private var bad: Bool { typing && !text.isEmpty && ThemeColor(hex: text) == nil }

    var body: some View {
        HStack(spacing: 12) {
            Text(title).foregroundStyle(Theme.text)
            Spacer(minLength: 8)
            TextField("#RRGGBB", text: $text)
                .font(.body.monospaced())
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .multilineTextAlignment(.trailing)
                .frame(width: 104)
                .foregroundStyle(bad ? Theme.warning : Theme.muted)
                .focused($typing)
                .submitLabel(.done)
                .onSubmit(commit)
                .accessibilityLabel("\(title) HEX")
            ColorPicker(title, selection: Binding(get: { Color(UIColor(rgb: color.rgb)) }, set: { pick($0) }), supportsOpacity: false)
                .labelsHidden()
        }
        .frame(minHeight: 44)
        .onAppear { text = color.hex }
        .onChange(of: color) { _, new in if !typing { text = new.hex } }
        .onChange(of: typing) { _, now in if !now { commit() } }
    }

    private func commit() {
        if let good = ThemeColor(hex: text) { set(good); text = good.hex } else { text = color.hex }
    }

    private func pick(_ c: Color) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a) else { return }
        func part(_ x: CGFloat) -> UInt32 { UInt32((min(max(x, 0), 1) * 255).rounded()) }
        set(ThemeColor(rgb: part(r) << 16 | part(g) << 8 | part(b)))
    }
}


private struct ThemePreview: View {
    let palette: ThemePalette

    private func c(_ color: ThemeColor) -> Color { Color(UIColor(rgb: color.rgb)) }

    var body: some View {
        let s = Theme.shades(palette)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("00:42:10").font(.title2.weight(.semibold).monospacedDigit())
                Spacer()
                Image(systemName: "pause.fill")
            }
            .foregroundStyle(c(s.onActive)).padding(14)
            .background(c(palette.active), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            HStack(spacing: 10) {
                ForEach([(ThemePalette.Slot.tus, 0.6), (.drums, 1.0), (.sport, 0.4), (.food, 0.7), (.sleep, 0.8)], id: \.0) { slot, share in
                    ZStack {
                        Circle().stroke(c(palette[slot]).opacity(0.18), lineWidth: 6)
                        Circle().trim(from: 0, to: share).stroke(c(palette[slot]), style: .init(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(height: 38)
                }
            }
            .padding(12)
            .background(c(palette.card), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text("Kart yazısı").foregroundStyle(c(s.text)) + Text("  ikincil yazı").foregroundStyle(c(s.muted))
                + Text("  vurgu").foregroundStyle(c(s.accent))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(c(palette.background))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Seçilen paletin önizlemesi")
    }
}
