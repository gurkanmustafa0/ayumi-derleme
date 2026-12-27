import Foundation



public enum PilotStudyTransaction {
    @discardableResult
    public static func apply(to workspace: inout PilotStudyWorkspace,
                             mutate: (inout PilotStudyWorkspace) throws -> Void,
                             persist: (PilotStudyWorkspace) throws -> Void) throws -> Bool {
        var candidate = workspace
        try mutate(&candidate)
        guard candidate != workspace else { return false }
        _ = try candidate.journal.projection()
        _ = try candidate.notebook()
        try persist(candidate)
        workspace = candidate
        return true
    }
}
