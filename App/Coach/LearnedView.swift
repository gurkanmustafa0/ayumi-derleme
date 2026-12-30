import SwiftUI
#if canImport(CoachDomain)
import CoachDomain
#endif



struct LearnedView: View {
    @Bindable var model: TodayScreenModel

    let result: () -> CoachLearning.Result?
    @State private var editing: LearnedLine?



    static let recordsKey = "coach.learning.records"
    static var recordsOn: Bool { (UserDefaults.standard.object(forKey: recordsKey) as? Bool) ?? true }
    @AppStorage(LearnedView.recordsKey) private var recordsOn = true

    var body: some View {
        let read = result()
        let lines = model.state?.learned(read ?? .init()) ?? []
        let new = lines.filter { $0.state != .accepted }, known = lines.filter { $0.state == .accepted }
        List {
            Section {
                Toggle("Kayıtlarımdan öğren", isOn: $recordsOn)
            } footer: {
                Text(recordsOn ? "Koç, son sekiz haftanın kaydından çıkan gözlemleri önerilerinde gözetir ve neye dayandığını söyler. Ders süreni ve hedefini ancak sen \"Doğru\" dersen değiştirir."
                               : "Kapalı: kayıtlarından yeni bir şey çıkarılmıyor ve Koç'a verilmiyor. Daha önce doğruladıkların duruyor ve kullanılıyor.")
            }.listRowBackground(Theme.card)
            if read == nil { Text("Kayıtlar şu an okunamıyor; bildiklerim aşağıda duruyor.").foregroundStyle(Theme.muted).listRowBackground(Theme.card) }
            if !new.isEmpty {
                Section { ForEach(new) { ask($0) } } header: { Text("Doğru mu?") } footer: {
                    Text("Doğru dersen günlük ders süresini ve plan doluluğunu planlarımda kullanırım; ötekileri Koç bilir ve önerilerinde gözetir. O gün söylediğin süre ve kuralların her zaman önce gelir.")
                }.listRowBackground(Theme.card)
            }
            if !known.isEmpty {
                Section("Bildiklerim") {
                    ForEach(known) { line in
                        Button { editing = line } label: { words(line) }.buttonStyle(.plain)
                            .swipeActions { Button("Sil", role: .destructive) { model.deleteLesson(line.id) } }
                            .accessibilityHint("Düzenlemek için dokun")
                    }
                }.listRowBackground(Theme.card)
            }
            let refused = model.state?.refusedLessons ?? []
            if !refused.isEmpty {
                Section("Yanlış dediklerin") {
                    ForEach(refused) { l in
                        HStack {
                            Text(l.text).font(.footnote).foregroundStyle(Theme.muted)
                            Spacer(minLength: 8)
                            Button("Geri al") { model.deleteLesson(l.id) }.font(.footnote).buttonStyle(.borderless)
                        }
                    }
                }.listRowBackground(Theme.card)
            }
            if let waiting = read?.waiting, !waiting.isEmpty {
                Section { ForEach(waiting) { w in LabeledContent(w.title, value: "\(w.have)/\(w.need)").foregroundStyle(Theme.muted) } } header: { Text("Henüz yeterli kayıt yok") } footer: {
                    Text("Son sekiz haftanın kaydı. Kaydı olmayan gün başarısızlık sayılmaz.")
                }.listRowBackground(Theme.card)
            }
        }
        .themedList()
        .navigationTitle("Öğrendiklerim").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { LearnedEditor(model: model, line: $0) }
    }

    private func words(_ line: LearnedLine) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(line.text).foregroundStyle(Theme.text)
            if let basis = line.basis, !basis.isEmpty { Text(basis).font(.footnote).foregroundStyle(Theme.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }

    @ViewBuilder private func ask(_ line: LearnedLine) -> some View {
        let fresh: CoachLearning.Lesson = {
            if case let .changed(l) = line.state { return l }
            return .init(id: line.id, text: line.text, basis: line.basis ?? "", value: line.value)
        }()
        VStack(alignment: .leading, spacing: 10) {
            Text(fresh.text).foregroundStyle(Theme.text)
            Text(line.state == .new ? fresh.basis : "Eskiden: " + line.text + " Şimdi " + fresh.basis + ".").font(.footnote).foregroundStyle(Theme.muted)
            HStack(spacing: 12) {
                Button("Doğru") { model.answerLesson(fresh, accepted: true) }.buttonStyle(ThemePrimaryButtonStyle())
                if line.state == .new { Button("Yanlış") { model.answerLesson(fresh, accepted: false) }.buttonStyle(.bordered) }
                else { Button("Eskisi kalsın") { model.answerLesson(.init(id: line.id, text: line.text, basis: "", value: line.value), accepted: true, text: line.text, value: line.value, keep: true) }.buttonStyle(.bordered) }
                Spacer(minLength: 0)
                Button("Düzelt") { editing = line }.buttonStyle(.borderless)
            }
            .controlSize(.small)
        }
        .padding(.vertical, 4)
    }
}

private struct LearnedEditor: View {
    let model: TodayScreenModel
    let line: LearnedLine
    @State private var text = ""
    @State private var minutes = 0
    @Environment(\.dismiss) private var dismiss


    private var hasMinutes: Bool { line.value != nil && (line.id.hasPrefix("study.") || line.id.hasPrefix("length.")) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Böyle bil") { TextField("Metin", text: $text, axis: .vertical).lineLimit(2...6) }.listRowBackground(Theme.card)
                if hasMinutes {
                    Section(line.id.hasPrefix("study.") ? "Planda kullanılacak süre" : "Koç'a söylenecek süre") {
                        Stepper(TodayText.duration(minutes), value: $minutes, in: line.id.hasPrefix("study.") ? 30...840 : 5...720, step: line.id.hasPrefix("study.") ? 15 : 5)
                    }.listRowBackground(Theme.card)
                }
                if line.id == "plan" || line.id == "recovery" {
                    Section {} footer: { Text("Metni değiştirsen de plana etkisi sürer. İstemiyorsan sil.") }
                }
                Section { Button("Sil", role: .destructive) { model.deleteLesson(line.id); dismiss() } }.listRowBackground(Theme.card)
            }
            .themedList()
            .navigationTitle("Düzelt").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        model.answerLesson(.init(id: line.id, text: line.text, basis: line.basis ?? "", value: line.value), accepted: true, text: text, value: hasMinutes ? minutes : line.value)
                        dismiss()
                    }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .onAppear { text = line.text; minutes = line.value ?? 0 }
    }
}
