import SwiftUI
import SharedKernel


struct SwipeAction {
    let title: String
    let systemImage: String
    let tint: Color
    let run: () -> Void
}





struct SwipeRow<Content: View>: View {
    let actions: [SwipeAction]

    var tap: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content
    @State private var offset: CGFloat = 0
    @State private var base: CGFloat = 0
    @ScaledMetric(relativeTo: .caption) private var buttonWidth: CGFloat = 80

    private var reveal: CGFloat { buttonWidth * CGFloat(actions.count) }

    var body: some View {




        content()
            .contentShape(Rectangle())
            .onTapGesture { if base == 0 { tap?() } }
            .overlay {
                if base != 0 {
                    Color.clear.contentShape(Rectangle()).onTapGesture { close() }
                }
            }
            .padding(.trailing, -offset)
            .background(alignment: .trailing) {
                HStack(spacing: 6) {
                    ForEach(actions.indices, id: \.self) { i in
                        let a = actions[i]
                        Button {
                            close()
                            a.run()
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: a.systemImage).font(.headline)
                                Text(a.title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .foregroundStyle(Theme.onAccent)
                            .frame(width: buttonWidth - 6)
                            .frame(maxHeight: .infinity)
                            .background(a.tint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .opacity(offset < -4 ? 1 : 0)
                .accessibilityHidden(true)
            }
            .clipped()
            .simultaneousGesture(drag, including: actions.isEmpty ? .none : .all)
            .accessibilityActions {
                ForEach(actions.indices, id: \.self) { i in
                    Button(actions[i].title) { actions[i].run() }
                }
            }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 18, coordinateSpace: .local)
            .onChanged { v in

                guard abs(v.translation.width) > abs(v.translation.height) * 1.3 else { return }
                offset = min(0, max(-reveal - 24, base + v.translation.width))
            }
            .onEnded { v in
                let end = base + v.predictedEndTranslation.width
                let open = abs(v.translation.width) > abs(v.translation.height) && (end < -reveal / 2)
                withAnimation(Theme.spring) {
                    offset = open ? -reveal : 0
                    base = offset
                }
            }
    }

    private func close() {
        withAnimation(Theme.spring) {
            offset = 0
            base = 0
        }
    }
}



struct TimelineLine<Card: View>: View {
    let time: String
    let rail: Color
    @ViewBuilder let card: () -> Card

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(time)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(Theme.muted)
                .frame(width: 44, alignment: .leading)
                .padding(.top, 11)
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(rail)
                .frame(width: 5)
                .accessibilityHidden(true)
            card()
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}


struct TimelineCard<Extra: View>: View {
    let title: String
    let subtitle: String
    var tag: String? = nil
    var background: Color = Theme.surface
    var titleColor: Color = Theme.text
    var subtitleColor: Color = Theme.muted
    var bold = false
    var struck = false
    var locked = false
    @ViewBuilder var extra: () -> Extra

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(.subheadline.weight(bold ? .bold : .semibold))
                    .foregroundStyle(titleColor)
                    .strikethrough(struck, color: Theme.muted)
                    .lineLimit(2)
                Spacer(minLength: 4)
                if locked {
                    Image(systemName: "lock.fill").font(.caption2).foregroundStyle(Theme.muted)
                        .accessibilityLabel("Bu saate kilitli")
                }
                if let tag {
                    Text(tag).font(.caption2.weight(.bold)).tracking(0.6).foregroundStyle(Theme.currentAccent)
                }
            }
            Text(subtitle)
                .font(.caption.monospacedDigit())
                .foregroundStyle(subtitleColor)
            extra()
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

extension TimelineCard where Extra == EmptyView {
    init(title: String, subtitle: String, tag: String? = nil, background: Color = Theme.surface,
         titleColor: Color = Theme.text, subtitleColor: Color = Theme.muted, bold: Bool = false,
         struck: Bool = false, locked: Bool = false) {
        self.init(title: title, subtitle: subtitle, tag: tag, background: background, titleColor: titleColor,
                  subtitleColor: subtitleColor, bold: bold, struck: struck, locked: locked, extra: { EmptyView() })
    }
}


struct HeaderChip: View {
    let text: String
    var filled = false

    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(filled ? Theme.onAccent : Theme.currentAccent)
            .background(filled ? Theme.accent : Theme.current, in: Capsule())
    }
}




struct HeaderChipItem: Identifiable {
    let text: String
    var filled = false
    var action: (() -> Void)? = nil
    var id: String { text }
}



struct ScreenHeader<Trailing: View>: View {
    let kicker: String
    let title: String
    var chips: [HeaderChipItem] = []
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    if !kicker.isEmpty {
                        Text(kicker.uppercased(with: Locale(identifier: "tr_TR")))
                            .font(.caption.weight(.semibold)).tracking(0.8)
                            .foregroundStyle(Theme.muted)
                    }
                    Text(title)
                        .font(.largeTitle.bold())
                        .foregroundStyle(Theme.text)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 0)


                HStack(spacing: 4) { trailing(); AppSettingsButton() }
                    .foregroundStyle(Theme.muted)
                    .padding(.bottom, 4)
            }
            if !chips.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(chips) { chip in
                            if let action = chip.action {
                                Button(action: action) { HeaderChip(text: chip.text, filled: chip.filled) }
                                    .buttonStyle(.plain)
                            } else {
                                HeaderChip(text: chip.text, filled: chip.filled)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(kicker: String, title: String, chips: [HeaderChipItem] = []) {
        self.init(kicker: kicker, title: title, chips: chips, trailing: { EmptyView() })
    }
}


struct CapsTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased(with: Locale(identifier: "tr_TR")))
            .font(.footnote.weight(.bold)).tracking(0.6)
            .foregroundStyle(Theme.muted)
            .padding(.top, 4)
            .accessibilityAddTraits(.isHeader)
    }
}


struct RailRow: View {
    let title: String
    let subtitle: String
    var done = false
    var current = false
    var chevron = true

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(done ? Theme.completed : current ? Theme.currentAccent : Theme.rail)
                .frame(width: 5)
                .accessibilityHidden(true)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                    Text(subtitle).font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                if chevron {
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(done ? Theme.completedSurface : current ? Theme.current : Theme.surface,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}


struct RoundStepButton: View {
    let symbol: String
    var filled = false
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .frame(width: 46, height: 46)
                .foregroundStyle(filled ? Theme.onAccent : Theme.currentAccent)
                .background(filled ? Theme.accent : Theme.current, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}


enum DayKicker {
    static func text(_ day: LocalDay?) -> String {
        guard let day, let date = try? day.start(in: .current) else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "EEEE d MMMM"
        return f.string(from: date)
    }
}
