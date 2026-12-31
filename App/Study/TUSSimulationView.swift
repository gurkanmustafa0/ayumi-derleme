import SwiftUI
#if canImport(StudyDomain)
import StudyDomain
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif
#if canImport(SharedKernel)
import SharedKernel
#endif




struct TUSSimulationView: View {

    let facts: StudySimulation.Facts?

    let ward: Int?
    let free: Int?

    let rhythm: (days: Int, of: Int)?

    var confirmed = false
    let examText: String

    var openBook: (UUID) -> Void = { _ in }

    var body: some View {
        List {
            if let facts {
                let reading = StudySimulation.reading(facts, ward: ward, free: free, rhythm: rhythm, confirmed: confirmed)
                Section { answer(reading) } header: { Text("Sınav: " + examText) }.listRowBackground(Theme.card)
                let missing = reading.gaps.filter { $0.book != nil }
                if !missing.isEmpty {
                    Section {
                        ForEach(missing) { g in
                            Button { if let id = g.book { openBook(id) } } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(g.title).foregroundStyle(Theme.text)
                                        Text(g.text).font(.footnote).foregroundStyle(Theme.warning)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                                }
                            }
                            .accessibilityHint("Kitabın sayfasını açar")
                        }
                    } header: { Text("Eksik bilgi") }.listRowBackground(Theme.card)
                }
            } else {
                ContentUnavailableView("Simülasyon için veri yok", systemImage: "chart.line.uptrend.xyaxis",
                                       description: Text("En az bir kitabın sayfa sayısı, kalan videosu ya da soru sayısı gerekiyor; sınav günü de ileride olmalı."))
            }
        }
        .themedList()

        .onAppear { UserDefaults.standard.removeObject(forKey: "tus.simulation") }
    }

    private func icon(_ tone: StudySimulation.Reading.Tone) -> (String, Color) {
        switch tone {
        case .good: return ("checkmark.circle.fill", Theme.completed)
        case .edge: return ("circle.lefthalf.filled", Theme.middling)
        case .late: return ("exclamationmark.triangle.fill", Theme.warning)
        case .unknown: return ("hourglass", Theme.muted)
        }
    }

    private func symbol(_ kind: StudySimulation.Reading.Row.Kind) -> String {
        switch kind {
        case .left: return "books.vertical.fill"
        case .need: return "timer"
        case .finish: return "flag.checkered"
        case .after: return "calendar"
        case .repeats: return "arrow.triangle.2.circlepath"
        case .share: return "chart.pie.fill"
        case .backlog: return "tray.full.fill"
        }
    }


    private func short(_ kind: StudySimulation.Reading.Row.Kind) -> String {
        switch kind {
        case .left: return "kalan iş (kabaca)"
        case .need: return "günde en az"
        case .finish: return "ilk tur biter"
        case .after: return "tekrara kalan"
        case .repeats: return "tekrar turu"
        case .share: return "sınava kadar"
        case .backlog: return "biriken tekrar"
        }
    }

    @ViewBuilder private func answer(_ r: StudySimulation.Reading) -> some View {

        let tiles = r.rows.filter { !($0.kind == .need && r.usual != nil) }
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: icon(r.tone).0).foregroundStyle(icon(r.tone).1).accessibilityHidden(true)
                Text(r.headline).font(.title3.weight(.semibold)).foregroundStyle(Theme.text)
            }
            if let detail = r.detail { Text(detail).font(.footnote).foregroundStyle(Theme.muted) }
            if let from = r.firstFrom, let to = r.firstTo { timeline(from, to, r.firstLabel) }
            if !tiles.isEmpty {

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: min(tiles.count, 3)), spacing: 10) {
                    ForEach(tiles) { row in
                        VStack(spacing: 4) {
                            Image(systemName: symbol(row.kind)).font(.subheadline).foregroundStyle(Theme.accent).accessibilityHidden(true)
                            Text(row.value).font(.headline).foregroundStyle(Theme.text).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                            Text(short(row.kind)).font(.caption2).foregroundStyle(Theme.muted)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12).padding(.horizontal, 6)
                        .background(Theme.background.opacity(0.5), in: RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(row.label)
                        .accessibilityValue(row.value)
                    }
                }
            }
            if let need = r.need, let usual = r.usual, usual > 0 { needBar(need, usual) }
        }
        .padding(.vertical, 4)
    }


    private func needBar(_ need: Int, _ usual: Int) -> some View {
        let over = need > usual, whole = Double(max(need, usual))
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Günde gereken").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                Spacer()
                Text(TodayText.duration(need) + " / " + TodayText.duration(usual)).font(.caption.weight(.semibold)).foregroundStyle(over ? Theme.warning : Theme.text).monospacedDigit()
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.separator.opacity(0.5))
                    Capsule().fill(Theme.accent.opacity(0.3)).frame(width: max(g.size.width * Double(usual) / whole, 6))
                    Capsule().fill(over ? Theme.warning : Theme.accent).frame(width: max(g.size.width * Double(need) / whole, 6))
                }
            }
            .frame(height: 8)
            Text("koyu: gereken · açık: ortalama günün").font(.caption2).foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Günde gereken")
        .accessibilityValue(TodayText.duration(need) + ", ortalama günün " + TodayText.duration(usual))
    }



    private func timeline(_ from: Double, _ to: Double, _ label: String?) -> some View {
        VStack(spacing: 4) {
            if let label { Text(label).font(.caption.weight(.semibold)).foregroundStyle(Theme.accent) }
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.separator.opacity(0.5))
                    Capsule().fill(Theme.accent.opacity(0.35)).frame(width: max(w * to, 6))
                    Capsule().fill(Theme.accent).frame(width: max(w * from, 6))
                }
            }
            .frame(height: 10)
            HStack {
                Text("Bugün")
                Spacer()
                Text("Sınav")
            }
            .font(.caption2).foregroundStyle(Theme.muted)
        }
        .padding(.top, 2)
        .accessibilityHidden(true)
    }
}
