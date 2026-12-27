import Foundation





public enum CoachLineResult {
    public static let donePrefix = "Yapıldı; "


    public static func done(_ note: String) -> String { donePrefix + note }


    public static func isDone(_ result: String?) -> Bool {
        guard let result else { return true }
        return result.hasPrefix(donePrefix)
    }


    public static func split(_ result: String?) -> (reason: String?, note: String?) {
        guard let result else { return (nil, nil) }
        guard result.hasPrefix(donePrefix) else { return (result, nil) }
        let note = String(result.dropFirst(donePrefix.count))
        return (nil, note.isEmpty ? nil : note)
    }
}
