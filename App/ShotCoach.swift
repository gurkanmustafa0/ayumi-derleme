#if AYUMI_SHOTS
import Foundation
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif






struct ShotCoach: AITransport {
    static var isOn: Bool { ProcessInfo.processInfo.environment["AYUMI_SHOT"] == "akis" }

    func serverDate(headers: [(String, String)]) async -> Date? { Date() }
    func send(body: Data, headers: [(String, String)]) async -> AITransportResult {
        await send(body: body, headers: headers, onText: { _ in })
    }
    func send(body: Data, headers: [(String, String)], onText: @escaping @Sendable (String) -> Void) async -> AITransportResult {
        guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let model = json["model"] as? String,
              let messages = json["messages"] as? [[String: Any]],
              let last = messages.last(where: { $0["role"] as? String == "user" })?["content"] else { return .lost }
        let said = (last as? String) ?? ((last as? [[String: Any]])?.compactMap { $0["text"] as? String }.last ?? "")
        let answer = Self.answer(to: said, today: (try? LocalDay(planningDayContaining: Date(), in: .current)))

        try? await Task.sleep(nanoseconds: 1_200_000_000)


        if said.contains("başta kes") { return .lost }
        if said.contains("yarıda kes") {
            onText(#"{"decision":"plan","reply":"Yarım kalan örnek"#)
            try? await Task.sleep(nanoseconds: 300_000_000)
            return .lost
        }
        onText(answer)
        let reply: [String: Any] = ["id": "ornek", "type": "message", "role": "assistant", "model": model, "stop_reason": "end_turn",
                                    "content": [["type": "text", "text": answer]],
                                    "usage": ["input_tokens": 1000, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 0, "output_tokens": 300]]
        guard let data = try? JSONSerialization.data(withJSONObject: reply) else { return .lost }
        return .response(status: 200, data: data, serverDate: Date())
    }


    static func answer(to said: String, today: LocalDay?) -> String {
        func day(_ minutes: Int, _ edit: (inout DayIntent) -> Void = { _ in }) -> DayIntent {
            var d = DayIntent(tasks: [.init(title: "Fizyo", minutes: minutes, area: "tus", start: "14:17")])
            d.whole = true
            edit(&d)
            return d
        }




        func fixed(_ title: String, scope: String) -> String {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .current
            let p = calendar.dateComponents([.hour, .minute], from: Date())
            let now = (p.hour ?? 12) * 60 + (p.minute ?? 0)
            let start = max(0, min(now - 10, 22 * 60)), end = min(start + 60, 24 * 60 - 1)
            func clock(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }
            return text("Sabit saati yazıyorum.", commands: [["kind": "addFixedBlock", "args": [
                ["key": "title", "value": title], ["key": "start", "value": clock(start)], ["key": "end", "value": clock(end)],
                ["key": "scope", "value": scope]]]])
        }
        func unfixed(_ title: String, scope: String) -> String {
            text("Sabit saati kaldırıyorum.", commands: [["kind": "removeFixedBlock", "args": [
                ["key": "title", "value": title], ["key": "scope", "value": scope]]]])
        }
        if said.contains("Kursu bugünden kaldır") { return unfixed("Kurs", scope: "bugun") }
        if said.contains("kurs var, sabit") { return fixed("Kurs", scope: "bugun") }
        if said.contains("Nöbeti kalıcı kaldır") { return unfixed("Nöbet", scope: "hergun") }
        if said.contains("her gün nöbet") { return fixed("Nöbet", scope: "hergun") }


        if said.contains("takvimden sil") {
            return text("Siliyorum.", commands: [["kind": "removeEvent", "args": [
                ["key": "title", "value": "Doğum günü"], ["key": "date", "value": today?.description ?? ""]]]])
        }
        if said.contains("saatini değiştir") {
            return text("Saati değiştiriyorum.", commands: [["kind": "editEvent", "args": [
                ["key": "title", "value": "Doğum günü"], ["key": "date", "value": today?.description ?? ""],
                ["key": "start", "value": "21:00"], ["key": "end", "value": "23:00"]]]])
        }
        if said.contains("doğum günü") {
            return text("Takvime ekliyorum.", commands: [["kind": "addEvent", "args": [
                ["key": "title", "value": "Doğum günü"], ["key": "date", "value": today?.description ?? ""],
                ["key": "start", "value": "20:00"], ["key": "end", "value": "22:00"], ["key": "minutes", "value": 30]]]])
        }
        if said.contains("su içtim") {
            return text("Yazdım.", commands: [["kind": "addWater", "args": [["key": "amount", "value": 250]]]])
        }
        if said.contains("Yarın") { return text("Yarının planı.", day: day(53) { $0.tomorrow = true }) }
        if said.contains("spor yok") { return text("Sporsuz plan.", day: day(53) { $0.workout = "hayir" }) }

        if said.contains("40 dk") {
            return text("Kısalttım.", day: day(40) { $0.tasks.append(.init(title: "Antrenman", minutes: 75, area: "yasam", start: "16:00")) })
        }
        if said.contains("Fizyo 53 dk") { return text("Planı yazdım.", day: day(53)) }
        return text("Merhaba, buradayım.")
    }

    private static func text(_ reply: String, day: DayIntent? = nil, commands: [[String: Any]] = []) -> String {
        let plan = day.flatMap { try? JSONEncoder().encode($0) }.flatMap { try? JSONSerialization.jsonObject(with: $0) }
        let all: [String: Any] = ["decision": day != nil ? "plan" : commands.isEmpty ? "chat" : "mixed", "reply": reply, "suggestions": [],
                                  "meals": [], "day": plan ?? NSNull(), "remember": [], "commands": commands, "appIssues": [], "webSearch": NSNull()]
        return (try? JSONSerialization.data(withJSONObject: all)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

extension ShotCoach {


    @MainActor static func model() -> CoachScreenModel {
        guard isOn else { return CoachScreenModel() }
        UserDefaults.standard.set(CoachScreenModel.rehearsalSpec, forKey: CoachScreenModel.rehearsalSpecKey)
        for key in [CoachScreenModel.prepaidKey, CoachScreenModel.balanceKey, CoachScreenModel.rehearsalPassedKey, CoachScreenModel.approvalKey] {
            UserDefaults.standard.set(true, forKey: key)
        }


        UserDefaults.standard.set(ProcessInfo.processInfo.environment["AYUMI_SOR"] != "1", forKey: CoachScreenModel.autoRunKey)
        if CoachVault.apiKey() == nil { CoachVault.saveKey("sk-ant-" + "uydurma-anahtar-000") }
        if case .fresh = CoachVault.ledger() { _ = CoachVault.saveLedger(AIBudgetLedger()) }
        return CoachScreenModel(transport: ShotCoach())
    }



    static func vaultFile(_ account: String) -> URL? {
        isOn ? URL.applicationSupportDirectory.appendingPathComponent("ornek-" + account) : nil
    }
}
#endif
