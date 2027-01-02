import Foundation





public struct CoachTurn: Sendable {
    private let line: String

    public init(_ text: String) { line = " " + CoachStance.folded(text) + " " }

    private func has(_ phrases: String...) -> Bool { phrases.contains { line.contains(" " + $0 + " ") } }


    public var refusesChanges: Bool { has("sadece soruyorum", "bir sey yapma", "degisiklik yapma") }



    public var refusesPlan: Bool { has("plan yapma", "plani degistirme", "planimi degistirme", "plana ekleme", "planima ekleme", "plana dokunma", "planima dokunma", "plana dokunmayin", "planima dokunmayin") }



    public func checked(_ review: CoachCommand.Review) -> CoachCommand.Review {
        guard refusesPlan else { return review }
        return .init(kept: review.kept.filter { !$0.changesPlan },
                     dropped: review.dropped + review.kept.filter(\.changesPlan).map { "Planı değiştirmememi istedin; yapılmadı: \($0.line())" })
    }
}
