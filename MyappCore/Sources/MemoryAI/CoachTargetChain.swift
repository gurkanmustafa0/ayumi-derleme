import Foundation













public struct CoachTargetChain: Equatable, Sendable {

    public let order: [Int]
    private var stamps: [Int: String]

    public init(_ lines: [(index: Int, expected: String?)]) {
        order = lines.map(\.index)
        var s: [Int: String] = [:]
        for line in lines { if let e = line.expected { s[line.index] = e } }
        stamps = s
    }



    public func expected(_ index: Int) -> String? { stamps[index] }





    public mutating func advance(past ran: Int, before: [Int: String], after: [Int: String]) {
        guard let at = order.firstIndex(of: ran) else { return }
        for k in order[(at + 1)...] {
            guard let want = stamps[k], before[k] == want else { continue }
            stamps[k] = after[k]
        }
    }
}
