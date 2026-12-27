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

extension Notification.Name {



    static let coachSettingsChanged = Notification.Name("coach.settingsChanged")
}


extension CoachCommandRunner {
    func runSettings(_ c: CoachCommand) -> String? {
        switch c.kind {
        case .setWakeWindow:
            guard var s = today.state?.settings, let start = CoachCommand.minute(c.start),
                  let end = CoachCommand.dayMinute(c.end, night: true) else { return "Plan ayarları okunamadı." }
            s.windowStart = start
            s.windowEnd = end
            return saveSettings(s, todayFixed: today.fixedBlocks)
        case .addFixedBlock:
            guard var s = today.state?.settings, let title = c.cleanTitle, let start = CoachCommand.minute(c.start),
                  let end = CoachCommand.minute(c.end) else { return "Plan ayarları okunamadı." }
            let block = CoachPilotState.BlockRecord(id: UUID(), title: title, kind: .fixedObligation, start: start, end: end,
                                                    weekdays: c.weekdays("days"))
            var todayFixed = today.fixedBlocks
            if c.string("scope") == "hergun" { s.everyDay.append(block) } else { todayFixed.append(block) }
            return saveSettings(s, todayFixed: todayFixed)
        case .removeFixedBlock:
            guard var s = today.state?.settings, let title = c.cleanTitle else { return "Plan ayarları okunamadı." }
            var todayFixed = today.fixedBlocks
            let scope = c.string("scope")
            let inEveryDay = scope == "bugun" ? [] : s.everyDay.filter { Self.same($0.title, title) }
            let inToday = scope == "hergun" ? [] : todayFixed.filter { Self.same($0.title, title) }
            guard inEveryDay.count + inToday.count == 1 else {
                return inEveryDay.isEmpty && inToday.isEmpty ? "Sabit zamanlarda \"\(title)\" yok."
                    : "Sabit zamanlarda birden çok \"\(title)\" var; elle seç."
            }
            s.everyDay.removeAll { $0.id == inEveryDay.first?.id }
            todayFixed.removeAll { $0.id == inToday.first?.id }
            return saveSettings(s, todayFixed: todayFixed)
        case .setTimeRules:
            guard var s = today.state?.settings else { return "Plan ayarları okunamadı." }


            var r = s.timeRules ?? { var d = TimeRules.ownerDefault; d.enabled = false; return d }()
            if let on = c.bool("on") { r.enabled = on }
            if let m = c.int("wakeBuffer") { r.wakeBufferMinutes = m }
            if let m = CoachCommand.minute(c.string("morningEnd")) { r.morningEnd = m }
            if let m = CoachCommand.minute(c.string("drumsStart")) { r.drumsStart = m }
            if let m = CoachCommand.minute(c.string("drumsEnd")) { r.drumsEnd = m }
            if let m = CoachCommand.minute(c.string("dinnerStart")) { r.dinnerStart = m }
            if let m = c.int("dinnerMinutes") { r.dinnerMinutes = m }
            s.timeRules = r
            return saveSettings(s, todayFixed: today.fixedBlocks)
        case .setNotifications:
            let d = UserDefaults.standard
            NotificationCoordinator.migrateLimitIfNeeded()
            var keys: [String] = []
            func put(_ value: Any, _ key: String) { d.set(value, forKey: key); keys.append(key) }
            if let on = c.bool("on") { put(on, NotificationSwitch.key) }
            if let b = c.bool("motivation") { put(b, DailyNotifier.motivationKey) }
            if let b = c.bool("nightQuiz") { put(b, DailyNotifier.nightQuizKey) }
            if let b = c.bool("eveningDetails") { put(b, DailyNotifier.detailsKey) }
            if let n = c.int("limit") { put(n < 0 ? NotificationCoordinator.unlimited : n, NotificationCoordinator.limitKey) }
            if let m = CoachCommand.minute(c.string("quietStart")) { put(m, NotificationCoordinator.quietStartKey) }
            if let m = CoachCommand.minute(c.string("quietEnd")) { put(m, NotificationCoordinator.quietEndKey) }
            NotificationCenter.default.post(name: .coachSettingsChanged, object: nil, userInfo: ["keys": keys])
            return nil
        case .setLifeCard:
            let kinds: [String: LifeCardKind] = ["takvim": .calendar, "spor": .training, "bateri": .drums,
                                                 "beslenme": .nutrition, "su": .water, "kilovebel": .body,
                                                 "hatirlaticilar": .reminders, "protein": .protein, "kilografigi": .weightChart]
            guard let kind = c.string("card").flatMap({ kinds[$0] }) else { return "Kart anlaşılamadı." }
            var layout = LifeLayout.load().normalized()
            guard var index = layout.cards.firstIndex(where: { $0.kind == kind }) else { return "Kart bulunamadı." }
            if let v = c.bool("visible") { layout.cards[index].visible = v }
            let sizes: [String: LifeCardSize] = ["kucuk": .small, "orta": .medium, "buyuk": .large]
            if let size = c.string("size").flatMap({ sizes[$0] }) { layout.cards[index].size = size }
            if let p = c.int("position") {
                let card = layout.cards.remove(at: index)
                index = min(max(p - 1, 0), layout.cards.count)
                layout.cards.insert(card, at: index)
            }
            layout.save()
            NotificationCenter.default.post(name: .coachSettingsChanged, object: nil,
                                            userInfo: ["keys": [LifeLayout.key]])
            return nil
        case .deleteChat:
            guard let coach, let title = c.title else { return "Koç burada açık değil." }
            let others = coach.chats.conversations.filter { $0.id != coach.chats.currentID }
            switch Self.one(others, named: title, { $0.title }, where: "Sohbetler'de (açık sohbet dışında)") {
            case .success(let chat):
                guard coach.canSwitchChats else { return "Şu an silinemez; cevap gelince tekrar dene." }
                coach.deleteChat(chat.id)
                return coach.chats.conversations.contains { $0.id == chat.id } ? "Sohbet silinemedi." : nil
            case .failure(let f): return f.text
            }
        default:
            return "Bu işlem bu sürümde yapılamıyor."
        }
    }

    private func saveSettings(_ s: CoachPilotState.Settings, todayFixed: [CoachPilotState.BlockRecord]) -> String? {
        today.message = nil
        today.saveSettings(s, todayFixed: todayFixed)
        return today.message
    }
}
