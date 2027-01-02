import Foundation






public enum StudyFocusLink {
    public enum Step: String, CaseIterable, Sendable {
        case on = "ac", off = "kapat"

        public var shortcut: String { self == .on ? "Odak aç" : "Odak kapat" }
    }

    public enum Outcome: Equatable, Sendable {
        case done(Step), cancelled(Step), failed(Step)
        public var step: Step {
            switch self { case .done(let s), .cancelled(let s), .failed(let s): return s }
        }
    }




    public static func step(enabled: Bool, held: Bool, wasRunning: Bool, isRunning: Bool) -> Step? {
        if isRunning { return enabled && !held && !wasRunning ? .on : nil }
        return held ? .off : nil
    }





    public struct Hold: Equatable, Sendable {
        public private(set) var held: Bool

        public private(set) var waiting: Step?
        private var closingTried = false



        private var opening: UUID?, closings: [UUID] = []


        private var reopens = false
        public init(held: Bool) { self.held = held }



        public mutating func stopwatch(enabled: Bool, wasRunning: Bool, isRunning: Bool) -> Step? {
            reopens = enabled && isRunning && !closings.isEmpty
            if isRunning, waiting == .off { waiting = nil; return nil }
            if !isRunning, waiting == .on { waiting = nil; held = false; return nil }
            guard let step = StudyFocusLink.step(enabled: enabled, held: held, wasRunning: wasRunning, isRunning: isRunning) else { return nil }
            ask(step)
            return step
        }



        public mutating func cameToFront(isRunning: Bool) -> Step? {
            guard held, !isRunning, !closingTried, waiting == nil else { return nil }
            ask(.off)
            return .off
        }

        public mutating func ask(_ step: Step) {
            waiting = step
            if step == .on { held = true; closingTried = false }
        }



        public mutating func leaves(inFront: Bool, as run: UUID) -> Step? {
            guard let step = waiting else { return nil }
            waiting = nil
            guard inFront else { if step == .on { held = false }; return nil }
            if step == .off { closingTried = true; closings.append(run) } else { opening = run; closings = []; reopens = false }
            return step
        }


        public mutating func came(back outcome: Outcome, of run: UUID?, enabled: Bool) -> Step? {
            guard let run else { return nil }
            var again = false
            if outcome.step == .on {
                guard run == opening else { return nil }
                opening = nil
            } else {
                guard let at = closings.firstIndex(of: run) else { return nil }
                closings.removeFirst(at + 1)
                if closings.isEmpty { again = reopens && enabled; reopens = false }
            }
            switch outcome {
            case .done(.off): held = false; closingTried = false
            case .cancelled(.on), .failed(.on): held = false
            case .done(.on), .cancelled(.off), .failed(.off): break
            }
            guard !held else { return nil }

            if waiting == .off { waiting = nil }
            guard again else { return nil }
            ask(.on)
            return .on
        }
    }




    public static func url(_ step: Step, scheme: String, run: UUID?) -> URL? {
        var parts = URLComponents()
        parts.scheme = "shortcuts"; parts.host = "x-callback-url"; parts.path = "/run-shortcut"
        func back(_ end: String) -> String { scheme + "://odak/" + step.rawValue + "/" + (run?.uuidString ?? "dene") + "/" + end }
        parts.queryItems = [.init(name: "name", value: step.shortcut), .init(name: "x-success", value: back("tamam")),
                            .init(name: "x-cancel", value: back("vazgec")), .init(name: "x-error", value: back("hata"))]
        return parts.url
    }


    public static func outcome(_ url: URL, scheme: String) -> (outcome: Outcome, run: UUID?)? {
        guard url.scheme?.lowercased() == scheme.lowercased(), url.host == "odak" else { return nil }
        let path = url.path.split(separator: "/").map(String.init)
        guard path.count == 3, let step = Step(rawValue: path[0]) else { return nil }
        let run = UUID(uuidString: path[1])
        guard run != nil || path[1] == "dene" else { return nil }
        switch path[2] {
        case "tamam": return (.done(step), run)
        case "vazgec": return (.cancelled(step), run)
        case "hata": return (.failed(step), run)
        default: return nil
        }
    }


    public static func text(_ outcome: Outcome) -> String? {
        switch outcome {
        case .done, .cancelled(.on): return nil
        case .cancelled(.off), .failed(.off):
            return "“" + Step.off.shortcut + "” kestirmesi tamamlanmadı, Odak açık kalmış olabilir. Denetim Merkezi'nden kapatabilirsin. Kronometre etkilenmedi."
        case .failed(let step):
            return "“" + step.shortcut + "” kestirmesi çalışmadı. Kestirmeler'de adının tam böyle olduğuna bak. Kronometre etkilenmedi."
        }
    }
}
