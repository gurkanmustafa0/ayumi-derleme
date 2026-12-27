import SwiftUI
#if canImport(CoachDomain)
import CoachDomain
#endif





struct DayNotesCard: View {
    @Bindable var model: TodayScreenModel
    @State private var open = false
    @State private var obstacle = ""
    @State private var ifThen = ""
    @State private var good = ""
    @State private var hard = ""
    @State private var first = ""
    @State private var saved: String?
    @State private var problem: String?

    private static let limit = CoachPilotState.DayNotes.textLimit

    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            VStack(alignment: .leading, spacing: 14) {
                morning
                Divider()
                evening
                if let problem { Text(problem).font(.caption).foregroundStyle(Theme.warning) }
                if let saved { Text(saved).font(.caption).foregroundStyle(Theme.completed) }
            }
            .padding(.top, 8)
        } label: {
            Label(title, systemImage: "sun.and.horizon").font(.headline)
        }
        .onChange(of: open) { _, isOpen in if isOpen { load() } }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }

    private var title: String {
        let n = model.notesToday
        if n.closed == true { return "Sabah planı / Günü kapat · kapandı" }
        if n.obstacle != nil || n.ifThen != nil { return "Sabah planı / Günü kapat · sabah yazıldı" }
        return "Sabah planı / Günü kapat"
    }

    private var morning: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sabah").font(.subheadline.weight(.semibold))
            if let f = model.firstFromYesterday {
                Label("Dün akşam yarın ilk iş: \(f)", systemImage: "arrow.turn.down.right").font(.caption).foregroundStyle(Theme.muted)
            }
            field("Bugün seni ne engelleyebilir?", text: $obstacle)
            field("Eğer … olursa, … yapacağım", text: $ifThen)
            Button("Sabah planını kaydet") {
                report(model.setMorning(obstacle: obstacle, ifThen: ifThen), "Sabah planı kaydedildi.")
            }
            .buttonStyle(.bordered).controlSize(.small)
        }
    }

    @ViewBuilder
    private var evening: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Akşam").font(.subheadline.weight(.semibold))
            field("Ne iyi gitti?", text: $good, limit: DayClose.answerLimit)
            field("Ne zorladı?", text: $hard, limit: DayClose.answerLimit)
            field("Yarın için tek şey", text: $first)
            HStack {
                Button(model.notesToday.closed == true ? "Güncelle" : "Günü kapat") {
                    report(model.closeDay(firstTomorrow: first, note: DayClose.note(good: good, hard: hard)), "Gün kapandı. İyi dinlenmeler.")
                }
                .buttonStyle(ThemePrimaryButtonStyle())
                if model.notesToday.closed == true {
                    Button("Yeniden aç") {
                        if model.reopenDay() { good = ""; hard = ""; first = ""; saved = nil } else { problem = model.message ?? "Kaydedilemedi." }
                    }
                    .buttonStyle(.bordered)
                }
            }
            .controlSize(.small)
        }
    }

    private func field(_ prompt: String, text: Binding<String>, limit: Int = DayNotesCard.limit) -> some View {
        TextField(prompt, text: text, axis: .vertical)
            .lineLimit(1...3)
            .textFieldStyle(.roundedBorder)
            .onChange(of: text.wrappedValue) { _, value in
                let one = value.replacingOccurrences(of: "\n", with: " ")
                let cut = one.count > limit ? String(one.prefix(limit)) : one
                if cut != value { text.wrappedValue = cut }
            }
    }

    private func load() {
        let n = model.notesToday
        obstacle = n.obstacle ?? ""
        ifThen = n.ifThen ?? ""
        let answers = DayClose.answers(n.closingNote)
        good = answers.good
        hard = answers.hard
        first = n.firstTomorrow ?? ""
        saved = nil
        problem = nil
    }

    private func report(_ ok: Bool, _ text: String) {
        if ok {
            saved = text
            problem = nil
        } else {
            saved = nil
            problem = model.message ?? "Kaydedilemedi."
        }
    }
}
