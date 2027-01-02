import Foundation

public struct PilotStudyStoredPayload: Equatable, Sendable {
    public let schema: Int
    public let data: Data
    public init(schema: Int, data: Data) {
        self.schema = schema
        self.data = data
    }
}

public enum PilotStudyOwnerError: Error, Equatable, Sendable {
    case unsupportedSchema(Int)
    case staleWorkspace
    case changedOnDisk
}



public struct PilotStudyOwnerSession: Sendable {
    public private(set) var workspace: PilotStudyWorkspace
    private var stored: PilotStudyStoredPayload?

    public init(stored: PilotStudyStoredPayload?) throws {
        self.stored = stored
        if let stored {
            workspace = try Self.decode(stored)
        } else {
            workspace = PilotStudyWorkspace(catalog: try StudyCatalog())
        }
    }


    public static func decode(_ payload: PilotStudyStoredPayload) throws -> PilotStudyWorkspace {
        guard PilotStudyWorkspace.readableSchemas.contains(payload.schema) else {
            throw PilotStudyOwnerError.unsupportedSchema(payload.schema)
        }
        let workspace = try JSONDecoder().decode(PilotStudyWorkspace.self, from: payload.data)





        guard payload.schema >= 2 || !workspace.usesPageBlocks,
              payload.schema >= 3 || !workspace.usesSchema3Features,
              payload.schema >= 4 || !workspace.usesCards,
              payload.schema >= 5 || !workspace.usesContentGoal,
              payload.schema >= 6 || !workspace.usesFillStage,
              payload.schema >= 7 || !workspace.usesVideoCounts,
              payload.schema >= 8 || !workspace.usesFreeSessions,
              payload.schema >= 9 || !(workspace.usesWrongRemoval || workspace.usesNoteCards),
              payload.schema >= 10 || !workspace.usesUnassignedWrongs,
              payload.schema >= 11 || workspace.studyStrategy == nil else {
            throw PilotStudyOwnerError.unsupportedSchema(payload.schema)
        }
        return workspace
    }

    public static func encode(_ workspace: PilotStudyWorkspace) throws -> PilotStudyStoredPayload {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let payload = PilotStudyStoredPayload(schema: PilotStudyWorkspace.schemaVersion,
                                               data: try encoder.encode(workspace))
        guard try decode(payload) == workspace else { throw PilotStudyOwnerError.staleWorkspace }
        return payload
    }




    @discardableResult
    public mutating func save(expected: PilotStudyWorkspace, candidate: PilotStudyWorkspace,
                              read: () throws -> PilotStudyStoredPayload?,
                              write: (PilotStudyStoredPayload) throws -> Void) throws -> Bool {
        guard expected == workspace else { throw PilotStudyOwnerError.staleWorkspace }
        guard try read() == stored else { throw PilotStudyOwnerError.changedOnDisk }
        guard candidate != workspace else { return false }
        let encoded = try Self.encode(candidate)
        try write(encoded)
        stored = encoded
        workspace = candidate
        return true
    }



    @discardableResult
    public mutating func apply(_ change: (inout PilotStudyWorkspace) throws -> Void,
                               read: () throws -> PilotStudyStoredPayload?,
                               write: (PilotStudyStoredPayload) throws -> Void) throws -> Bool {
        var candidate = workspace
        try change(&candidate)
        return try save(expected: workspace, candidate: candidate, read: read, write: write)
    }



    @discardableResult
    public mutating func importCards(_ preview: StudyCardImport.Preview, replacing ids: Set<String> = [],
                                     syncEnabled: Bool = true,
                                     read: () throws -> PilotStudyStoredPayload?,
                                     write: (PilotStudyStoredPayload) throws -> Void) throws -> StudyCardImport.Candidate {
        var result: StudyCardImport.Candidate?
        try apply({ result = try $0.importCards(preview, replacing: ids, syncEnabled: syncEnabled) },
                  read: read, write: write)
        guard let result else { throw PilotStudyOwnerError.staleWorkspace }
        return result
    }


    @discardableResult
    public mutating func recordCardReview(_ event: CardReviewEvent,
                                          read: () throws -> PilotStudyStoredPayload?,
                                          write: (PilotStudyStoredPayload) throws -> Void) throws -> Bool {
        try apply({ try $0.recordCardReview(event) }, read: read, write: write)
    }

    @discardableResult
    public mutating func undoCardReview(_ id: UUID, read: () throws -> PilotStudyStoredPayload?,
                                        write: (PilotStudyStoredPayload) throws -> Void) throws -> Bool {
        try apply({ try $0.undoCardReview(id) }, read: read, write: write)
    }

    @discardableResult
    public mutating func setCardArchived(_ id: UUID, _ archived: Bool, read: () throws -> PilotStudyStoredPayload?,
                                         write: (PilotStudyStoredPayload) throws -> Void) throws -> Bool {
        try apply({ try $0.setCardArchived(id, archived) }, read: read, write: write)
    }

    @discardableResult
    public mutating func setDeckArchived(_ id: UUID, _ archived: Bool, read: () throws -> PilotStudyStoredPayload?,
                                         write: (PilotStudyStoredPayload) throws -> Void) throws -> Bool {
        try apply({ try $0.setDeckArchived(id, archived) }, read: read, write: write)
    }

    @discardableResult
    public mutating func deleteCard(_ id: UUID, read: () throws -> PilotStudyStoredPayload?,
                                    write: (PilotStudyStoredPayload) throws -> Void) throws -> Bool {
        try apply({ try $0.deleteCard(id) }, read: read, write: write)
    }

    @discardableResult
    public mutating func deleteDeck(_ id: UUID, read: () throws -> PilotStudyStoredPayload?,
                                    write: (PilotStudyStoredPayload) throws -> Void) throws -> Bool {
        try apply({ try $0.deleteDeck(id) }, read: read, write: write)
    }
}
