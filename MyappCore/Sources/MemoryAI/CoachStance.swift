import Foundation
import SharedKernel




public enum CoachStance {
    static func folded(_ text: String) -> String {
        let lower = text.lowercased(with: Locale(identifier: "tr_TR"))
        let plain = lower.decomposedStringWithCanonicalMapping.unicodeScalars
            .filter { $0.properties.generalCategory != .nonspacingMark }.map { $0 == "ı" ? "i" : Character($0) }
        return String(plain).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
}



public struct CoachOutbox: Codable, Equatable, Sendable {
    public enum Phase: String, Codable, Sendable { case waiting, sending, failed }
    public enum Delivery: String, Codable, Sendable { case chat, lesson, webLesson }
    public struct Item: Codable, Equatable, Sendable, Identifiable {
        public let id: UUID
        public let text: String

        public let chat: UUID?
        public var phase: Phase
        public var reason: String?


        public var mayHaveArrived: Bool?
        public var enqueuedAt: Date?
        public var readOnlyAtEnqueue: Bool?

        public var learningPaused: Bool?

        public var exitsTrial: Bool?

        public var modeSuperseded: Bool?
        public var delivery: Delivery?

        public var planDay: String?

        public var previewOnly: Bool?
        public var attemptID: UUID?


        public var selfStart: Bool?



        public var composedDay: String?
        public var composedZone: String?



        public var composedOffset: Int?




        public func isStillItsDay(now: Date, zone: TimeZone) -> Bool {
            guard let composedDay, let composedOffset, zone.secondsFromGMT(for: now) == composedOffset,
                  let day = try? LocalDay(planningDayContaining: now, in: zone) else { return false }
            return day.description == composedDay
        }
    }

    public private(set) var items: [Item] = []

    public private(set) var handled: [UUID] = []
    public static let limit = 20

    public init() {}




    public func hasLeftItsDay(_ id: UUID, now: Date = Date(), zone: TimeZone = .current) -> Bool {
        guard let row = items.first(where: { $0.id == id }) else { return false }
        return !row.isStillItsDay(now: now, zone: zone)
    }


    public var isConsistent: Bool {
        let ids = Set(items.map(\.id))
        return items.count <= Self.limit && ids.count == items.count
            && handled.count <= 200 && ids.isDisjoint(with: handled)
            && items.filter { $0.phase == .sending }.count <= 1
            && items.allSatisfy { item in
                !item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && (item.phase == .sending || item.previewOnly != true)
                    && (item.phase != .waiting || (item.mayHaveArrived != true && item.reason == nil))
            }
    }


    @discardableResult
    public mutating func add(_ text: String, id: UUID, chat: UUID?, readOnly: Bool = false, delivery: Delivery = .chat, exitsTrial: Bool = false, learningPaused: Bool = false, planDay: String? = nil, selfStart: Bool = false, now: Date = Date(), zone: TimeZone = .current) -> Bool {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, items.count < Self.limit, !handled.contains(id), !items.contains(where: { $0.id == id }),
              let composed = try? LocalDay(planningDayContaining: now, in: zone) else { return false }
        if let planDay {
            guard delivery == .chat, composed.description == planDay else { return false }
        }
        items.append(Item(id: id, text: clean, chat: chat, phase: .waiting, enqueuedAt: now, readOnlyAtEnqueue: readOnly, learningPaused: learningPaused ? true : nil, exitsTrial: exitsTrial ? true : nil, delivery: delivery, planDay: planDay, selfStart: selfStart ? true : nil, composedDay: composed.description, composedZone: zone.identifier, composedOffset: zone.secondsFromGMT(for: now)))
        return true
    }



    public func queueNotice(for chat: UUID, isCurrent: Bool = false) -> String? {
        let rows = items.filter { $0.chat == chat }
        guard let first = rows.first else { return nil }
        let count = "\(rows.count) mesaj sırada"
        switch first.phase {
        case .waiting: return count + (isCurrent ? " · Gönderim bekliyor" : " · Gönderim için sohbeti aç")
        case .failed: return count + (first.mayHaveArrived == true
            ? " · Cevabı gelmeyen mesaj var" : " · İlk mesajı kontrol et")
        case .sending: return count + (first.previewOnly == true ? " · Onay bekliyor" : " · Gönderiliyor")
        }
    }







    @discardableResult
    public mutating func closeFailedSelfStart(aheadOf chat: UUID?) -> Bool {
        let rows = items.filter { $0.chat == chat }
        guard rows.count > 1, rows[0].selfStart == true, rows[0].phase == .failed,
              rows[1].selfStart != true, rows[1].phase == .waiting else { return false }
        return cancel(rows[0].id)
    }



    public mutating func takeNext(chat: UUID?, awaitingApproval: Bool = false, now: Date = Date(), zone: TimeZone = .current) -> Item? {
        guard !items.contains(where: { $0.phase == .sending }),
              let i = items.firstIndex(where: { $0.chat == chat }), items[i].phase == .waiting else { return nil }
        guard items[i].delivery != nil else {
            items[i].phase = .failed
            items[i].reason = "Eski mesajın gönderim modu bilinmiyor. Modu kontrol edip tekrar dene."
            return nil
        }
        guard let queued = items[i].enqueuedAt, now >= queued,
              now.timeIntervalSince(queued) <= 900,
              items[i].isStillItsDay(now: now, zone: zone),
              items[i].planDay.map({ $0 == items[i].composedDay && items[i].delivery == .chat }) ?? true else {
            items[i].phase = .failed
            if let queued = items[i].enqueuedAt, now >= queued, now.timeIntervalSince(queued) <= 900,
               items[i].composedDay == nil || items[i].composedOffset == nil {
                items[i].reason = "Bu mesaj güncellemeden önce yazılmış, hangi gün için yazıldığı kayıtlı değil. Hâlâ göndermek istiyorsan tekrar dene."
            } else if let queued = items[i].enqueuedAt, now >= queued, now.timeIntervalSince(queued) <= 900,
                      let was = items[i].composedOffset, was != zone.secondsFromGMT(for: now) {
                items[i].reason = "Mesajı yazdıktan sonra saat dilimi değişti. İçindeki \"bugün\" başka güne düşebilir. Hâlâ göndermek istiyorsan tekrar dene."
            } else if let sent = items[i].enqueuedAt, (901...86_400).contains(now.timeIntervalSince(sent)) {
                let elapsed = Int(now.timeIntervalSince(sent) / 60)
                items[i].reason = "Mesajın \(elapsed) dakikadır bekliyor. Hâlâ göndermek istiyorsan tekrar dene."
            } else {
                items[i].reason = "Bekleme süresi doldu veya gün değişti. Hâlâ göndermek istiyorsan tekrar dene."
            }
            return nil
        }
        items[i].phase = .sending
        items[i].attemptID = UUID()
        items[i].previewOnly = awaitingApproval ? true : nil
        return items[i]
    }



    public mutating func approvePreview(_ id: UUID) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].phase == .sending,
              items[i].previewOnly == true else { return false }
        items[i].previewOnly = nil
        return true
    }

    public mutating func endTrial(in chat: UUID?) {
        for i in items.indices where items[i].chat == chat {
            items[i].modeSuperseded = true
        }
    }


    @discardableResult
    public mutating func cancel(_ id: UUID) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].phase != .sending else { return false }
        if items[i].exitsTrial == true {

            let chat = items[i].chat
            for j in items.indices where j > i && items[j].chat == chat {
                if items[i].modeSuperseded == true && items[j].modeSuperseded != true { break }
                if items[j].delivery != .webLesson,
                   !CoachReadOnlySession.next(current: true, ownerText: items[j].text) {
                    items[j].exitsTrial = true
                    break
                }
                items[j].readOnlyAtEnqueue = true
            }
        }
        remember(id); items.remove(at: i)
        return true
    }

    public mutating func finish(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        remember(id); items.remove(at: i)
    }



    public mutating func fail(_ id: UUID, reason: String, mayHaveArrived: Bool) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }


        if items[i].phase == .failed, items[i].mayHaveArrived == true, !mayHaveArrived { return }
        items[i].previewOnly = nil
        items[i].phase = .failed; items[i].reason = reason
        items[i].mayHaveArrived = mayHaveArrived ? true : nil
    }





    @discardableResult
    public mutating func retry(_ id: UUID, knowing: Bool = false, legacyDelivery: Delivery = .chat, now: Date = Date(), zone: TimeZone = .current, renew: Bool = true) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].phase == .failed,
              knowing || items[i].mayHaveArrived != true else { return false }



        guard items[i].selfStart != true else { return false }
        guard let today = try? LocalDay(planningDayContaining: now, in: zone) else { return false }
        if let planDay = items[i].planDay {
            guard today.description == planDay, items[i].delivery == .chat else {
                items[i].reason = "Bu taslak başka bir gün için yazılmış. Metni kopyalayıp yeni tarihle düzenle."
                return false
            }
        }
        if items[i].delivery == nil { items[i].delivery = legacyDelivery }
        items[i].enqueuedAt = now
        if renew {
            items[i].composedDay = today.description; items[i].composedZone = zone.identifier
            items[i].composedOffset = zone.secondsFromGMT(for: now)
        }
        items[i].previewOnly = nil
        items[i].attemptID = nil
        items[i].phase = .waiting; items[i].reason = nil; items[i].mayHaveArrived = nil
        return true
    }



    public mutating func restored() {
        for i in items.indices where items[i].phase == .sending {
            items[i].phase = .failed
            if items[i].previewOnly == true && items[i].mayHaveArrived != true {
                items[i].reason = "Önizleme kapandı. Mesaj gönderilmedi."
                items[i].mayHaveArrived = nil
            } else {
                items[i].reason = "Gönderilirken uygulama kapandı; gitmiş olabilir."
                items[i].mayHaveArrived = true
            }
            items[i].previewOnly = nil
        }
    }

    private mutating func remember(_ id: UUID) { handled = Array((handled + [id]).suffix(200)) }
}



public struct CoachDraftHandoff: Sendable {
    public private(set) var waitingFor: UUID?
    public init() {}

    public private(set) var messageID: UUID?
    public private(set) var attempt: UUID?
    @discardableResult
    public mutating func begin(_ id: UUID, message: UUID) -> UUID {
        let token = UUID()
        attempt = token
        waitingFor = id
        messageID = message
        return token
    }
    public mutating func clear() { waitingFor = nil; messageID = nil; attempt = nil }

    @discardableResult
    public mutating func finish(_ id: UUID) -> Bool {
        guard waitingFor == id else { return false }
        clear()
        return true
    }
}
