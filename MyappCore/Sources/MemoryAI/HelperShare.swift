import Foundation






public enum HelperShare {
    public struct Fields: OptionSet, Equatable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue & 7 }
        public static let plan = Fields(rawValue: 1)
        public static let study = Fields(rawValue: 2)
        public static let daily = Fields(rawValue: 4)
    }



    public struct State: Codable, Equatable, Sendable {
        public var on: Bool
        public var share: [String]
        public var rev: Int
        public init(on: Bool, share: [String], rev: Int) { self.on = on; self.share = share; self.rev = rev }
        public var fields: Fields { on ? Fields(names.filter { share.contains($0.0) }.map(\.1)) : [] }
    }
    static let names: [(String, Fields)] = [("plan", .plan), ("tus", .study), ("gunluk", .daily)]
    public static func name(_ f: Fields) -> String? { names.first { $0.1 == f }?.0 }



    public struct Change: Codable, Equatable, Sendable {
        public var on: Bool?
        public var alan: String?
        public var acik: Bool?
        public var rev: Int?
        public init(on: Bool, rev: Int?) { self.on = on; self.rev = rev }
        public init(_ field: Fields, _ allow: Bool, rev: Int?) { alan = HelperShare.name(field); acik = allow; self.rev = rev }
    }


    public struct Shared: Codable, Equatable, Sendable {
        public var plan: [String]?
        public var tus: [String]?
        public var gunluk: [String]?
    }


    public static let mayDo: Set<CoachCommand.Kind> = [.addTask, .aheadTask, .addWater, .practice, .workoutDone, .addMeal, .askAgain]
    public static let notAllowed = "Yapılmadı: GPT bağlantısı yalnız ekleme yapabilir."

    static let studyLines = ["TUS bugün: ", "TUS bu hafta: ", "TUS'a kalan: ", "TUS aşaması: ", "TUS kitapları"]
    static let dailyLines = ["Su bugün: ", "Bateri bugün: ", "Spor bu hafta: "]

    public static func make(_ fields: Fields, plan: [String], highlights: [String],
                            meals: [(title: String, kcal: Double?, protein: Double?)]) -> Shared? {
        guard !fields.isEmpty else { return nil }
        func pick(_ starts: [String]) -> [String] { highlights.filter { h in starts.contains { h.hasPrefix($0) } } }
        let eaten = meals.map { m in
            "Öğün: " + m.title + [m.kcal.map { " · \(Int($0)) kcal" }, m.protein.map { " · \(Int($0)) g protein" }].compactMap { $0 }.joined()
        }
        return Shared(plan: fields.contains(.plan) ? fit(plan) : nil, tus: fields.contains(.study) ? fit(pick(studyLines)) : nil,
                      gunluk: fields.contains(.daily) ? fit(pick(dailyLines) + eaten) : nil)
    }



    static func fit(_ lines: [String]) -> [String] {
        let short = lines.map { $0.count <= 160 ? $0 : String($0.prefix(159)) + "…" }
        return short.count <= 40 ? short : Array(short.prefix(39)) + ["… ve \(short.count - 39) satır daha"]
    }
}
