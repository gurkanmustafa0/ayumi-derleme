import Foundation
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif












@MainActor
final class CoachUndo {
    private let store: PilotFileStore


    private let documents: [String: (module: OwnerModule, schema: Int, reload: () -> Void)]
    private let defaults: UserDefaults


    private let holds: [String: () -> String?]





    private var live: [String: @MainActor (JSONValue?) -> Bool] = [:]
    private var journal = CoachUndoJournal()

    private(set) var loadProblem: String?

    private var broken = false

    private var url: URL { store.directory.appendingPathComponent("coach-undo.json") }

    enum Failure: Error {
        case notSaved
        case unreadable(String)

        var text: String {
            switch self {
            case .notSaved: return "Geri alma kaydı bu cihaza yazılamadı; kart yapılmadı. Yer açıp tekrar dene."
            case .unreadable(let what): return "\(what) okunamadı; kart yapılmadı."
            }
        }
    }

    init(store: PilotFileStore, documents: [String: (module: OwnerModule, schema: Int, reload: () -> Void)],
         holds: [String: () -> String?] = [:], defaults: UserDefaults = .standard) {
        self.store = store
        self.documents = documents
        self.holds = holds
        self.defaults = defaults
        let file = store.directory.appendingPathComponent("coach-undo.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        if let data = try? Data(contentsOf: file), let read = try? JSONDecoder().decode(CoachUndoJournal.self, from: data) {
            journal = read
            return
        }


        let aside = store.directory.appendingPathComponent("coach-undo.damaged-\(Int(Date().timeIntervalSince1970)).json")
        if (try? FileManager.default.moveItem(at: file, to: aside)) != nil {
            loadProblem = "Geri alma kaydı okunamadı; kenara alındı. Uygulama bir kart yapılırken kapandıysa o kart yapılmış olabilir; kontrol et."
        } else {
            broken = true
            loadProblem = "Geri alma kaydı okunamadı; güvenlik için kartlar yapılmıyor. Uygulamayı yeniden aç."
        }
    }



    func bindLive(coach: CoachScreenModel, link: ClaudeLink?) {
        live[CoachScreenModel.autoRunKey] = { [weak coach] (v: JSONValue?) -> Bool in
            guard let coach else { return false }
            guard let v else { return coach.clearStoredSetting(CoachScreenModel.autoRunKey) }
            guard case .bool(let b) = v else { return false }
            coach.autoRunSmall = b
            return true
        }
        live[CoachScreenModel.previewKey] = { [weak coach] (v: JSONValue?) -> Bool in
            guard let coach else { return false }
            guard let v else { return coach.clearStoredSetting(CoachScreenModel.previewKey) }
            guard case .bool(let b) = v else { return false }
            coach.askBeforeSend = b
            return true
        }


        live[CoachScreenModel.modelKey] = { [weak coach] (v: JSONValue?) -> Bool in
            guard let coach else { return false }
            guard let v else { return coach.clearStoredSetting(CoachScreenModel.modelKey) }
            guard case .string(let s) = v, let m = CoachModel(rawValue: s) else { return false }
            coach.coachModel = m
            return true
        }
        if let link {
            live[ClaudeLink.askEachKey] = { [weak link] (v: JSONValue?) -> Bool in
                guard let link else { return false }
                guard let v else {

                    link.askEach = false
                    UserDefaults.standard.removeObject(forKey: ClaudeLink.askEachKey)
                    return true
                }
                guard case .bool(let b) = v else { return false }
                link.askEach = b
                return true
            }
        }
    }




    func begin(_ commands: [CoachCommand], card: UUID) throws -> UUID {
        guard !broken else { throw Failure.notSaved }
        let names = Set(commands.flatMap { $0.spec.modules })
        let keys = Set(commands.flatMap { $0.spec.defaults })
        var docs: [CoachUndoJournal.Document] = []
        for name in names.sorted() {
            guard let d = documents[name] else { continue }
            let saved: (schemaVersion: Int, payload: Data)?
            do { saved = try store.load(d.module, supportedSchema: d.schema) } catch { throw Failure.unreadable(Self.title(name)) }
            docs.append(CoachUndoJournal.Document(name: name, schemaVersion: saved?.schemaVersion ?? d.schema, before: saved?.payload))
        }
        var settings: [CoachUndoJournal.Setting] = []
        for key in keys.sorted() {
            guard case .value(let v) = setting(key) else { throw Failure.unreadable("Bir ayar") }
            settings.append(CoachUndoJournal.Setting(key: key, before: v))
        }
        let entry = CoachUndoJournal.Entry(createdAt: Date(), documents: docs, settings: settings, inFlight: card)
        let previous = journal
        journal.add(entry)
        do { try persist() } catch {
            journal = previous
            throw Failure.notSaved
        }
        return entry.id
    }




    func finish(_ id: UUID) throws -> UUID? {
        let kept = journal.close(id, current: currentOrNil, setting: settingOrNil)
        try persist()
        return kept
    }



    func interruptedRuns() -> [(card: UUID, journal: UUID?)] {
        journal.interrupted.compactMap { (e: CoachUndoJournal.Entry) -> (card: UUID, journal: UUID?)? in
            guard let card = e.inFlight else { return nil }
            let closed = CoachUndoJournal.closing(e, current: currentOrNil, setting: settingOrNil)
            return (card, closed?.id)
        }
    }



    func settleInterrupted() throws {
        let previous = journal
        for e in journal.interrupted { _ = journal.close(e.id, current: currentOrNil, setting: settingOrNil) }
        do { try persist() } catch {
            journal = previous
            throw Failure.notSaved
        }
    }

    func has(_ id: UUID) -> Bool { journal.entry(id) != nil }





    func undo(_ id: UUID) -> String? {
        guard let entry = journal.entry(id) else {
            return "Bu işlemin geri alma kaydı bu cihazda yok (en son \(CoachUndoJournal.keep) işlem tutulur); elle düzelt."
        }
        guard entry.inFlight == nil else { return "Bu kart hâlâ yapılıyor; bitince yeniden dene." }

        for d in entry.documents {
            if let why = holds[d.name]?() { return "Şimdi geri alınamadı: \(why) Sonra yeniden dene." }
        }
        var left: [String] = []

        var retryDocuments: Set<String> = []
        var retrySettings: Set<String> = []

        var readable: [String: Data?] = [:]
        for d in entry.documents {
            do {
                let now = try current(d.name)
                readable[d.name] = .some(now)
            } catch {
                left.append("\(Self.title(d.name)) okunamadı; dokunulmadı")
                retryDocuments.insert(d.name)
            }
        }
        let plan = CoachUndoJournal.plan(entry, current: { readable[$0] ?? nil })
        for d in entry.documents where readable[d.name] != nil {
            guard let doc = documents[d.name] else { continue }
            switch plan[d.name] {
            case .restorable(let data)?:


                guard let schema = CoachUndoJournal.restoreSchema(payload: data, savedAt: d.schemaVersion,
                                                                  supported: doc.schema,
                                                                  validate: PilotDocumentRules.validators[doc.module])
                else {
                    left.append("\(Self.title(d.name)) eski hâli bu sürümde açılamadı; dokunulmadı")
                    break
                }
                do {
                    try store.save(data, module: doc.module, schemaVersion: schema)
                    doc.reload()
                } catch {
                    left.append("\(Self.title(d.name)) yazılamadı")
                    retryDocuments.insert(d.name)
                }
            case .changedSince?:
                left.append("\(Self.title(d.name)) o zamandan beri değişti; üzerine yazılmadı")
            case .noEarlierCopy?:
                left.append("\(Self.title(d.name)) öncesinde boştu; elle sil")
            case .unchanged?, nil:
                break
            }
        }


        var now: [String: JSONValue?] = [:]
        var unreadable = false
        for s in entry.settings where s.before != s.after {
            if case .value(let v) = setting(s.key) { now[s.key] = .some(v) } else {
                unreadable = true
                retrySettings.insert(s.key)
            }
        }
        let read: (String) -> JSONValue? = { now[$0] ?? nil }
        let changed = CoachUndoJournal.changedSettings(entry, current: read).filter { now[$0.key] != nil }
        let restorable = CoachUndoJournal.restorableSettings(entry, current: read).filter { now[$0.key] != nil }
        var restored: [String] = []
        var failed = false
        for s in restorable {
            if put(s.key, s.before) { restored.append(s.key) } else {
                failed = true
                retrySettings.insert(s.key)
            }
        }
        if !restored.isEmpty {
            NotificationCenter.default.post(name: .coachSettingsChanged, object: nil, userInfo: ["keys": restored])
        }
        if !changed.isEmpty { left.append("bazı ayarlar o zamandan beri değişti; üzerine yazılmadı") }
        if unreadable { left.append("bir ayar okunamadı; dokunulmadı") }
        if failed { left.append("bir ayar geri yazılamadı") }
        let kept = journal.keepOnly(id, documents: retryDocuments, settings: retrySettings)
        do { try persist() } catch { left.append("geri alma kaydı güncellenemedi") }
        guard !left.isEmpty else { return nil }
        let again = kept ? " Kalanı için sonra Geri al'a yeniden bas." : ""
        return "Tamamı geri alınamadı: " + left.joined(separator: "; ") + "." + again
    }

    private func current(_ name: String) throws -> Data? {
        guard let d = documents[name] else { return nil }
        return try store.load(d.module, supportedSchema: d.schema)?.payload
    }

    private func currentOrNil(_ name: String) -> Data? { (try? current(name)) ?? nil }



    private enum Read { case value(JSONValue?), unreadable }

    private func setting(_ key: String) -> Read {
        switch defaults.object(forKey: key) {
        case nil: return .value(nil)

        case let d as Data: return .value(.object(["data": .string(d.base64EncodedString())]))
        case let b as Bool: return .value(.bool(b))
        case let n as NSNumber: return .value(.number(n.doubleValue))
        case let s as String: return .value(.string(s))
        default: return .unreadable
        }
    }

    private func settingOrNil(_ key: String) -> JSONValue? {
        if case .value(let v) = setting(key) { return v }
        return nil
    }



    private func put(_ key: String, _ value: JSONValue?) -> Bool {
        if let set = live[key] { return set(value) }
        switch value {
        case .object(let o)?:
            guard case .string(let b)? = o["data"], let d = Data(base64Encoded: b) else { return false }
            defaults.set(d, forKey: key)
        case .bool(let b)?: defaults.set(b, forKey: key)
        case .number(let n)?: defaults.set(n, forKey: key)
        case .string(let s)?: defaults.set(s, forKey: key)
        case nil: defaults.removeObject(forKey: key)
        default: return false
        }
        return true
    }

    private func persist() throws {
        let data = try JSONEncoder().encode(journal)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: [.atomic])
        #endif
    }

    private static func title(_ name: String) -> String {
        switch name {
        case CoachCommand.coachDocument: "Bugün planı"
        case CoachCommand.lifeDocument: "Yaşam kayıtları"
        case CoachCommand.studyDocument: "TUS verisi"
        default: "Koç notları"
        }
    }
}
