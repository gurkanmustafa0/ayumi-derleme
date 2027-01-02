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



    public static func url(_ step: Step, scheme: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = "shortcuts"; parts.host = "x-callback-url"; parts.path = "/run-shortcut"
        func back(_ end: String) -> String { scheme + "://odak/" + step.rawValue + "/" + end }
        parts.queryItems = [.init(name: "name", value: step.shortcut), .init(name: "x-success", value: back("tamam")),
                            .init(name: "x-cancel", value: back("vazgec")), .init(name: "x-error", value: back("hata"))]
        return parts.url
    }


    public static func outcome(_ url: URL, scheme: String) -> Outcome? {
        guard url.scheme?.lowercased() == scheme.lowercased(), url.host == "odak" else { return nil }
        let path = url.path.split(separator: "/").map(String.init)
        guard path.count == 2, let step = Step(rawValue: path[0]) else { return nil }
        switch path[1] {
        case "tamam": return .done(step)
        case "vazgec": return .cancelled(step)
        case "hata": return .failed(step)
        default: return nil
        }
    }


    public static func text(_ outcome: Outcome) -> String? {
        switch outcome {
        case .done, .cancelled: return nil
        case .failed(let step):
            return "“" + step.shortcut + "” kestirmesi çalışmadı. Kestirmeler'de adının tam böyle olduğuna bak. Kronometre etkilenmedi."
        }
    }
}
