import SwiftUI
#if canImport(MemoryAI)
import MemoryAI
#endif



struct ProfileView: View {
    @Bindable var model: ProfileScreenModel
    @State private var editing: ProfileScreenModel.AnswerForm?
    @State private var editingFact: MemoryPilotState.Fact?
    @State private var newFact = ""
    @State private var promptCopied = false
    @State private var learningWarning: String?

    var body: some View {
        List { Group {
            if let problem = model.loadProblem {
                Label(problem, systemImage: "exclamationmark.octagon").foregroundStyle(Theme.warning)
            }
            if let state = model.state {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(state.answeredCount) / \(MemoryPilotState.questions.count) soru cevaplandı")
                            .font(.headline)
                        ProgressView(value: Double(state.answeredCount), total: Double(MemoryPilotState.questions.count))
                        Text("İstediğin soruyu atlayabilir, cevabını sonra değiştirebilirsin. Koç yalnız cevapladıklarını ve onayladığın notları görür. Bu ekran ücretsiz; yapay zekâ kullanmaz.")
                            .font(.footnote).foregroundStyle(Theme.muted)
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    Toggle("Sohbetten yeni notlar öğren", isOn: Binding(
                        get: { model.state?.learnsFromChat ?? false },
                        set: { enabled in
                            learningWarning = model.setChatLearning(enabled) ? nil : model.message
                        }
                    ))
                    if let learningWarning, learningWarning == model.message {
                        Label(learningWarning, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning)
                    }
                } footer: {
                    Text("Kapattığında Koç sohbetten otomatik profil notu eklemez. Önceki notlarını kullanmaya devam eder. Kendin not ekleyebilir, düzeltebilir veya silebilirsin.")
                }

                Section {
                    Button {
                        #if canImport(UIKit)
                        UIPasteboard.general.string = ProfileImport.chatGPTPrompt
                        #endif
                        promptCopied = true
                    } label: { Label("ChatGPT için talimatı kopyala", systemImage: "doc.on.doc") }
                    if promptCopied {
                        Text("Kopyalandı. ChatGPT'ye yapıştır, cevabını kopyala, sonra aşağıdaki düğmeye bas.")
                            .font(.footnote).foregroundStyle(Theme.muted)
                    }
                    Button {
                        #if canImport(UIKit)
                        model.readPaste(UIPasteboard.general.string)
                        #endif
                    } label: { Label("ChatGPT ya da Claude'dan gelen notları yapıştır", systemImage: "doc.on.clipboard") }
                    if let plan = model.paste {
                        Text("\(plan.paste.answers.count) cevap, \(plan.paste.notes.count) not ve \(plan.paste.suggestions.count) öneri bulundu.").font(.subheadline)
                        if !plan.problems.isEmpty {
                            Text("Sorunlu satır olduğu için hiçbiri eklenmeyecek. Metni düzeltip tekrar yapıştır.")
                                .font(.footnote).foregroundStyle(Theme.warning)
                            ForEach(plan.problems, id: \.self) { Text($0).font(.footnote).foregroundStyle(Theme.warning) }
                        }
                        ForEach(Array(plan.changes.enumerated()), id: \.offset) { _, change in
                            pasteChangeRow(change)
                        }
                        Button("Hepsini ekle") { model.applyPaste() }
                            .buttonStyle(ThemePrimaryButtonStyle())
                            .disabled(!plan.canApply)
                        Button("Vazgeç", role: .cancel) { model.paste = nil }
                    }
                } footer: {
                    Text("ChatGPT seni iyi tanıyorsa bir kerelik aktar: talimatı kopyala, ChatGPT'ye yapıştır, cevabını kopyalayıp buraya yapıştır. Eklenecekleri önce burada görürsün; \"öneri\" satırları sen \"Doğru\" deyince koça gider.")
                }

                if !state.facts.isEmpty {
                    Section {
                        ForEach(state.facts) { fact in
                            factRow(fact)
                        }
                    } header: {
                        Text("Notlar ve öneriler")
                    } footer: {
                        Text("Öneriler sohbetten yapıştırdıkların; doğruysa onayla, yanlışsa düzelt ya da sil. Onaylamadığın öneri koça gitmez. Sildiğin not tekrar yapıştırılsa da geri gelmez.")
                    }
                }

                ForEach(ProfileSection.allCases, id: \.self) { section in
                    Section(section.title) {
                        ForEach(MemoryPilotState.questions.filter { $0.section == section }) { q in
                            Button { editing = .init(question: q, original: state.answers[q.id]) } label: { questionRow(q, answer: state.answers[q.id]) }
                                .buttonStyle(.plain)
                        }
                    }
                }

                Section {
                    TextField("Örn. Pazartesi akşamları bateri dersim var", text: $newFact, axis: .vertical)
                    Button("Notu ekle") {
                        if model.add(newFact) { newFact = "" }
                    }
                    .disabled(newFact.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: { Text("Kendi notun") } footer: {
                    Text("Tek satır, en fazla \(MemoryPilotState.factLimit) karakter.")
                }

                if let message = model.message, message != learningWarning {
                    Section { Text(message).foregroundStyle(Theme.warning) }
                }
            }
        }.listRowBackground(Theme.card) }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Koç beni nasıl tanıyor?")
        .sheet(item: $editing) { form in
            ProfileAnswerSheet(question: form.question, current: form.original, problem: { model.message },
                               save: { choices, note in model.answer(form, choices: choices, note: note) },
                               clear: { model.clear(form) })
        }
        .sheet(item: $editingFact) { fact in
            ProfileFactSheet(fact: fact, problem: { model.message }) { text in model.edit(fact, text: text) }
        }
    }

    private func pasteChangeRow(_ change: ProfilePastePlan.Change) -> some View {
        let label: String
        let color: Color
        switch change.kind {
        case .newAnswer: label = "Yeni"; color = Theme.completed
        case .changedAnswer: label = "Değişecek"; color = Theme.warning
        case .sameAnswer: label = "Aynı"; color = .secondary
        case .newNote: label = "Yeni not"; color = Theme.completed
        case .existingNote: label = "Zaten var"; color = .secondary
        case .newSuggestion: label = "Öneri (onayını bekler)"; color = Theme.accent
        case .removedNote: label = "Daha önce sildin, eklenmeyecek"; color = .secondary
        }
        return VStack(alignment: .leading, spacing: 2) {
            Text(label + " · " + change.title).font(.caption.bold()).foregroundStyle(color)
            if let before = change.before, change.kind == .changedAnswer {
                Text("Önce: " + before).font(.caption).foregroundStyle(Theme.muted)
            }
            Text(change.after).font(.footnote)
        }
    }

    private func questionRow(_ q: ProfileQuestion, answer: MemoryPilotState.Answer?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: answer == nil ? "circle" : "checkmark.circle.fill")
                .foregroundStyle(answer == nil ? Color.secondary : Theme.accent)
            VStack(alignment: .leading, spacing: 4) {
                Text(q.text).foregroundStyle(Theme.text)
                if let answer {
                    let parts: [String] = answer.choices + (answer.note.isEmpty ? [] : [answer.note])
                    Text(parts.joined(separator: " · ")).font(.subheadline).foregroundStyle(Theme.muted)
                } else {
                    Text("Cevaplamak için dokun").font(.subheadline).foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private func factRow(_ fact: MemoryPilotState.Fact) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Image(systemName: fact.confirmed ? "checkmark.seal.fill" : "questionmark.circle")
                    .foregroundStyle(fact.confirmed ? Theme.completed : Theme.warning)
                Text(fact.text)
            }
            if fact.source == .coach {
                Text(fact.inferred == true ? "Koçun çıkarımı" : "Sohbet notu")
                    .font(.caption).foregroundStyle(.secondary)
                if let evidence = fact.evidence, !evidence.isEmpty {
                    DisclosureGroup("Kaynak mesajdan alıntı") { Text(evidence).font(.footnote) }
                }
            } else {
                Text(fact.source == .owner ? "Sen yazdın" : fact.confirmed ? "Onayladın" : "Onay bekliyor")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 16) {
                if !fact.confirmed {
                    Button("Doğru") { model.confirm(fact) }.buttonStyle(ThemePrimaryButtonStyle())
                }
                Button("Düzelt") { editingFact = fact }.buttonStyle(.bordered)
                Button("Sil", role: .destructive) { model.remove(fact) }.buttonStyle(.bordered)
            }
            .font(.subheadline)
        }
        .padding(.vertical, 4)
    }
}


struct ProfileAnswerSheet: View {
    let question: ProfileQuestion
    let current: MemoryPilotState.Answer?
    let problem: () -> String?

    let save: ([String], String) -> Bool
    let clear: () -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String> = []
    @State private var note = ""
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form { Group {
                if !question.options.isEmpty {
                    Section {
                        ForEach(question.options, id: \.self) { option in
                            Button {
                                if picked.contains(option) { picked.remove(option) }
                                else if question.multi { picked.insert(option) }
                                else { picked = [option] }
                            } label: {
                                HStack {
                                    Text(option).foregroundStyle(Theme.text)
                                    Spacer()
                                    if picked.contains(option) {
                                        Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                                    }
                                }
                            }
                        }
                    } footer: {
                        Text(question.multi ? "Birden fazla seçebilirsin." : "Birini seç.")
                    }
                }
                if question.allowsNote {
                    Section {
                        TextField(question.options.isEmpty ? "Cevabın" : "Eklemek istediğin (isteğe bağlı)", text: $note, axis: .vertical)
                            .lineLimit(2...6)
                    } footer: {
                        Text("\(note.count) / \(MemoryPilotState.noteLimit)")
                            .foregroundStyle(note.count > MemoryPilotState.noteLimit ? Theme.warning : Color.secondary)
                    }
                }
                if current != nil {
                    Section {
                        Button("Cevabı sil", role: .destructive) { if clear() { dismiss() } else { failed = true } }
                    }
                }
                if failed {
                    Section { Text(problem() ?? "Kaydedilemedi. Tekrar dene.").foregroundStyle(Theme.warning) }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle(question.section.title)
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top) {
                Text(question.text).font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal).padding(.top, 8)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        let ordered: [String] = question.options.filter { picked.contains($0) }
                        if save(ordered, note) { dismiss() } else { failed = true }
                    }
                    .disabled(note.count > MemoryPilotState.noteLimit)
                }
            }
            .onAppear {
                picked = Set(current?.choices ?? [])
                note = current?.note ?? ""
            }
        }
    }
}


struct ProfileFactSheet: View {
    let fact: MemoryPilotState.Fact
    let problem: () -> String?
    let save: (String) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    TextField("Doğrusu", text: $text, axis: .vertical).lineLimit(2...5)
                } footer: {
                    Text(failed ? (problem() ?? "Not kaydedilemedi.") : "Kaydedince not senin sözün olarak onaylanır.")
                        .foregroundStyle(failed ? Theme.warning : Color.secondary)
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Notu düzelt")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { if save(text) { dismiss() } else { failed = true } }
                }
            }
            .onAppear { text = fact.text }
        }
    }
}
