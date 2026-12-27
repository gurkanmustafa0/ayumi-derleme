import Foundation
import Observation
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif




@MainActor
@Observable
final class ProfileScreenModel {

    private(set) var state: MemoryPilotState?
    private(set) var loadProblem: String?
    var message: String?

    private let store: PilotFileStore

    init(store: PilotFileStore) {
        self.store = store
        load()
    }

    func load() {
        do {
            if let stored = try store.load(.memoryAI, supportedSchema: MemoryPilotState.schemaVersion) {
                state = try MemoryPilotState.decode(stored.payload)
            } else {
                state = MemoryPilotState()
            }
            loadProblem = nil
        } catch {
            state = nil
            loadProblem = "Tanışma notları okunamadı. Hiçbir şey silinmedi. Veri ve yedek ekranından önceki kopyaya dönebilirsin."
        }
    }

    var coachLines: [String] { state?.coachLines ?? [] }
    var answeredCount: Int { state?.answeredCount ?? 0 }
    var unconfirmedCount: Int { state?.facts.filter { !$0.confirmed }.count ?? 0 }


    @discardableResult
    private func change(_ edit: (inout MemoryPilotState) throws -> Void) -> Bool {
        guard var copy = state else { message = loadProblem; return false }
        do {
            try edit(&copy)
        } catch ProfileError.changedSincePreview {
            message = "Notların önizlemeden sonra değişti; hiçbir şey eklenmedi. Tekrar yapıştır."
            return false
        } catch ProfileError.pasteHasProblems {
            message = "Yapıştırılan metinde sorunlu satır var; hiçbir şey eklenmedi."
            return false
        } catch {
            message = "Bu cevap kaydedilemedi; uzunluğu ya da seçimleri kontrol et."
            return false
        }
        do {
            try store.save(copy, module: .memoryAI, schemaVersion: MemoryPilotState.schemaVersion)
        } catch {
            message = "Kaydedilemedi. Önceki hali duruyor."
            return false
        }
        state = copy
        message = nil
        return true
    }

    @discardableResult
    func answer(_ id: String, choices: [String], note: String) -> Bool {
        change { try $0.answer(id, choices: choices, note: note, at: Date()) }
    }

    @discardableResult
    func clear(_ id: String) -> Bool { change { $0.clearAnswer(id) } }

    func confirm(_ id: UUID) { change { try $0.confirm(id) } }

    @discardableResult
    func edit(_ id: UUID, text: String) -> Bool { change { try $0.edit(id, text: text) } }

    @discardableResult
    func add(_ text: String) -> Bool { change { try $0.addFact(text) } }

    @discardableResult
    func remove(_ id: UUID) -> Bool { change { try $0.remove(id) } }



    func learn(_ text: String, from ownerText: String? = nil, id: UUID) -> CoachNoteOutcome {
        guard var copy = state else { return .failed }
        let outcome = copy.keep(text, from: ownerText, id: id)
        guard case .saved = outcome else { return outcome }
        return change({ $0 = copy }) ? outcome : .failed
    }



    var paste: ProfilePastePlan?

    func readPaste(_ text: String?) {
        let parsed = ProfileImport.parse(text ?? "")
        if parsed.isEmpty && parsed.problems.count <= 1 && !(text ?? "").contains(ProfileImport.header) {
            paste = nil
            message = parsed.problems.first ?? "Panoda tanışma notu yok."
        } else if let state {
            paste = state.plan(parsed)
            message = nil
        }
    }

    func applyPaste() {
        guard let plan = paste, plan.canApply else { return }
        if change({ try $0.apply(plan, at: Date()) }) {
            message = "\(plan.paste.answers.count) cevap ve \(plan.paste.notes.count) not eklendi."
        }
        self.paste = nil
    }
}
