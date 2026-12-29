import SwiftUI
#if canImport(LifeDomain)
import LifeDomain
#endif


struct DrumPiecesSection: View {
    @Bindable var model: LifePilotScreenModel
    @State private var adding = false
    @State private var showFinished = false

    var body: some View {
        let all = model.state?.sortedPieces ?? []
        let open = all.filter { $0.finished != true }, finished = all.filter { $0.finished == true }
        Section {
            ForEach(open) { row($0) }
            Button { adding = true } label: { Label("Parça ekle", systemImage: "plus") }
            if !finished.isEmpty {
                DisclosureGroup("Bitenler (\(finished.count))", isExpanded: $showFinished) { ForEach(finished) { row($0) } }
            }
        } header: { Text("Parçalar") } footer: {
            if open.isEmpty { Text("Çalıştığın parçayı bir kez ekle; sonra yalnız çaldığın tempoyu ve kaldığın yeri yazarsın.") }
        }
        .sheet(isPresented: $adding) { DrumPieceEditor(model: model, piece: .init(title: ""), isNew: true) }
    }

    private func row(_ p: LifePilotState.DrumPiece) -> some View {
        NavigationLink { DrumPiecePage(model: model, id: p.id) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(p.name).foregroundStyle(Theme.text)
                if let progress = p.progress { Text(progress).font(.footnote).foregroundStyle(Theme.muted).monospacedDigit() }
                if p.finished != true, let next = p.nextStep { Text("Sonraki: " + next).font(.footnote).foregroundStyle(Theme.muted) }
            }
        }
    }
}

struct DrumPiecePage: View {
    @Bindable var model: LifePilotScreenModel
    let id: UUID
    @State private var bpm: Double? = nil
    @State private var leftAt = ""
    @State private var loaded = false
    @State private var editing = false
    @State private var asking = false
    @State private var note: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let p = model.state?.piece(id) {
                Section {
                    AmountStepper(title: "Temiz çaldığın tempo", unit: "BPM", value: $bpm, steps: [1, 5],
                                  range: Double(LifePilotState.bpmRange.lowerBound)...Double(LifePilotState.bpmRange.upperBound), start: Double(p.ordered.last?.bpm ?? p.goalBPM ?? 80))
                    if let last = p.ordered.last?.bpm, bpm == nil { Button("Yine \(last) BPM") { bpm = Double(last) } }
                    LifeTextField(title: "Kaldığın yer", prompt: "Örn. 2. nakarat", text: $leftAt)
                    Button { save(p) } label: { Text("Bugünü kaydet").frame(maxWidth: .infinity) }.buttonStyle(ThemePrimaryButtonStyle())
                    if let note { Text(note).font(.footnote).foregroundStyle(Theme.muted) }
                } header: { Text("Bugün") } footer: { Text("Çalışma süresini bir önceki ekrandaki +15 dk ile girersin; tempo kaydı süre eklemez.") }
                    .listRowBackground(Theme.card)
                Section {
                    if let progress = p.progress { LabeledContent("Gelişim", value: progress) }
                    if let best = p.best { LabeledContent("En iyi", value: "\(best) BPM") }
                    if let goal = p.goalBPM {
                        LabeledContent("Hedef", value: "\(goal) BPM")
                        if let last = p.ordered.last?.bpm { ProgressView(value: min(Double(last) / Double(goal), 1)).tint(Theme.area(.drums)) }
                    }
                    if let next = p.nextStep { line("Sonraki", next) }
                    if let hard = p.hard { line("Zorlandığın yer", hard) }
                    if p.next != nil { Button("Bu hedef tamam") { var next = p; next.next = nil; if !model.savePiece(next) { note = model.message } } }
                    Button("Düzenle") { editing = true }
                }.listRowBackground(Theme.card)
                if !p.marks.isEmpty {
                    Section("Tempo kayıtları") {
                        ForEach(p.ordered.reversed()) { m in
                            LabeledContent(TodayText.recordDay(m.day), value: "\(m.bpm) BPM").monospacedDigit()
                                .swipeActions { Button("Sil", role: .destructive) { model.removePieceMark(m.id, of: id) } }
                        }
                    }.listRowBackground(Theme.card)
                }
                Section {
                    Button(p.finished == true ? "Yeniden çalışmaya başla" : "Bitti, bitenlere al") {
                        var next = p
                        next.finished = p.finished == true ? nil : true
                        if model.savePiece(next) { dismiss() } else { note = model.message }
                    }
                    Button("Parçayı sil", role: .destructive) { asking = true }
                }.listRowBackground(Theme.card)
            }
        }
        .themedList()
        .navigationTitle(model.state?.piece(id)?.name ?? "Parça").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !loaded, let p = model.state?.piece(id) else { return }
            loaded = true
            leftAt = p.leftAt ?? ""
        }
        .sheet(isPresented: $editing) { if let p = model.state?.piece(id) { DrumPieceEditor(model: model, piece: p, isNew: false) } }
        .confirmationDialog("Parça silinsin mi?", isPresented: $asking, titleVisibility: .visible) {
            Button("Sil", role: .destructive) { model.removePiece(id); dismiss() }
        } message: { Text("Tempo kayıtları da silinir; çalışma süresi kayıtların kalır.") }
    }

    private func line(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.footnote).foregroundStyle(Theme.muted)
            Text(text).foregroundStyle(Theme.text)
        }.accessibilityElement(children: .combine)
    }

    private func save(_ p: LifePilotState.DrumPiece) {
        let moved = leftAt.trimmingCharacters(in: .whitespacesAndNewlines) != (p.leftAt ?? "")
        guard bpm != nil || moved else { note = "Önce tempoyu ya da kaldığın yeri yaz."; return }
        var ok = true
        if let bpm { ok = model.markPiece(id, bpm: Int(bpm.rounded())) }
        if ok, moved {
            var next = p
            next.leftAt = leftAt
            ok = model.savePiece(next)
        }
        note = ok ? "Kaydedildi." : model.message
        if ok { bpm = nil }
    }
}

struct DrumPieceEditor: View {
    @Bindable var model: LifePilotScreenModel
    @State var piece: LifePilotState.DrumPiece
    let isNew: Bool
    @State private var part = ""
    @State private var hard = ""
    @State private var next = ""
    @State private var goal: Double?
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LifeTextField(title: "Parça", prompt: "Şarkının ya da egzersizin adı", text: $piece.title)
                    LifeTextField(title: "Bölüm (isteğe bağlı)", prompt: "Örn. ara geçiş", text: $part)
                    AmountStepper(title: "Hedef tempo", unit: "BPM", value: $goal, steps: [1, 5],
                                  range: Double(LifePilotState.bpmRange.lowerBound)...Double(LifePilotState.bpmRange.upperBound), start: 100)
                }.listRowBackground(Theme.card)
                Section {
                    LifeTextField(title: "Zorlandığın yer (isteğe bağlı)", prompt: "Örn. sol el ghost notlar", text: $hard)
                    LifeTextField(title: "Sonraki hedef (isteğe bağlı)", prompt: "Boş kalırsa tempoya göre önerilir", text: $next)
                }.listRowBackground(Theme.card)
                if let problem { Section { Text(problem).foregroundStyle(Theme.warning) } }
            }
            .themedList()
            .navigationTitle(isNew ? "Parça ekle" : "Parçayı düzenle").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Kaydet", action: save).fontWeight(.semibold) }
            }
            .onAppear { part = piece.part ?? ""; hard = piece.hard ?? ""; next = piece.next ?? ""; goal = piece.goalBPM.map(Double.init) }
        }
    }

    private func save() {
        var p = piece
        p.part = part; p.hard = hard; p.next = next; p.goalBPM = goal.map { Int($0.rounded()) }
        if model.savePiece(p) { dismiss() } else { problem = model.message }
    }
}
