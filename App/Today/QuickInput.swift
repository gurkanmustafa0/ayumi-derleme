import SwiftUI







struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { y += line + spacing; x = 0; line = 0 }
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { y += line + spacing; x = bounds.minX; line = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            line = max(line, size.height)
        }
    }
}

struct QuickOption: Hashable {
    let title: String
    var systemImage: String? = nil


    var tint: Color? = nil
    var ink: Color? = nil
}


struct ChoiceChips: View {
    let options: [QuickOption]
    let selected: String?
    let onPick: (String) -> Void

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(options, id: \.self) { option in
                let isOn = option.title == selected
                Button { onPick(option.title) } label: {
                    HStack(spacing: 6) {
                        if let icon = option.systemImage { Image(systemName: icon).foregroundStyle(isOn ? option.ink ?? Theme.onAccent : option.tint ?? Color.primary) }
                        Text(option.title).lineLimit(1)
                    }
                    .font(.callout.weight(isOn ? .semibold : .regular))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(minHeight: 44)
                    .background(isOn ? option.tint ?? Theme.accent : Color(.tertiarySystemFill), in: Capsule())
                    .foregroundStyle(isOn ? option.ink ?? Theme.onAccent : Color.primary)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}


struct AmountStepper: View {
    let title: String
    let unit: String
    @Binding var value: Double?
    var steps: [Double] = [5]
    var range: ClosedRange<Double> = 0...10_000

    var start: Double = 0
    var allowsUnknown = true
    var fractionDigits = 0



    var isValid: Binding<Bool>? = nil



    var typedOnly = false


    @State private var text = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if typedOnly {
                HStack(spacing: 12) {
                    Text(title)
                    Spacer(minLength: 8)
                    box.frame(width: 110)
                    Text(unit).font(.subheadline).foregroundStyle(Theme.muted).frame(minWidth: 34, alignment: .leading)
                }
            } else {
                HStack {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(unit).font(.subheadline).foregroundStyle(Theme.muted)
                    Spacer()
                    if allowsUnknown, value != nil {
                        Button("Bilinmiyor") { value = nil }.font(.subheadline).buttonStyle(.borderless)
                    }
                }
                HStack(spacing: 8) {
                    ForEach(steps.reversed(), id: \.self) { step in stepButton(-step) }
                    box.frame(minWidth: 72, maxWidth: .infinity)
                    ForEach(steps, id: \.self) { step in stepButton(step) }
                }
            }
            if let note = invalidNote {
                Label(note, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(Theme.warning)
            }
        }
        .accessibilityElement(children: .contain)
        .onAppear {
            let first: String = shown(value)
            text = first
            isValid?.wrappedValue = textIsValid(first)
        }
        .onChange(of: value) { _, new in
            if !typing { text = shown(new) }
        }
        .onChange(of: text) { _, new in
            isValid?.wrappedValue = textIsValid(new)
            guard typing else { return }
            let parsed = Self.parse(new, fractionDigits: fractionDigits, range: range)
            if parsed != nil || (allowsUnknown && new.trimmingCharacters(in: .whitespaces).isEmpty) { value = parsed }
        }
        .onChange(of: typing) { _, now in


            if !now, textIsValid(text) { text = shown(value) }
        }
    }



    private var box: some View {
        TextField("Yaz", text: $text)
            .keyboardType(fractionDigits > 0 ? .decimalPad : .numberPad)
            .multilineTextAlignment(.center)
            .focused($typing)
            .font(.title3.weight(.semibold)).monospacedDigit()
            .textFieldStyle(.plain)
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(typing ? Theme.accent : Color.clear, lineWidth: 2))
            .accessibilityLabel(title + ", " + unit)
    }

    private func shown(_ v: Double?) -> String {
        v.map { Self.format($0, fractionDigits) } ?? ""
    }







    static func parse(_ raw: String, fractionDigits: Int, range: ClosedRange<Double>) -> Double? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        let grouped = "[0-9]{1,3}(\\.[0-9]{3})+"
        let whole = "(" + grouped + "|[0-9]+)"
        let digits = max(fractionDigits, 0)
        var normalized: String? = nil
        if s.range(of: "^" + whole + "$", options: .regularExpression) != nil {
            normalized = s.replacingOccurrences(of: ".", with: "")
        } else if digits > 0,
                  s.range(of: "^" + whole + ",[0-9]{1," + String(digits) + "}$", options: .regularExpression) != nil {
            normalized = s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        } else if digits > 0,
                  s.range(of: "^[0-9]+\\.[0-9]{1," + String(digits) + "}$", options: .regularExpression) != nil {
            normalized = s
        }
        guard let n = normalized, let v = Double(n), v.isFinite, range.contains(v) else { return nil }
        return v
    }



    private func textIsValid(_ raw: String) -> Bool {
        let t = raw.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return allowsUnknown }
        return Self.parse(t, fractionDigits: fractionDigits, range: range) != nil
    }

    private var invalidNote: String? {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return allowsUnknown ? nil : "Boş bırakılamaz; kaydedilecek: " + shown(value) }
        guard Self.parse(t, fractionDigits: fractionDigits, range: range) == nil else { return nil }
        let kept: String = value.map { Self.format($0, fractionDigits) } ?? "bilinmiyor"
        let limits: String = Self.format(range.lowerBound, fractionDigits) + "–" + Self.format(range.upperBound, fractionDigits)
        return "Geçerli bir sayı değil (" + limits + "). Kaydedilecek değer: " + kept
    }

    private func stepButton(_ delta: Double) -> some View {
        Button {


            let base: Double = value ?? (delta > 0 ? start - delta : start)
            let next: Double = min(max(base + delta, range.lowerBound), range.upperBound)
            value = next
            text = shown(next)
        } label: {
            Text((delta > 0 ? "+" : "−") + Self.format(abs(delta), fractionDigits))
                .font(.callout.weight(.semibold)).monospacedDigit()
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 5)
                .frame(minWidth: 44, minHeight: 44)

                .background(Color.secondary.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.borderless).foregroundStyle(Theme.text)
        .accessibilityLabel("\(title) \(delta > 0 ? "artır" : "azalt") \(Self.format(abs(delta), fractionDigits))")
    }

    static func format(_ v: Double, _ digits: Int) -> String {
        v.formatted(.number.precision(.fractionLength(0...max(digits, 0))).locale(Locale(identifier: "tr_TR")))
    }
}


struct DecimalWheel: View {
    @Binding var value: Double
    let wholeRange: ClosedRange<Int>
    let unit: String

    private var whole: Binding<Int> {
        Binding(get: { min(max(Int(value.rounded(.down)), wholeRange.lowerBound), wholeRange.upperBound) },
                set: { value = Double($0) + Double(tenth.wrappedValue) / 10 })
    }

    private var tenth: Binding<Int> {
        Binding(get: { Int(((value - value.rounded(.down)) * 10).rounded()) % 10 },
                set: { value = Double(whole.wrappedValue) + Double($0) / 10 })
    }

    var body: some View {
        HStack(spacing: 0) {
            Picker("Tam", selection: whole) {
                ForEach(Array(wholeRange), id: \.self) { Text("\($0)").tag($0) }
            }
            .pickerStyle(.wheel)
            .frame(maxWidth: 120)
            .clipped()
            Text(",").font(.title2)
            Picker("Ondalık", selection: tenth) {
                ForEach(0..<10, id: \.self) { Text("\($0)").tag($0) }
            }
            .pickerStyle(.wheel)
            .frame(maxWidth: 70)
            .clipped()
            Text(unit).font(.title3).foregroundStyle(Theme.muted).padding(.leading, 8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 150)
    }
}


struct OptionalTextEntry: View {
    let title: String
    let prompt: String
    @Binding var text: String
    @State private var open = false
    @FocusState private var focused: Bool

    var body: some View {
        if open || !text.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.subheadline.weight(.semibold))
                TextField(title, text: $text, prompt: Text(prompt))
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit { focused = false }
                    .padding(10)
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(focused ? Theme.accent : Color.secondary.opacity(0.4), lineWidth: focused ? 2 : 1))
            }
        } else {
            Button { open = true; focused = true } label: {
                Label(title, systemImage: "keyboard")
            }
            .buttonStyle(.borderless)
        }
    }
}
