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
    @ObservationIgnored private var loadedPayload: Data?

    init(store: PilotFileStore) {
        self.store = store
        load()
    }

    func load() {
        do {
            if let stored = try store.load(.memoryAI, supportedSchema: MemoryPilotState.schemaVersion) {
                state = try MemoryPilotState.decode(stored.payload)
                loadedPayload = stored.payload
            } else {
                state = MemoryPilotState()
                loadedPayload = nil
            }
            loadProblem = nil
        } catch {
            state = nil
            loadedPayload = nil
            loadProblem = "Tanışma notları okunamadı. Hiçbir şey silinmedi. Veri ve yedek ekranından önceki kopyaya dönebilirsin."
        }
    }

    var coachLines: [String] { state?.coachLines ?? [] }


    func currentCoachSnapshot() -> (lines: [String], learningAllowed: Bool)? {
        do {
            guard let saved = try store.load(.memoryAI, supportedSchema: MemoryPilotState.schemaVersion) else {
                return ([], loadedPayload == nil && state != nil)
            }
            let current: MemoryPilotState
            if saved.payload == loadedPayload, let state { current = state }
            else { current = try MemoryPilotState.decode(saved.payload) }
            return (current.coachLines, current.learnsFromChat)
        } catch { return nil }
    }

    func currentCoachLines() -> [String]? { currentCoachSnapshot()?.lines }


    func chatLearningAllowed() -> Bool {
        do {
            guard let saved = try store.load(.memoryAI, supportedSchema: MemoryPilotState.schemaVersion) else { return loadedPayload == nil && state != nil }
            if saved.payload == loadedPayload, let state { return state.learnsFromChat }
            return try MemoryPilotState.decode(saved.payload).learnsFromChat
        } catch { return false }
    }

    @discardableResult
    func setChatLearning(_ enabled: Bool) -> Bool {
        change { $0.setChatLearning(enabled) }
    }

    var answeredCount: Int { state?.answeredCount ?? 0 }
    var unconfirmedCount: Int { state?.facts.filter { !$0.confirmed }.count ?? 0 }



    private func isCurrent() -> Bool {
        do {
            let disk = try store.load(.memoryAI, supportedSchema: MemoryPilotState.schemaVersion)
            guard disk?.payload == loadedPayload else {
                load()
                message = loadProblem ?? "Notlar değişti. Güncel listeyi kontrol edip tekrar dene."
                return false
            }
            return true
        } catch {
            message = "Güncel notlar okunamadı. Değişiklik kaydedilmedi."
            return false
        }
    }


    @discardableResult
    private func change(_ edit: (inout MemoryPilotState) throws -> Void) -> Bool {
        guard var copy = state else { message = loadProblem; return false }
        guard isCurrent() else { return false }
        do {
            try edit(&copy)
        } catch ProfileError.duplicateNote {
            message = "Bu not zaten var. Mevcut notu düzenleyebilirsin."
            return false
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


            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            encoder.dateEncodingStrategy = .millisecondsSince1970
            let payload = try encoder.encode(copy)


            let persisted = try MemoryPilotState.decode(payload)
            try store.save(payload, module: .memoryAI, schemaVersion: MemoryPilotState.schemaVersion)
            loadedPayload = payload
            state = persisted
        } catch {
            message = "Kaydedilemedi. Önceki hali duruyor."
            return false
        }
        message = nil
        return true
    }



    struct AnswerForm: Identifiable {
        let question: ProfileQuestion
        let original: MemoryPilotState.Answer?
        var id: String { question.id }
    }

    private func unchanged(_ matches: Bool) -> Bool {
        if !matches { message = "Bu kayıt değişti. Formu kapatıp güncel kaydı yeniden aç." }
        return matches
    }

    func answer(_ form: AnswerForm, choices: [String], note: String) -> Bool {
        unchanged(state?.answers[form.id] == form.original) && answer(form.id, choices: choices, note: note)
    }

    func clear(_ form: AnswerForm) -> Bool {
        unchanged(state?.answers[form.id] == form.original) && clear(form.id)
    }

    func edit(_ original: MemoryPilotState.Fact, text: String) -> Bool {
        unchanged(state?.facts.contains(original) == true) && edit(original.id, text: text)
    }

    func confirm(_ original: MemoryPilotState.Fact) {
        guard unchanged(state?.facts.contains(original) == true) else { return }
        confirm(original.id)
    }

    @discardableResult
    func remove(_ original: MemoryPilotState.Fact) -> Bool {
        unchanged(state?.facts.contains(original) == true) && remove(original.id)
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



    func removalStamp(for fact: MemoryPilotState.Fact) -> String? {
        guard state?.facts.contains(fact) == true else { return nil }
        return CoachActionCard.fingerprint("\(fact.id.uuidString)|\(fact.source.rawValue)|\(fact.confirmed)|\(fact.text)")
    }



    func matchesLearning(_ id: UUID, text: String) -> Bool {
        guard let fact = state?.facts.first(where: { $0.id == id }) else { return false }
        return fact.source == .coach && fact.text == text.trimmingCharacters(in: .whitespacesAndNewlines)
    }



    func learn(_ text: String, from ownerText: String? = nil, id: UUID, at date: Date = Date()) -> CoachNoteOutcome {
        guard var copy = state else { return .failed }
        let outcome = copy.keep(text, from: ownerText, id: id, at: date)



        let committed: Bool
        if case .saved = outcome { committed = change { $0 = copy } }
        else { committed = isCurrent() }
        if committed { return outcome }
        return state?.learnsFromChat == false ? .notKept : .failed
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
            let answers = plan.changes.filter { $0.kind == .newAnswer || $0.kind == .changedAnswer }.count
            let notes = plan.changes.filter { $0.kind == .newNote }.count
            let suggestions = plan.changes.filter { $0.kind == .newSuggestion }.count
            message = answers + notes + suggestions == 0
                ? "Yeni veya değişen kayıt yok."
                : "\(answers) cevap kaydedildi, \(notes) not ve \(suggestions) onay bekleyen öneri eklendi."
        }
        self.paste = nil
    }
}
