import SwiftUI
import Charts
#if canImport(MemoryAI)
import MemoryAI
#endif





struct CoachChartView: View {
    let chart: CoachVisual.Chart

    private struct Mark: Identifiable {
        let id: Int
        let label: String
        let series: String
        let value: Double
    }

    private var marks: [Mark] {
        var out: [Mark] = []
        for (s, series) in chart.series.enumerated() {
            for (i, value) in series.values.enumerated() where i < chart.labels.count {
                if let value { out.append(Mark(id: s * 1000 + i, label: chart.labels[i], series: name(s), value: value)) }
            }
        }
        return out
    }

    private func name(_ index: Int) -> String {
        let own = chart.series[index].name
        return own.isEmpty ? (chart.series.count > 1 ? "Seri \(index + 1)" : (chart.unit ?? "Değer")) : own
    }

    private var colors: [Color] { [Theme.accent, Theme.muted, Theme.middling] }

    private var missing: [String] {

        if chart.source != nil, let actual = chart.series.first, actual.name == "Gerçekleşen" {
            return chart.labels.enumerated().filter { i, _ in i >= actual.values.count || actual.values[i] == nil }.map(\.element)
        }
        return chart.labels.enumerated().filter { i, _ in chart.series.allSatisfy { i >= $0.values.count || $0.values[i] == nil } }.map(\.element)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title = chart.title { Text(title).font(.subheadline.weight(.bold)) }
            ScrollView(.horizontal, showsIndicators: false) {
                Chart(marks) { mark in
                    BarMark(x: .value("Etiket", mark.label), y: .value(chart.unit ?? "Değer", mark.value))
                        .foregroundStyle(by: .value("Seri", mark.series))
                        .position(by: .value("Seri", mark.series))
                        .cornerRadius(4)
                }
                .chartXScale(domain: chart.labels)
                .chartForegroundStyleScale(domain: chart.series.indices.map(name), range: Array(colors.prefix(chart.series.count)))
                .chartLegend(chart.series.count > 1 ? .visible : .hidden)
                .chartYAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine().foregroundStyle(Theme.separator)
                        AxisValueLabel()
                    }
                }
                .frame(width: max(260, CGFloat(chart.labels.count * max(chart.series.count, 1)) * 26), height: 180)
            }
            if let unit = chart.unit { Text("Birim: " + unit).font(.caption).foregroundStyle(Theme.muted) }
            if !missing.isEmpty {
                Text((chart.source == nil ? "Kayıt yok: " : "Doğrulanmış kayıt yok: ") + missing.joined(separator: ", "))
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            Text(chart.source.map { "Kaynak: " + $0 } ?? CoachVisual.ownNumbers).font(.caption).foregroundStyle(Theme.muted)
        }
        .padding(12)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Grafik. " + chart.spoken)
    }
}




struct CoachDiagramView: View {
    let diagram: CoachVisual.Diagram

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title = diagram.title { Text(title).font(.subheadline.weight(.bold)) }
            ForEach(diagram.chains.indices, id: \.self) { c in
                if c > 0 { Divider() }
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(diagram.chains[c].indices, id: \.self) { i in
                        let step = diagram.chains[c][i]
                        if i > 0 {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.down").font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
                                if let via = step.via { Text(via).font(.caption).foregroundStyle(Theme.muted) }
                            }
                            .padding(.leading, 14)
                        }
                        box(step.text)
                    }
                }
            }
            if !diagram.tree.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(diagram.tree.indices, id: \.self) { i in
                        let branch = diagram.tree[i]
                        HStack(spacing: 6) {
                            if branch.depth > 0 { Image(systemName: "arrow.turn.down.right").font(.caption).foregroundStyle(Theme.muted) }
                            box(branch.text, strong: branch.depth == 0)
                        }
                        .padding(.leading, CGFloat(max(branch.depth - 1, 0)) * 20)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Şema. " + diagram.spoken)
    }

    private func box(_ text: String, strong: Bool = true) -> some View {
        Text(CoachView.formatted(text))
            .font(strong ? .subheadline.weight(.semibold) : .subheadline)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 8).padding(.horizontal, 12)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.separator, lineWidth: 1))
    }
}
