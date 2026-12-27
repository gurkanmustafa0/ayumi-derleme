


public enum DayShare {
    public static func share(done: Int, planned: Int) -> Double? {
        guard planned > 0 else { return done > 0 ? 1 : nil }
        return Double(max(done, 0)) / Double(planned)
    }



    public static func day(_ shares: [Double?]) -> Double? {
        let known = shares.compactMap { $0 }.map { min(max($0, 0), 1) }
        return known.isEmpty ? nil : known.reduce(0, +) / Double(known.count)
    }


    public static func text(_ share: Double) -> String { "%\(Int((share * 100 + 1e-6).rounded(.down)))" }
}
