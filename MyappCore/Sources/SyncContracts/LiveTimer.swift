import Foundation





public struct LiveTimer: Codable, Equatable, Sendable {

    public var device: String

    public var deviceID: UUID

    public var title: String
    public var running: Bool

    public var seconds: Double
    public var at: Date


    public var session: UUID?


    public var seq: Int?

    public static let titleLimit = 120

    public static let maxAge: TimeInterval = 12 * 3600

    public init(device: String, deviceID: UUID, title: String, running: Bool, seconds: Double, at: Date,
                session: UUID? = nil, seq: Int? = nil) {
        self.session = session
        self.seq = seq
        self.device = device
        self.deviceID = deviceID
        self.title = String(title.prefix(Self.titleLimit))
        self.running = running
        self.seconds = seconds
        self.at = at
    }


    public func shownSeconds(now: Date) -> Double {
        running ? seconds + max(0, now.timeIntervalSince(at)) : seconds
    }


    public func isShowable(now: Date) -> Bool {
        !device.isEmpty && device.count <= 20 && title.count <= Self.titleLimit
            && seconds.isFinite && (0...(48 * 3600)).contains(seconds)
            && now.timeIntervalSince(at) <= Self.maxAge && at.timeIntervalSince(now) <= 300
    }




    public func sameState(as other: LiveTimer) -> Bool {
        device == other.device && deviceID == other.deviceID && title == other.title && running == other.running
            && session == other.session
            && abs(other.shownSeconds(now: at) - seconds) < 5
    }


    public static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%02d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
    }

    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]; return e
    }
    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d
    }


    public struct Wire: Codable, Equatable, Sendable {
        public var timers: [LiveTimer]


        public var answers: [Answer]?
        public init(timers: [LiveTimer], answers: [Answer]? = nil) { self.timers = timers; self.answers = answers }
    }



    public struct Answer: Codable, Equatable, Sendable {
        public var session: UUID
        public var continued: Double
        public init(session: UUID, continued: Double) { self.session = session; self.continued = continued }
    }





    public struct PendingAnswer: Codable, Equatable, Sendable {
        public var answer: Answer

        public var epoch: UInt64

        public init(answer: Answer, epoch: UInt64) { self.answer = answer; self.epoch = epoch }




        public static func keeping(_ old: PendingAnswer?, _ new: PendingAnswer) -> PendingAnswer {
            guard let old, old.answer.session == new.answer.session, old.epoch == new.epoch else { return new }
            return old.answer.continued >= new.answer.continued ? old : new
        }


        public func isSendable(epoch now: UInt64) -> Bool { epoch == now }

        public static func read(_ text: String?) -> PendingAnswer? {
            guard let text, let p = try? JSONDecoder().decode(PendingAnswer.self, from: Data(text.utf8)),
                  p.answer.continued.isFinite, (0...(48 * 3600)).contains(p.answer.continued) else { return nil }
            return p
        }

        public var text: String? { (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } }
    }




    public static func answers(from data: Data) -> [UUID: Double] {
        guard let wire = try? decoder().decode(Wire.self, from: data) else { return [:] }
        var out: [UUID: Double] = [:]
        for a in wire.answers ?? [] where a.continued.isFinite && (0...(48 * 3600)).contains(a.continued) {
            out[a.session] = max(out[a.session] ?? 0, a.continued)
        }
        return out
    }




    public static func other(from data: Data, me: UUID, now: Date) -> LiveTimer? {
        guard let wire = try? decoder().decode(Wire.self, from: data) else { return nil }
        let shown = wire.timers.filter { $0.deviceID != me && $0.isShowable(now: now) }
        return shown.max { a, b in a.running != b.running ? !a.running : a.at < b.at }
    }
}
