import Foundation
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif

extension CoachCommandRunner {

    func schoolStudyStamp(_ c: CoachCommand) -> String? {
        guard let state = today.state, let date = CoachCommand.day(c.date), let title = c.title else { return nil }
        return Self.schoolStudyStamp(c, in: state, on: date, title: title)
    }

    private static func schoolStudyStamp(_ c: CoachCommand, in state: CoachPilotState, on date: LocalDay, title: String) -> String? {
        switch c.kind {
        case .logSchoolStudy:
            guard let minutes = c.minutes else { return nil }
            return state.schoolStudyAddStamp(on: date, title: title, minutes: minutes, separate: c.bool("separate") == true)
        case .editSchoolStudy, .removeSchoolStudy:
            return state.schoolStudyTarget(on: date, title: title, originalMinutes: c.int("originalMinutes"))?.coachStamp
        default: return nil
        }
    }



    func runSchoolStudy(_ c: CoachCommand, expected: String?) -> String? {
        guard !fromAfar, let expected, let day = today.day, c.checked(today: day) == c,
              let date = CoachCommand.day(c.date), let title = c.title, let operation = CoachOperation.nextID() else {
            return "Okul çalışması yalnız doğrulanmış ve onaylanmış karttan değiştirilebilir."
        }
        let op = OperationID(operation)
        var wanted: SchoolStudyEntry?
        var removed: UUID?
        var refusal: String?
        let saved = today.perform { state, actualDay in
            guard c.checked(today: actualDay) == c,
                  Self.schoolStudyStamp(c, in: state, on: date, title: title) == expected else {
                refusal = "Kayıt değişti, bulunamadı ya da birden fazla eşleşme var; değiştirilmedi."
                return false
            }
            switch c.kind {
            case .logSchoolStudy:
                guard let minutes = c.minutes else { return false }
                guard let id = c.bool("separate") == true ? operation : SchoolStudyEntry.reportedID(on: date, title: title, minutes: minutes) else { return false }
                let entry = try SchoolStudyEntry(id: id, day: date, minutes: minutes, title: title)
                wanted = entry
                return try state.saveSchoolStudy(entry, operationID: op)
            case .editSchoolStudy:
                guard let old = state.schoolStudyTarget(on: date, title: title, originalMinutes: c.int("originalMinutes")),
                      let minutes = c.minutes else { return false }
                let entry = try SchoolStudyEntry(id: old.id, day: date, minutes: minutes, title: old.title)
                wanted = entry
                return try state.saveSchoolStudy(entry, expected: old, operationID: op)
            case .removeSchoolStudy:
                guard let old = state.schoolStudyTarget(on: date, title: title, originalMinutes: c.int("originalMinutes")) else { return false }
                removed = old.id
                return try state.removeSchoolStudy(old, operationID: op)
            default: return false
            }
        }
        if let refusal { return refusal }
        guard saved, let ledger = today.state?.schoolStudy else { return today.message ?? "Okul çalışmasının kaydı doğrulanamadı." }
        if let wanted, ledger.entries.contains(wanted) { return nil }
        if let removed, ledger.deleted.contains(removed), !ledger.entries.contains(where: { $0.id == removed }) { return nil }
        return "Okul çalışmasının kaydı doğrulanamadı; tekrar eklemeden önce kayıtları kontrol et."
    }
}
