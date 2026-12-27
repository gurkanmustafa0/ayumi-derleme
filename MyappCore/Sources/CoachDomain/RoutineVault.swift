import Foundation






public struct RoutineVault: Equatable, Sendable {
    public enum Status: Equatable, Sendable {

        case empty
        case fine

        case partial(dropped: Int)

        case unreadable
    }

    public let routine: DailyRoutine
    public let status: Status

    public var isLocked: Bool {
        switch status {
        case .empty, .fine: return false
        case .partial, .unreadable: return true
        }
    }

    public static func open(_ data: Data?) -> RoutineVault {
        guard let data else { return RoutineVault(routine: DailyRoutine(), status: .empty) }
        guard let routine = try? JSONDecoder().decode(DailyRoutine.self, from: data) else {
            return RoutineVault(routine: DailyRoutine(), status: .unreadable)
        }
        if routine.droppedOnLoad > 0 {
            return RoutineVault(routine: routine, status: .partial(dropped: routine.droppedOnLoad))
        }
        return RoutineVault(routine: routine, status: .fine)
    }




    public static func open(storedValue: Any?) -> RoutineVault {
        guard let storedValue else { return open(nil) }
        guard let data = storedValue as? Data else { return RoutineVault(routine: DailyRoutine(), status: .unreadable) }
        return open(data)
    }


    public func bytes(for next: DailyRoutine) -> Data? {
        guard !isLocked else { return nil }
        return try? JSONEncoder().encode(next)
    }


    public func saved(_ next: DailyRoutine) -> RoutineVault {
        RoutineVault(routine: next, status: .fine)
    }


    public var warning: String? {
        switch status {
        case .empty, .fine: return nil
        case .partial(let n):
            return "Kendiliğinden eklenen işlerin \(n) tanesi okunamadı. Kayıt bozulmasın diye bu liste şimdilik değiştirilmiyor ve bugüne eklenmiyor; diğer işler normal çalışır."
        case .unreadable:
            return "Kendiliğinden eklenen işler okunamadı. Kayıt bozulmasın diye bu liste şimdilik değiştirilmiyor ve bugüne eklenmiyor; diğer işler normal çalışır."
        }
    }
}
