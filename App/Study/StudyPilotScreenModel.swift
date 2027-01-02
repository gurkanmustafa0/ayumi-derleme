import Foundation
import Observation
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif



@MainActor
@Observable
final class StudyPilotScreenModel {
    private let store: PilotFileStore
    private(set) var session: PilotStudyOwnerSession?
    private(set) var generation = UUID()
    private(set) var loadProblem: String?

    var workspace: PilotStudyWorkspace? { session?.workspace }




    @ObservationIgnored var formOpen = false



    var requestedBook: UUID?

    var requestedRecord = false


    var focusOpen = false
    var finishOpen = false


    var promptDay: LocalDay?


    struct StopProposal: Equatable {
        let session: UUID
        let minute: Int
    }
    var stopProposal: StopProposal?

    @ObservationIgnored var finishAfterFocus = false
    var clockProblem: String?





    var syncHoldReason: String? {
        if formOpen { return "TUS'ta kaydedilmemiş bir giriş ya da cevabı açık bir kart var; TUS verisi kaydedince ya da vazgeçince değişebilir." }
        if hasUnsavedSession { return "TUS oturumu sürüyor ya da kaydedilmedi; TUS verisi oturum kaydedilince değişebilir." }
        return nil
    }



    var hasUnsavedSession: Bool {
        guard let workspace else { return false }
        guard let projection = try? workspace.journal.projection() else { return true }
        if projection.coordinator.activeSessionID != nil { return true }
        let saved = Set(projection.records.map(\.id))
        return projection.coordinator.sessions.values.contains { !saved.contains($0.sessionID) }
    }





    func applyEdit(_ change: (inout PilotStudyWorkspace) throws -> Void) -> String? {
        if formOpen { return CoachCommandRunner.formOpenText }
        return clockEdit(change)
    }



    func clockEdit(_ change: (inout PilotStudyWorkspace) throws -> Void) -> String? {
        guard let current = workspace else { return loadProblem ?? "TUS verisi okunamadı." }
        var candidate = current
        do { try change(&candidate) } catch { return CoachCommandRunner.studyProblem(error) }
        guard candidate != current else { return nil }
        do {
            _ = try candidate.journal.projection()
            _ = try candidate.notebook()
            try save(expected: current, candidate: candidate, shownGeneration: generation)
            return nil
        } catch {


            return session == nil ? WriteTally.studyUncertainText : CoachCommandRunner.studyProblem(error)
        }
    }







    func startTimer(source: UUID, phase: PilotStudyPhase?, topic: UUID?) -> String? {
        startBook(source: source, phase: phase, topic: topic)
    }




    var openSessionBook: (id: UUID?, title: String?)? {
        guard hasUnsavedSession, let workspace else { return nil }
        guard let projection = try? workspace.journal.projection(),
              let timer = StudyCoachEdit.openSession(projection) else { return (nil, nil) }
        let source: UUID? = workspace.journal.timerSource(timer.sessionID.rawValue)
        let title: String? = source.flatMap { id in workspace.journal.catalog.sources.first { $0.id == id }?.title }
        return (source, title)
    }

    init(store: PilotFileStore) {
        self.store = store
        load()
    }

    func load() {
        generation = UUID()
        do {
            session = try PilotStudyOwnerSession(stored: read())
            loadProblem = nil
        } catch {
            session = nil
            loadProblem = "TUS verisi okunamadı. Hiçbir boş kayıt oluşturulmadı. Veri bölümünden geçerli bir kopyayı geri yükleyebilir veya yeniden okumayı deneyebilirsin."
        }
        TUSLiveActivityBridge.refresh(openTimer)
    }

    func save(expected: PilotStudyWorkspace, candidate: PilotStudyWorkspace,
              shownGeneration: UUID) throws {
        try write(shownGeneration: shownGeneration) { session, read, write in
            try session.save(expected: expected, candidate: candidate, read: read, write: write)
        }
    }



    @discardableResult
    func importCards(_ preview: StudyCardImport.Preview, replacing ids: Set<String> = [],
                     syncEnabled: Bool, shownGeneration: UUID) throws -> StudyCardImport.Candidate {
        try write(shownGeneration: shownGeneration) { session, read, write in
            try session.importCards(preview, replacing: ids, syncEnabled: syncEnabled, read: read, write: write)
        }
    }


    func recordCardReview(_ event: CardReviewEvent, shownGeneration: UUID) throws {
        try write(shownGeneration: shownGeneration) { session, read, write in
            try session.recordCardReview(event, read: read, write: write)
        }
    }

    func undoCardReview(_ id: UUID, shownGeneration: UUID) throws {
        try write(shownGeneration: shownGeneration) { session, read, write in
            try session.undoCardReview(id, read: read, write: write)
        }
    }

    func setCardArchived(_ id: UUID, _ archived: Bool, shownGeneration: UUID) throws {
        try write(shownGeneration: shownGeneration) { session, read, write in
            try session.setCardArchived(id, archived, read: read, write: write)
        }
    }

    func setDeckArchived(_ id: UUID, _ archived: Bool, shownGeneration: UUID) throws {
        try write(shownGeneration: shownGeneration) { session, read, write in
            try session.setDeckArchived(id, archived, read: read, write: write)
        }
    }

    func deleteCard(_ id: UUID, shownGeneration: UUID) throws {
        try write(shownGeneration: shownGeneration) { session, read, write in
            try session.deleteCard(id, read: read, write: write)
        }
    }

    func deleteDeck(_ id: UUID, shownGeneration: UUID) throws {
        try write(shownGeneration: shownGeneration) { session, read, write in
            try session.deleteDeck(id, read: read, write: write)
        }
    }



    @discardableResult
    private func write<T>(shownGeneration: UUID,
                          _ body: (inout PilotStudyOwnerSession,
                                   () throws -> PilotStudyStoredPayload?,
                                   (PilotStudyStoredPayload) throws -> Void) throws -> T) throws -> T {
        guard shownGeneration == generation, var current = session else {
            throw PilotStudyOwnerError.staleWorkspace
        }
        let priorJournal = current.workspace.journal
        do {
            let result = try body(&current, { try self.read() }, { payload in
                try self.store.save(payload.data, module: .study, schemaVersion: payload.schema)
            })
            session = current
            if priorJournal != current.workspace.journal {
                let timer = openTimer
                TUSLiveActivityBridge.refresh(timer)
                let before = (try? priorJournal.projection()).flatMap { StudyOpenSession.timer(in: $0) }
                StudyFocusRunner.shared.stopwatchChanged(wasRunning: before?.status == .running, isRunning: timer?.status == .running)
            }
            return result
        } catch PilotStudyOwnerError.staleWorkspace {

            throw PilotStudyOwnerError.staleWorkspace
        } catch let error as PilotCardError {

            throw error
        } catch let error as CardStoreError {
            throw error
        } catch let error as StudyCardImport.Failure {
            throw error
        } catch {


            session = nil
            generation = UUID()
            loadProblem = "TUS kaydının sonucu doğrulanamadı. Üzerine yeni kayıt yazmıyor; önce diskteki kopyayı yeniden oku."
            TUSLiveActivityBridge.refresh(nil)
            throw error
        }
    }




    func confirmed() -> Bool {
        guard let fresh = try? PilotStudyOwnerSession(stored: read()) else { return false }
        if fresh.workspace == workspace { return true }
        guard !formOpen else { return false }
        load()
        return workspace == fresh.workspace
    }



    func matchesDisk() -> Bool {
        guard let fresh = try? PilotStudyOwnerSession(stored: read()) else { return false }
        return fresh.workspace == workspace
    }

    private func read() throws -> PilotStudyStoredPayload? {
        guard let stored = try store.load(.study, supportedSchema: PilotStudyWorkspace.schemaVersion) else {
            return nil
        }
        return PilotStudyStoredPayload(schema: stored.schemaVersion, data: stored.payload)
    }
}
