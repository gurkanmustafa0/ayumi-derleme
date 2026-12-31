import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif


struct WeeklyReport {
    struct Row: Identifiable {
        var id: String { title }
        let title: String
        let systemImage: String
        let value: String

        let previous: String?

        let better: Bool?

        var note: String? = nil


        var previousWhole: String? = nil

        var partWeek = false


        var previousLine: String? {
            previous.map { (partWeek ? "geçen hafta aynı günlerde " : "geçen hafta ") + $0 }
        }
        var wholeLine: String? { previousWhole.map { "geçen haftanın tamamı: " + $0 } }

        var besideLine: String? {
            let parts = [previousLine, wholeLine].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        }
    }

    let rows: [Row]

    var notes: [String] = []

    var review: (() -> Void)? = nil


    var lines: [String] {
        rows.map { row in
            var line = row.title + ": " + row.value
            if let beside = row.besideLine { line += " (\(beside))" }
            if let note = row.note { line += " · " + note }
            return line
        }
    }


    var shareText: String {
        (["Bu hafta"] + lines.map { "• " + $0 } + notes.map { "– " + $0 }).joined(separator: "\n")
    }
}

struct WeeklyReportCard: View {
    let report: WeeklyReport



    var lean = false
    var hidden: Set<String> = []

    private var rows: [WeeklyReport.Row] { report.rows.filter { !hidden.contains($0.title) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(lean ? "Bu haftanın öteki kayıtları" : "Bu hafta", systemImage: "chart.bar.xaxis").font(.headline)
                Spacer()
                ShareLink(item: report.shareText, subject: Text("Haftalık rapor")) {
                    Label("Paylaş", systemImage: "square.and.arrow.up").labelStyle(.iconOnly)
                }
                .accessibilityLabel("Haftalık raporu paylaş")
            }
            ForEach(rows) { row in
                HStack(spacing: 12) {
                    Image(systemName: row.systemImage).foregroundStyle(.tint).frame(width: 24)
                    Text(row.title)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(row.value).font(.body.weight(.semibold)).monospacedDigit()
                        if !lean, let previous = row.previousLine {
                            HStack(spacing: 4) {
                                if let better = row.better {
                                    Image(systemName: better ? "arrow.up.right" : "arrow.down.right")
                                        .foregroundStyle(better ? Theme.completed : Theme.warning)
                                }
                                Text(previous).foregroundStyle(Theme.muted)
                            }
                            .font(.caption)
                        }
                        if !lean, let whole = row.wholeLine {
                            Text(whole).font(.caption).foregroundStyle(Theme.muted)
                        }
                        if !lean, let note = row.note {
                            Text(note).font(.caption2).foregroundStyle(Theme.muted)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
            ForEach(lean ? [] : report.notes, id: \.self) { note in
                Label(note, systemImage: "info.circle").font(.caption).foregroundStyle(Theme.muted)
            }
            if !lean, let review = report.review {
                Button(action: review) {
                    Label("Haftaya bakalım", systemImage: "bubble.left.and.text.bubble.right")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }
}



struct AllTimeCard: View {
    let totals: AllTimeTotals

    private static func style(_ area: AllTimeTotals.Area) -> (symbol: String, tint: Color) {
        switch area {
        case .tus: return ("books.vertical.fill", Theme.area(.tus))
        case .drums: return ("music.note", Theme.area(.drums))
        case .english: return ("character.bubble.fill", Theme.accent)
        case .sport: return ("figure.strengthtraining.traditional", Theme.completed)
        case .water: return ("drop.fill", Theme.accent)
        }
    }

    private var sinceText: String {
        guard let since = totals.since else { return "" }
        return "\(MyappPilotApp.shortDay(since.description)) tarihinden beri · \(totals.days) gün"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Label("Başladığından beri", systemImage: "trophy.fill").font(.headline)
                Text(sinceText).font(.caption).foregroundStyle(Theme.muted)
                if let warning = totals.warning {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(Theme.warning)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                ForEach(totals.lines, id: \.area) { line in
                    let style = Self.style(line.area)
                    let detail = AllTimeTotals.detail(line)
                    VStack(alignment: .leading, spacing: 4) {
                        Label(AllTimeTotals.title(line.area), systemImage: style.symbol)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(style.tint)
                        Text(AllTimeTotals.value(line))
                            .font(.title3.weight(.heavy))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        if !detail.isEmpty {
                            Text(detail).font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(style.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }
}
