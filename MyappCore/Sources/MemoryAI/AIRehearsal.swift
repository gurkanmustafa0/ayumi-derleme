import Foundation
import SharedKernel










public protocol AIRehearsalStore: Sendable {
    func save(_ ledger: AIBudgetLedger) -> Bool
    func load() -> AIRehearsalRead

    func remove() -> Bool
}


public enum AIRehearsalRead: Equatable, Sendable {
    case found(AIBudgetLedger)
    case missing
    case failed
}

public struct AIRehearsalStep: Equatable, Sendable, Identifiable {
    public enum Outcome: String, Equatable, Sendable { case passed, failed, notRun }
    public let id: Int
    public let title: String
    public let outcome: Outcome
    public let detail: String
}

public enum AIRehearsal {

    public static let notProven: [String] = [
        "Gerçek onay ekranında Vazgeç / Gönder akışı",
        "Gerçek defterin Keychain'de bekleyen kayıtla kalıcılığı ve uygulama gerçekten kapatılıp açılınca davranışı",
        "Yedekten geri yükleme ya da uygulamayı silip yeniden kurma",
        "İki ayrı cihazda dilim, devretme ve eski defterin tekrar kullanılması",
        "Eşzamanlı istek ve ay geçişi cihazda",
    ]


    public static let syntheticKey = "sk-ant-SENTETIK-deneme-gecersiz-anahtar"
    public static let syntheticContext = CoachContext(
        dateLine: "Sentetik gün (deneme)",
        planLines: ["09:00 DENEME-TUS Farmakoloji 90 dk"],
        highlightLines: ["DENEME: TUS bugün 0 dk"],
        weekLines: ["DENEME: Spor 2 / geçen hafta 3"])

    static let clock = Date(timeIntervalSince1970: 1_797_000_000)


    static let phone = "iPhone", pad = "iPad"

    public static func run(model: CoachModel, exchange: AIExchange,
                           liveGate: AIGate, store: AIRehearsalStore?) async -> [AIRehearsalStep] {
        var steps: [AIRehearsalStep] = []
        func add(_ title: String, _ ok: Bool, _ detail: String) {
            steps.append(.init(id: steps.count + 1, title: title, outcome: ok ? .passed : .failed, detail: detail))
        }
        let utc = TimeZone(identifier: "UTC") ?? .current
        let month = AIBudgetLedger.month(of: clock, timeZone: utc)
        guard let request = CoachPrompt.request(task: .tired, text: nil, history: [],
                                                context: syntheticContext, model: model),
              let worstNano = request.worstCaseNanoDollars else {
            add("İstek hazırlanabiliyor", false, "Sentetik istek kurulamadı.")
            return steps
        }
        let worst = exchange.money(nanoDollars: worstNano)
        let rehearsalGate = AIGate(providerChecked: true, ceilingProven: true, deviceTestsPassed: true, ownerApproved: true)


        do {
            let t = ScriptedTransport([])
            var ledger = AIBudgetLedger()
            let r = await CoachCall.run(request: request, gate: liveGate, apiKey: syntheticKey, ledger: &ledger,
                                        exchange: exchange, now: clock, timeZone: utc, transport: t, saveLedger: { _ in true })
            let shut: Bool
            if case .failure(.gateClosed) = r { shut = true } else { shut = false }
            add("Canlı kapı kapalı", !liveGate.isOpen && shut && t.sends == 0 && ledger.entries.isEmpty,
                liveGate.isOpen ? "Canlı kapı AÇIK görünüyor; deneme durdu." : "Gerçek kapı kapalı, hiçbir şey gönderilmedi.")
            if liveGate.isOpen { return steps }
        }


        do {
            let body = (try? request.body()) ?? Data()
            let text = String(decoding: body, as: UTF8.self)
            let hasPlan = text.contains("DENEME-TUS Farmakoloji")
            let keyInBody = text.contains(syntheticKey)
            let header = ClaudeRequest.headers(apiKey: syntheticKey).filter { $0.1 == syntheticKey }.map(\.0)
            add("Gönderilecek veri önizlemesi", hasPlan && !keyInBody && header == ["x-api-key"],
                "Gövde \(body.count) bayt, yalnız sentetik plan satırları; anahtar yalnız x-api-key başlığında. En fazla ücret \(worst).")
        }


        var settledLedger = AIBudgetLedger()
        do {
            let log = SaveLog()
            let t = ScriptedTransport([.response(status: 200, data: reply(model: model), serverDate: clock)], log: log)
            var ledger = AIBudgetLedger()
            let r = await CoachCall.run(request: request, gate: rehearsalGate, apiKey: syntheticKey, ledger: &ledger,
                                        exchange: exchange, now: clock, timeZone: utc, transport: t,
                                        saveLedger: { log.saved($0); return true })
            let savedBeforeSend = log.events.first == .saved(pending: true) && log.events.dropFirst().first == .sent
            let entry = ledger.entries.first
            var cost = Money.zero
            if case .success(let call) = r { cost = call.cost }
            let ok = savedBeforeSend && t.sends == 1 && ledger.entries.count == 1 && entry?.state == .settled
                && cost <= worst && ledger.used(month: month) == cost
            add("Onay → ayırma → tek istek", ok,
                "Önce \(worst) ayrıldı ve kaydedildi, sonra \(t.sends) istek; gerçekleşen \(cost).")
            settledLedger = ledger
        }


        do {
            let t = ScriptedTransport([.response(status: 200, data: reply(model: model), serverDate: clock)])
            var ledger = AIBudgetLedger()
            let r = await CoachCall.run(request: request, gate: rehearsalGate, apiKey: syntheticKey, ledger: &ledger,
                                        exchange: exchange, now: clock, timeZone: utc, transport: t, saveLedger: { _ in false })
            var refused = false
            if case .failure(.ledgerUnavailable) = r { refused = true }
            add("Defter kaydedilemezse gönderim yok", refused && t.sends == 0 && ledger.entries.isEmpty,
                "Ayırma kaydedilemedi; istek gönderilmedi, defter eski haline döndü.")
        }


        do {
            let t = ScriptedTransport([.lost])
            var ledger = settledLedger
            let r1 = await CoachCall.run(request: request, gate: rehearsalGate, apiKey: syntheticKey, ledger: &ledger,
                                         exchange: exchange, now: clock, timeZone: utc, transport: t, saveLedger: { _ in true })
            let r2 = await CoachCall.run(request: request, gate: rehearsalGate, apiKey: syntheticKey, ledger: &ledger,
                                         exchange: exchange, now: clock, timeZone: utc, transport: t, saveLedger: { _ in true })
            let lost: Bool, busy: Bool
            if case .failure(.lost) = r1 { lost = true } else { lost = false }
            if case .failure(.budget(.busy)) = r2 { busy = true } else { busy = false }
            add("Zaman aşımı / kopan bağlantı", lost && busy && t.sends == 1 && ledger.entries.last?.state == .unknown,
                "Tutar ayrılmış kaldı (belirsiz); ikinci istek gönderilmedi.")
        }


        do {
            let log = SaveLog()
            let t = ScriptedTransport([.lost])
            var ledger = AIBudgetLedger()
            _ = await CoachCall.run(request: request, gate: rehearsalGate, apiKey: syntheticKey, ledger: &ledger,
                                    exchange: exchange, now: clock, timeZone: utc, transport: t,
                                    saveLedger: { log.saved($0); return true })
            var reopened = log.firstSaved.flatMap { try? JSONDecoder().decode(AIBudgetLedger.self, from: JSONEncoder().encode($0)) }
            reopened?.recoverAfterRestart()
            let ok = reopened?.entries.first?.state == .unknown && reopened?.used(month: month) == worst
                && reopened?.hasOpenRequest == true
            add("Yeniden açılış (bellekte, JSON ile)", ok,
                "Yarıda kalan istek açılışta 'belirsiz' oldu; \(worst) hâlâ harcanmış sayılıyor, sen kapatana kadar yeni istek yok.")
        }


        do {
            var detail = "Bölüştürme kurulamadı."
            var ok = false
            if var split = try? AIBudgetSplit(total: AIBudgetLedger.defaultLimit,
                                               slices: [phone: Money(kurus: 40_000), pad: Money(kurus: 10_000)]),
               let padSlice = split.slice(for: pad) {
                var padLedger = AIBudgetLedger(monthlyLimit: padSlice)
                padLedger.observeServerMonth(month)
                let fill = padLedger.remaining(month: month).kurus - worst.kurus + 1
                let filler = UUID()
                if fill > 0 {
                    try? padLedger.reserve(operationID: filler, worstCase: Money(kurus: fill), month: month)
                    try? padLedger.settle(operationID: filler, actual: Money(kurus: fill))
                }
                let t = ScriptedTransport([.response(status: 200, data: reply(model: model), serverDate: clock)])
                let r = await CoachCall.run(request: request, gate: rehearsalGate, apiKey: syntheticKey, ledger: &padLedger,
                                            exchange: exchange, now: clock, timeZone: utc, transport: t, saveLedger: { _ in true })
                var refused = false
                if case .failure(.budget(.overBudget)) = r { refused = true }

                let old = split.generation
                var giver = AIBudgetLedger(monthlyLimit: split.slice(for: phone) ?? .zero)
                try? split.move(Money(kurus: 1_000), from: phone, to: pad, giverLedger: &giver, month: month, expectedGeneration: old)
                var stale = false
                do { try split.move(Money(kurus: 1_000), from: phone, to: pad, giverLedger: &giver, month: month, expectedGeneration: old) }
                catch AIBudgetSplitError.staleGeneration { stale = true } catch {}
                ok = refused && t.sends == 0 && stale && split.combinedStopPoint <= split.total
                detail = "iPad dilimi \(padSlice): dolunca istek gönderilmedi. Eski nesil numarası reddedildi (bellekte). İki cihaz birlikte en fazla \(split.combinedStopPoint)."
            }
            add("Cihaz başına bütçe dilimi", ok, detail)
        }




        do {
            var ok = false
            var detail = "Web isteği kurulamadı."
            if let webRequest = CoachPrompt.request(task: .chat, text: "DENEME: internette ara", history: [],
                                                    context: syntheticContext, model: model, web: true),
               let webWorst = CoachCall.turnCeiling(webRequest, exchange: exchange) {
                let t = ScriptedTransport([.response(status: 200, data: webReply(model: model, paused: true), serverDate: clock),
                                           .response(status: 200, data: webReply(model: model, paused: false), serverDate: clock)])
                var ledger = AIBudgetLedger(monthlyLimit: Money(kurus: AIBudgetLedger.limitRange.upperBound))
                let r = await CoachCall.run(request: webRequest, gate: rehearsalGate, apiKey: syntheticKey, ledger: &ledger,
                                            exchange: exchange, now: clock, timeZone: utc, transport: t, saveLedger: { _ in true })
                if case .success(let call) = r {
                    let fee = exchange.money(nanoDollars: ClaudeRequest.WebTools.searchFeeNanoDollars)
                    ok = t.sends == 2 && ledger.entries.count == 2 && ledger.entries.allSatisfy { $0.state == .settled }
                        && call.usedWeb && call.answer.reply.contains("Kaynaklar:") && call.answer.commands.isEmpty
                        && call.cost.kurus >= 2 * fee.kurus && ledger.used(month: month) == call.cost
                    detail = "Cevabın tamamı için önce en fazla \(webWorst) ayrıldı; duraklayan cevap aynen geri gönderildi (\(t.sends) istek). Gerçekleşen \(call.cost), arama ücreti dahil."
                } else {
                    detail = "Web denemesi başarısız: \(r)"
                }
            }
            add("Web araması (duraklama, arama ücreti)", ok, detail)
        }


        if let store {
            let clean = store.remove()
            let wrote = store.save(settledLedger)
            let back = store.load()
            let removed = store.remove()
            let after = store.load()
            let ok = clean && wrote && back == .found(settledLedger) && removed && after == .missing
            let detail: String
            if !clean || !removed { detail = "Deneme kaydı silinemedi." }
            else if !wrote { detail = "Keychain yazmayı kabul etmedi." }
            else if back == .failed || after == .failed { detail = "Keychain okunamadı." }
            else if back != .found(settledLedger) { detail = "Okunan kayıt yazılanla aynı değil." }
            else if after != .missing { detail = "Silinen kayıt hâlâ okunuyor." }
            else { detail = "Ayrı deneme kaydı yazıldı, aynen okundu, silindi ve yokluğu doğrulandı. Gerçek defter ve anahtar değişmedi." }
            add("Anahtar kasası (Keychain)", ok, detail)
        } else {
            steps.append(.init(id: steps.count + 1, title: "Anahtar kasası (Keychain)", outcome: .notRun,
                               detail: "Yalnız cihazda çalışır."))
        }
        return steps
    }



    static func webReply(model: CoachModel, paused: Bool) -> Data {
        let search = #"{"type":"server_tool_use","id":"srvtoolu_deneme","name":"web_search","input":{"query":"DENEME"}},"#
            + #"{"type":"web_search_tool_result","tool_use_id":"srvtoolu_deneme","content":[{"type":"web_search_result","#
            + #""url":"https://example.org/deneme","title":"DENEME kaynağı","encrypted_content":"REVORU1F","page_age":null}]}"#
        let cited = #"{"type":"text","text":"DENEME: sentetik kaynağa göre cevap.","citations":[{"type":"web_search_result_location","#
            + #""url":"https://example.org/deneme","title":"DENEME kaynağı","encrypted_index":"REVORU1F","cited_text":"DENEME"}]}"#
        return Data("""
        {"id":"msg_deneme_web","type":"message","role":"assistant","model":"\(model.rawValue)",
         "stop_reason":"\(paused ? "pause_turn" : "end_turn")","content":[\(paused ? search : cited)],
         "usage":{"input_tokens":4000,"output_tokens":300,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,
                  "server_tool_use":{"web_search_requests":1,"web_fetch_requests":0}}}
        """.utf8)
    }

    static func reply(model: CoachModel) -> Data {
        let answer = #"{\"reply\":\"DENEME cevabı: bugün kısa bir mola ver.\",\"suggestions\":[],\"meals\":[]}"#
        return Data("""
        {"id":"msg_deneme","type":"message","role":"assistant","model":"\(model.rawValue)","stop_reason":"end_turn",
         "content":[{"type":"text","text":"\(answer)"}],
         "usage":{"input_tokens":1000,"output_tokens":300,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}
        """.utf8)
    }
}


final class SaveLog: @unchecked Sendable {
    enum Event: Equatable { case saved(pending: Bool), sent }
    private let lock = NSLock()
    private var list: [Event] = []
    private var first: AIBudgetLedger?
    var events: [Event] { lock.lock(); defer { lock.unlock() }; return list }

    var firstSaved: AIBudgetLedger? { lock.lock(); defer { lock.unlock() }; return first }
    func saved(_ ledger: AIBudgetLedger) {
        lock.lock(); if first == nil { first = ledger }; lock.unlock()
        append(.saved(pending: ledger.entries.contains { $0.state == .pending }))
    }
    func append(_ e: Event) { lock.lock(); list.append(e); lock.unlock() }
}


final class ScriptedTransport: AITransport, @unchecked Sendable {
    private let lock = NSLock()
    private var script: [AITransportResult]
    private var count = 0
    private let log: SaveLog?
    init(_ script: [AITransportResult], log: SaveLog? = nil) { self.script = script; self.log = log }
    var sends: Int { lock.lock(); defer { lock.unlock() }; return count }
    func serverDate(headers: [(String, String)]) async -> Date? { AIRehearsal.clock }
    func send(body: Data, headers: [(String, String)]) async -> AITransportResult {
        log?.append(.sent)
        return next()
    }
    private func next() -> AITransportResult {
        lock.lock(); defer { lock.unlock() }
        count += 1
        return script.isEmpty ? .lost : script.removeFirst()
    }
}




public final class AIRehearsalFlowTransport: AITransport, @unchecked Sendable {
    public enum Behavior: String, CaseIterable, Sendable {

        case answer

        case lost

        case hang
    }

    private let lock = NSLock()
    private var behaviorValue: Behavior = .answer
    private var count = 0

    public init() {}

    public var behavior: Behavior {
        get { lock.lock(); defer { lock.unlock() }; return behaviorValue }
        set { lock.lock(); behaviorValue = newValue; lock.unlock() }
    }


    public var sends: Int { lock.lock(); defer { lock.unlock() }; return count }

    public func serverDate(headers: [(String, String)]) async -> Date? { Date() }

    public func send(body: Data, headers: [(String, String)]) async -> AITransportResult {
        let current = take()
        switch current {
        case .answer:
            let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
            let model = (json?["model"] as? String).flatMap(CoachModel.init(rawValue:)) ?? .sonnet

            if json?["tools"] != nil {
                return .response(status: 200, data: AIRehearsal.webReply(model: model, paused: false), serverDate: Date())
            }
            return .response(status: 200, data: AIRehearsal.reply(model: model), serverDate: Date())
        case .lost:
            return .lost
        case .hang:
            try? await Task.sleep(nanoseconds: 3_600_000_000_000)
            return .lost
        }
    }

    private func take() -> Behavior {
        lock.lock(); defer { lock.unlock() }
        count += 1
        return behaviorValue
    }
}
