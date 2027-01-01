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

    @State private var selected: ThemePalette.Slot?
    @State private var before: ThemeColor?
    @FocusState private var naming: Bool
    @Environment(\.colorScheme) private var scheme

    private var book: ThemeBook { ThemeStore.shared.book }
    private var palette: ThemePalette { editingDark ? book.dark : book.light }

    var body: some View {
        GeometryReader { geo in

            let layout = ThemeStudioLayout(width: geo.size.width, height: geo.size.height, open: selected != nil)
            if layout.scrolls {


                ScrollView { studio(layout) }.defaultScrollAnchor(.bottom)
            } else {
                VStack(spacing: 0) {
                    studio(layout).fixedSize(horizontal: false, vertical: true)
                    Rectangle().fill(Theme.separator).frame(height: 0.5).accessibilityHidden(true)
                    settings
                }
            }
        }
        .background(Theme.background)
        .navigationTitle("Tema Stüdyosu")
        .onAppear { editingDark = scheme == .dark }
        .onDisappear { flush() }
        .onChange(of: editingDark) { _, _ in before = selected.map { palette[$0] } }

        .onChange(of: naming) { _, now in if now { close() } }
        .confirmationDialog("Bu palet Ayumi varsayılanına dönsün mü?", isPresented: $askReset, titleVisibility: .visible) {
            Button("Varsayılana dön") { apply(editingDark ? .midnight : .ayumi) }
        } message: { Text("Kaydettiğin temalar silinmez.") }
    }



    @ViewBuilder private func studio(_ layout: ThemeStudioLayout) -> some View {
        let stage = VStack(spacing: 8) {
            ThemePreview(palette: palette, selected: selected, select: select)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.separator, lineWidth: 1))
            chips
        }
        Group {
            if layout.sideBySide {
                HStack(alignment: .top, spacing: 16) {
                    stage.frame(maxWidth: .infinity)
                    Group { if let selected { panel(selected, layout) } else { hint } }.frame(width: layout.panelWidth)
                }
            } else {
                VStack(spacing: 10) {
                    stage
                    if let selected { panel(selected, layout) } else { hint }
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    private var hint: some View {
        Text("Rengini değiştirmek istediğin yere dokun; renk tekerleği açılır.")
            .font(.footnote).foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
    }



    private var chips: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ThemePalette.Slot.allCases, id: \.self) { slot in
                        let on = selected == slot
                        Button { select(slot) } label: {
                            HStack(spacing: 6) {
                                Circle().fill(Color(UIColor(rgb: palette[slot].rgb))).frame(width: 14, height: 14)
                                    .overlay(Circle().strokeBorder(Theme.separator, lineWidth: 1))
                                Text(slot.title).font(.subheadline.weight(on ? .semibold : .regular)).foregroundStyle(Theme.text)
                            }
                            .padding(.horizontal, 10).frame(minHeight: 44)
                            .background(Theme.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(on ? Theme.accent : Theme.separator, lineWidth: on ? 2 : 1))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .id(slot)
                        .accessibilityLabel("\(slot.title) rengi")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 1)
            }
            .onChange(of: selected) { _, now in
                if let now { withAnimation(Theme.spring) { proxy.scrollTo(now, anchor: .center) } }
            }
        }
    }

    private func panel(_ slot: ThemePalette.Slot, _ layout: ThemeStudioLayout) -> some View {
        ThemeWheelPanel(title: slot.title, color: palette[slot], canUndo: before != nil && before != palette[slot], size: layout.wheel, hexBelow: layout.hexBelow,
                        set: { color in edit { $0[slot] = color } }, before: before,
                        undo: { if let before { edit { $0[slot] = before } } },
                        done: close)
            .id(slot)
    }

    private func select(_ slot: ThemePalette.Slot) {
        guard selected != slot else { return }
        naming = false
        before = palette[slot]
        withAnimation(Theme.spring) { selected = slot }
    }

    private func close() {
        withAnimation(Theme.spring) { selected = nil }
        before = nil
    }

    private var settings: some View {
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
            } footer: {
                Text("Açık ve koyu görünümün paletleri ayrıdır. Yazılar, okunabilsin diye kendiliğinden koyulaşır ya da açılır.")
            }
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
                HStack {
                    TextField("Tema adı", text: $name).submitLabel(.done).onSubmit(saveNamed).focused($naming)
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


    private func apply(_ p: ThemePalette) {
        edit { $0 = p }
        before = selected.map { palette[$0] }
    }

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






private struct ThemeWheelPanel: View {
    let title: String
    let color: ThemeColor
    let canUndo: Bool
    let size: CGFloat

    let hexBelow: Bool
    let set: (ThemeColor) -> Void

    let before: ThemeColor?
    let undo: () -> Void
    let done: () -> Void

    @State private var pick = ThemeColorPick(ThemeColor(rgb: 0xFFFFFF))
    @State private var finger: CGPoint?
    @FocusState private var typing: Bool


    private static let hues: [Color] = ThemeWheelState.rim().map { Color(UIColor(rgb: $0.rgb)) }

    private var made: ThemeColor { pick.wheel.color }
    private var state: ThemeWheelState { pick.wheel }
    private func c(_ color: ThemeColor) -> Color { Color(UIColor(rgb: color.rgb)) }

    var body: some View {
        VStack(spacing: 10) {
            if hexBelow {

                HStack(spacing: 10) { name; Spacer(minLength: 0) }.frame(minHeight: 32)
                HStack(spacing: 10) { undoButton; Spacer(minLength: 8); doneButton }.tint(Theme.accent)
            } else {
                HStack(spacing: 10) { name; Spacer(minLength: 8); undoButton; doneButton }
                    .tint(Theme.accent)
                    .frame(minHeight: 44)
            }
            wheel
            if hexBelow {
                shade
                HStack { Spacer(minLength: 0); hexField }
            } else {
                HStack(spacing: 12) { shade; hexField }.frame(minHeight: 44)
            }
        }
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.separator, lineWidth: 1))
        .onAppear { pick.take(color) }
        .onChange(of: color) { _, new in pick.show(new) }
        .onChange(of: typing) { _, now in if !now { commit() } }
    }

    @ViewBuilder private var name: some View {
        Circle().fill(c(color)).frame(width: 22, height: 22)
            .overlay(Circle().strokeBorder(Theme.separator, lineWidth: 1))
            .accessibilityHidden(true)
        Text(title).font(.headline).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.8)
    }

    private var undoButton: some View {
        Button("Geri al") { if let before { pick.take(before) }; undo() }.disabled(!canUndo)
            .lineLimit(1).fixedSize()
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            .accessibilityHint("\(title) dokunmadan önceki rengine döner")
    }


    private var doneButton: some View {
        Button("Bitti") { commit(); done() }.fontWeight(.semibold)
            .lineLimit(1).fixedSize()
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }

    private var hexField: some View {
        TextField("#RRGGBB", text: $pick.draft.text)
            .font(.footnote.monospaced())
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .multilineTextAlignment(.trailing)
            .frame(width: 80).frame(minHeight: 44)
            .foregroundStyle(typing && pick.draft.bad ? Theme.warning : Theme.muted)
            .focused($typing)
            .submitLabel(.done)
            .onSubmit(commit)
            .accessibilityLabel("\(title) HEX")
    }

    private var wheel: some View {
        let radius = size / 2
        let mark = CGPoint(x: radius + state.mark.x * radius, y: radius + state.mark.y * radius)
        return ZStack {
            Circle().fill(AngularGradient(colors: Self.hues, center: .center))
            Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: radius))


            Circle().fill(Color.black.opacity(state.veil))
            Circle().strokeBorder(Theme.separator, lineWidth: 1)
        }
        .frame(width: size, height: size)
        .overlay {
            Circle().fill(c(made)).frame(width: 24, height: 24)
                .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                .position(mark)
                .allowsHitTesting(false)
        }
        .overlay {
            if let finger {
                Circle().fill(c(made)).frame(width: 72, height: 72)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 4))
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                    .position(x: finger.x, y: finger.y - 70)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard radius > 0 else { return }


                if let now = pick.touch(dx: value.location.x - radius, dy: value.location.y - radius, radius: radius, current: color) { set(now) }

                finger = CGPoint(x: radius + state.mark.x * radius, y: radius + state.mark.y * radius)
            }
            .onEnded { _ in finger = nil })
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel("\(title) için renk tekerleği")
        .accessibilityHint("Parmağını gezdir. Tam bir renk için HEX alanını kullan.")
    }


    private var shade: some View {
        GeometryReader { geo in
            let knob: CGFloat = 28, run = geo.size.width - knob
            ZStack(alignment: .leading) {
                Capsule().fill(LinearGradient(colors: [.black, c(ThemeColor(hue: state.hue, saturation: state.saturation, brightness: 1))],
                                              startPoint: .leading, endPoint: .trailing))
                    .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: 1))
                    .frame(height: knob)
                Circle().fill(c(made)).frame(width: knob, height: knob)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    .offset(x: max(run, 0) * state.brightness)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                guard run > 0 else { return }
                if let now = pick.shade((value.location.x - knob / 2) / run, current: color) { set(now) }
            })
        }
        .frame(height: 44)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { state.brightness }, set: { if let now = pick.shade($0, current: color) { set(now) } }), in: 0...1) { Text("\(title) açıklığı") }
        }
    }


    private func commit() {
        if let good = pick.commit() { set(good) }
    }
}




private struct ThemePreview: View {
    let palette: ThemePalette
    let selected: ThemePalette.Slot?
    let select: (ThemePalette.Slot) -> Void

    private func c(_ color: ThemeColor) -> Color { Color(UIColor(rgb: color.rgb)) }

    var body: some View {
        let s = Theme.shades(palette)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Bugün").font(.title3.weight(.bold)).foregroundStyle(c(s.text))
                Spacer()
                Text("Örnek ekran").font(.caption).foregroundStyle(c(s.muted))
            }
            HStack {
                Text("00:42:10").font(.title2.weight(.semibold).monospacedDigit())
                Spacer()
                Image(systemName: "pause.fill")
            }
            .foregroundStyle(c(s.onActive)).padding(.horizontal, 14).padding(.vertical, 10)
            .background(c(palette.active), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .part(.active, self, s, radius: 16, outset: 3)
            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    ring(.tus, 0.6, s); ring(.drums, 1.0, s); ring(.sport, 0.4, s); ring(.food, 0.7, s); ring(.sleep, 0.8, s)
                }
                HStack(spacing: 10) {
                    Capsule().fill(c(palette.tus)).frame(width: 5, height: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Dahiliye").font(.subheadline.weight(.medium)).foregroundStyle(c(s.text))
                        Text("40 sayfa · 18:00").font(.caption).foregroundStyle(c(s.muted))
                    }
                    Spacer(minLength: 8)
                    Text("Başla").font(.subheadline.weight(.semibold)).foregroundStyle(c(s.onAccent))
                        .padding(.horizontal, 14).frame(minHeight: 32)
                        .background(c(s.accent), in: Capsule())
                        .part(.accent, self, s, radius: 16, outset: 3)
                }
            }
            .padding(10)
            .background(c(palette.card), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .part(.card, self, s, radius: 16, outset: 3)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(c(palette.background))
        .part(.background, self, s, radius: 18, outset: -4)
        .accessibilityHidden(true)
    }

    private func ring(_ slot: ThemePalette.Slot, _ share: Double, _ s: Theme.Shades) -> some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(c(palette[slot]).opacity(0.18), lineWidth: 6)
                Circle().trim(from: 0, to: share).stroke(c(palette[slot]), style: .init(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 36, height: 36).padding(3)
            Text(slot.title).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(c(palette[slot].readable(on: palette.card)))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .part(slot, self, s, radius: 10, outset: 0)
    }




    fileprivate func mark(_ slot: ThemePalette.Slot, _ s: Theme.Shades, radius: CGFloat, outset: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius + max(outset, 0), style: .continuous)
            .strokeBorder(c(s.text), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            .padding(-outset)
            .opacity(selected == slot ? 1 : 0)
            .allowsHitTesting(false)
    }
}

private extension View {
    func part(_ slot: ThemePalette.Slot, _ preview: ThemePreview, _ s: Theme.Shades, radius: CGFloat, outset: CGFloat) -> some View {
        overlay(preview.mark(slot, s, radius: radius, outset: outset))
            .contentShape(Rectangle())
            .onTapGesture { preview.select(slot) }
    }
}
