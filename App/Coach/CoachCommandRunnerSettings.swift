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


    func fixedRemovalTarget(_ c: CoachCommand) -> (scope: String, day: LocalDay?, block: CoachPilotState.BlockRecord)? {
        guard let current = today.day, let state = today.state,
              let command = c.checked(today: current), let title = command.cleanTitle,
              let scope = command.string("scope") else { return nil }
        if scope == "hergun" {
            let matches = state.settings.everyDay.filter { Self.same($0.title, title) }
            guard matches.count == 1, let block = matches.first else { return nil }
            return (scope, nil, block)
        }
        let selected: LocalDay? = scope == "bugun" ? current : CoachCommand.day(command.date)
        guard let target = selected else { return nil }
        let matches = state.fixedBlocks(on: target).filter {
            Self.same($0.title, title) && state.fixedMark($0.id, on: target) == nil
        }
        guard matches.count == 1, let block = matches.first else { return nil }
        return (scope, target, block)
    }

    func fixedRemovalStamp(_ c: CoachCommand) -> String? {
        guard let target = fixedRemovalTarget(c) else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(target.block) else { return nil }
        return target.scope + "|" + (target.day?.description ?? "-") + "|" + data.base64EncodedString()
    }

    func runSettings(_ c: CoachCommand, fixedExpected: String? = nil, requireFixedTarget: Bool = false) -> String? {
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
            guard let askedOn = today.day, today.confirmed(), today.day == askedOn,
                  let checked = c.checked(today: askedOn), let title = checked.cleanTitle,
                  let scope = checked.string("scope") else { return "Tarih ya da kaldırma kapsamı belirsiz; hiçbir şey değiştirilmedi." }
            if requireFixedTarget && (fixedExpected == nil || fixedRemovalStamp(checked) != fixedExpected) {
                return "Sabit zaman değişti ya da doğrulanamadı. Kaldırmadım. Yeniden kontrol et."
            }
            let expectedBlock = fixedRemovalTarget(checked)?.block
            if scope != "hergun" {
                let selected: LocalDay? = scope == "bugun" ? askedOn : CoachCommand.day(checked.date)
                guard let target = selected else { return "Hangi tarihteki sabit zamanı kaldıralım?" }
                var result: CoachPilotState.FixedOccurrenceRemoval = .unchanged
                let saved = today.perform { state, current in
                    guard current == askedOn, target >= current, target.days(since: current) <= 365 else {
                        throw CoachPilotError.dayChanged
                    }
                    result = state.removeFixedOccurrence(named: title, on: target, expected: expectedBlock, operationID: TodayScreenModel.newOperation())
                    return result == .changed
                }
                guard saved else { return today.message ?? "Sabit zaman kaldırılamadı." }
                switch result {
                case .changed:
                    today.syncPlanNotifications(askPermission: false)
                    return nil
                case .missing: return "\(target.description) tarihinde bu adla açık bir sabit zaman yok."
                case .ambiguous: return "\(target.description) tarihinde birden çok eşleşme var. Saatini seç."
                case .unchanged: return "Sabit zaman değişti ya da işlem zaten uygulanmış; yeni kayıt yazılmadı."
                }
            }

            guard let settings = today.state?.settings else { return "Plan ayarları okunamadı." }
            let matches = settings.everyDay.filter { Self.same($0.title, title) }
            guard matches.count == 1, let block = matches.first else {
                return matches.isEmpty ? "Haftalık programda bu adla bir sabit zaman yok." : "Birden çok eşleşme var. Saatini seç."
            }
            var written = false
            let saved = today.perform { state, current in
                guard current == askedOn, state.settings.everyDay.filter({ Self.same($0.title, title) }) == [block] else {
                    throw CoachPilotError.stalePreview
                }
                var latest = state.settings
                latest.everyDay.removeAll { $0.id == block.id }
                written = try state.updateSettings(latest, operationID: TodayScreenModel.newOperation())
                return written
            }
            guard saved && written else { return today.message ?? "Sabit zaman değişmedi." }
            today.syncPlanNotifications(askPermission: false)
            return nil
        case .setTimeRules:
            guard var s = today.state?.settings else { return "Plan ayarları okunamadı." }


            var r = s.timeRules ?? { var d = TimeRules.ownerDefault; d.enabled = false; return d }()
            if let on = c.bool("on") { r.enabled = on }
            if let m = c.int("wakeBuffer") { r.wakeBufferMinutes = m }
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
            if let n = c.int("planLead") { put(n, NotificationCoordinator.planLeadKey) }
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
