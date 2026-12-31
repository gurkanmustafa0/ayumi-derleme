import Foundation
import SharedKernel

extension CoachCommand {
    public static let schoolStudyKinds: Set<Kind> = [.logSchoolStudy, .editSchoolStudy, .removeSchoolStudy]



    func checkedSchoolStudy(today: LocalDay) -> CoachCommand? {
        guard let t = Self.cleanText(title, limit: 100), let d = Self.day(date),
              let oldest = try? today.adding(days: -366), d >= oldest, d <= today,
              amount == nil, start == nil, end == nil, area == nil, text == nil, self.day == nil else { return nil }
        var a: [String: JSONValue] = [:]
        switch kind {
        case .logSchoolStudy:
            guard Set(args.keys).isSubset(of: ["separate"]), let minutes, (1...720).contains(minutes) else { return nil }
            if args["separate"] != nil {
                guard let value = bool("separate") else { return nil }
                a["separate"] = .bool(value)
            }
        case .editSchoolStudy, .removeSchoolStudy:
            guard Set(args.keys).isSubset(of: ["originalMinutes"]) else { return nil }
            if kind == .editSchoolStudy {
                guard let minutes, (1...720).contains(minutes) else { return nil }
            } else if minutes != nil { return nil }
            if args["originalMinutes"] != nil {
                guard let original = int("originalMinutes"), (1...720).contains(original) else { return nil }
                a["originalMinutes"] = .number(Double(original))
            }
        default: return nil
        }
        return .init(kind: kind, title: t, minutes: minutes, date: d.description, args: a)
    }

    func lineSchoolStudy() -> String {
        let what = (date ?? "") + " · " + (title ?? "")
        let old = int("originalMinutes").map { " (\(Self.duration($0)))" } ?? ""
        switch kind {
        case .logSchoolStudy:
            let separate = bool("separate") == true ? " · ayrı oturum" : ""
            return "Okul çalışmasını kaydet: \(what) · \(Self.duration(minutes ?? 0))\(separate) · TUS hedefi değişmez"
        case .editSchoolStudy:
            return "Okul çalışmasını düzelt: \(what)\(old) → \(Self.duration(minutes ?? 0)) · TUS hedefi değişmez"
        case .removeSchoolStudy:
            return "Okul çalışmasını sil: \(what)\(old) · TUS hedefi değişmez"
        default: return ""
        }
    }
}
