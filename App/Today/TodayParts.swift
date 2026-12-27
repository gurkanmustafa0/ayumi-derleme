import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif



struct DayRing: Identifiable {
    let slot: ThemePalette.Slot
    let title: String
    let value: String

    let share: Double?
    let action: () -> Void
    var id: String { title }
}

struct DayRingsRow: View {
    let rings: [DayRing]
    let day: Double?
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 76
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var width



    private var stacked: Bool { typeSize.isAccessibilitySize && width != .regular }

    var body: some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        VStack(spacing: 14) {
        if let day {
            HStack {
                Text("Günün planı").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                Text(DayShare.text(day)).font(.headline).monospacedDigit().foregroundStyle(Theme.text)
            }
            .accessibilityElement(children: .combine)
        }
        layout {
            ForEach(rings) { ring in
                Button(action: ring.action) { label(ring) }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(ring.title): \(ring.value)")
                    .accessibilityAddTraits(.isButton)
            }
        }
        }
        .themeCard(padding: 16)
    }

    @ViewBuilder private func label(_ ring: DayRing) -> some View {
        if stacked {
            HStack(spacing: 16) {
                circle(ring).frame(width: min(size, 110), height: min(size, 110))
                VStack(alignment: .leading, spacing: 4) { words(ring) }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        } else {
            VStack(spacing: 8) {
                circle(ring).frame(width: size, height: size)
                words(ring).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
    }

    @ViewBuilder private func words(_ ring: DayRing) -> some View {
        Text(ring.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
        Text(ring.value).font(.footnote).monospacedDigit().foregroundStyle(Theme.muted).lineLimit(2).minimumScaleFactor(0.8)
    }

    private func circle(_ ring: DayRing) -> some View {
        ZStack {
            Circle().stroke(Theme.area(ring.slot).opacity(0.16), lineWidth: 9)
            Circle().trim(from: 0, to: min(max(ring.share ?? 0, 0), 1))
                .stroke(Theme.area(ring.slot), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(Theme.spring, value: ring.share)
            if let share = ring.share {
                Text(DayShare.text(min(share, 1))).font(.headline).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 12)
                    .foregroundStyle(Theme.areaText(ring.slot))
            } else {
                Text("–").foregroundStyle(Theme.muted)
            }
        }
    }
}


struct PlanRow<Trailing: View>: View {
    let clock: String?

    let showsClock: Bool
    let title: String
    let detail: String
    let slot: ThemePalette.Slot
    let isDone: Bool
    let isNow: Bool
    let warns: Bool
    let isLocked: Bool
    @ViewBuilder let trailing: () -> Trailing
    @ScaledMetric(relativeTo: .subheadline) private var clockWidth: CGFloat = 46

    var body: some View {
        HStack(spacing: 12) {
            if showsClock {
                Text(clock ?? "–").font(.subheadline.weight(isNow ? .bold : .regular)).monospacedDigit()
                    .foregroundStyle(isNow ? Theme.text : Theme.muted).fixedSize().frame(minWidth: clockWidth, alignment: .leading)
            }
            Capsule().fill(Theme.area(slot).opacity(isDone ? 0.4 : 1)).frame(width: 5).padding(.vertical, 6).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(.body.weight(isNow ? .bold : .medium)).foregroundStyle(isDone ? Theme.muted : Theme.text)
                        .strikethrough(isDone, color: Theme.muted)
                    if isLocked, !isDone { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(Theme.muted).accessibilityLabel("Kilitli") }
                }
                if !detail.isEmpty { Text(detail).font(.subheadline).monospacedDigit().foregroundStyle(warns ? Theme.warning : Theme.muted) }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            HStack(spacing: 0) { trailing() }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, isNow ? 10 : 0)
        .background(isNow ? Theme.current : Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .fixedSize(horizontal: false, vertical: true)
    }
}


struct HomeLayoutSheet: View {
    @Binding var text: String
    @Environment(\.dismiss) private var dismiss

    private func change(_ body: (inout HomeLayout) -> Void) {
        var next = HomeLayout.read(text)
        body(&next)
        text = next.text
    }

    var body: some View {
        let layout = HomeLayout.read(text)
        NavigationStack {
            List { Group {
                Section {
                    ForEach(layout.order, id: \.self) { part in
                        Toggle(part.title, isOn: Binding(get: { !layout.hidden.contains(part) }, set: { on in change { $0.setHidden(part, !on) } }))
                    }
                    .onMove { from, to in change { $0.move(from: from, to: to) } }
                } footer: { Text("Sırayı değiştirmek için tutamaçtan sürükle.") }
                Section {
                    Toggle("Akıllı düzen", isOn: Binding(get: { layout.smart }, set: { on in change { $0.smart = on } }))
                } footer: { Text("Çalışırken kronometreyi ve planı üste alır. Gizlediğin bölümü açmaz, sıranı değiştirmez.") }
                Section { Button("Varsayılana dön") { text = HomeLayout().text } }
            }.listRowBackground(Theme.card) }
            .themedList()
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Ana ekran").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Tamam") { dismiss() } } }
        }
    }
}
