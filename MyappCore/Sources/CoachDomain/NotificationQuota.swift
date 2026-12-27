import Foundation
import SharedKernel



public struct ReminderKey: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public static func < (lhs: ReminderKey, rhs: ReminderKey) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var description: String { rawValue }
}


public struct NotificationDeviceID: Hashable, Comparable, Sendable {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public static func < (lhs: NotificationDeviceID, rhs: NotificationDeviceID) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum ReminderCategory: Hashable, Sendable {
    case plan
    case coachSuggestion
    case aiSuggestion
    case measurement




    case userInitiated(origin: NotificationDeviceID)

    public var countsTowardLimit: Bool {
        if case .userInitiated = self { return false }
        return true
    }
}

public struct ReminderRequest: Hashable, Sendable {
    public let key: ReminderKey
    public let category: ReminderCategory
    public let fireAt: Date

    public let priority: Int




    public let contentDigest: String?

    public init(key: ReminderKey, category: ReminderCategory, fireAt: Date, priority: Int,
                contentDigest: String? = nil) {
        self.key = key
        self.category = category
        self.fireAt = fireAt
        self.priority = priority
        self.contentDigest = contentDigest
    }
}


public struct PendingReminder: Hashable, Sendable {
    public let key: ReminderKey
    public let category: ReminderCategory
    public let fireAt: Date

    public let contentDigest: String?

    public init(key: ReminderKey, category: ReminderCategory, fireAt: Date, contentDigest: String? = nil) {
        self.key = key
        self.category = category
        self.fireAt = fireAt
        self.contentDigest = contentDigest
    }
}






public enum ReminderContent {
    public static func digest(title: String, body: String, category: String, extra: String = "") -> String {

        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in [title, body, category, extra].joined(separator: "\u{1F}").utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: max(0, 16 - hex.count)) + hex
    }
}




public struct DeliveredReminder: Hashable, Sendable {
    public let deliveryID: String
    public let key: ReminderKey
    public let category: ReminderCategory
    public let deliveredAt: Date

    public init(deliveryID: String, key: ReminderKey, category: ReminderCategory, deliveredAt: Date) {
        self.deliveryID = deliveryID
        self.key = key
        self.category = category
        self.deliveredAt = deliveredAt
    }
}



public enum NotificationRole: Hashable, Sendable {
    case authority
    case follower
}

public enum QuietHoursError: Error, Equatable, Sendable {
    case invalidMinute
    case emptyRange
}


public struct QuietHours: Hashable, Sendable {
    public let startMinute: Int
    public let endMinute: Int

    public init(startMinute: Int, endMinute: Int) throws {
        guard (0..<1440).contains(startMinute), (0..<1440).contains(endMinute) else {
            throw QuietHoursError.invalidMinute
        }
        guard startMinute != endMinute else { throw QuietHoursError.emptyRange }
        self.startMinute = startMinute
        self.endMinute = endMinute
    }

    public func contains(minuteOfDay minute: Int) -> Bool {
        if startMinute < endMinute {
            return minute >= startMinute && minute < endMinute
        }
        return minute >= startMinute || minute < endMinute
    }
}

public enum NotificationPolicyError: Error, Equatable, Sendable {
    case negativeLimit
    case invalidNow
}

public struct NotificationPolicy: Sendable {
    public let dailyLimit: Int
    public let quietHours: QuietHours?

    public let protectedDays: Set<LocalDay>
    public let measurementRemindersEnabled: Bool

    public let timeZone: TimeZone

    public init(dailyLimit: Int = 4,
                quietHours: QuietHours? = nil,
                protectedDays: Set<LocalDay> = [],
                measurementRemindersEnabled: Bool = true,
                timeZone: TimeZone) throws {
        guard dailyLimit >= 0 else { throw NotificationPolicyError.negativeLimit }
        self.dailyLimit = dailyLimit
        self.quietHours = quietHours
        self.protectedDays = protectedDays
        self.measurementRemindersEnabled = measurementRemindersEnabled
        self.timeZone = timeZone
    }
}

public enum ReminderSkipReason: Hashable, Sendable {
    case dailyLimitReached
    case quietHours
    case protectedDay
    case measurementRemindersOff
    case notAuthorityDevice
    case inPast
    case alreadyDelivered
    case invalidTime

    case otherOriginDevice

    case conflictingRequest
}



public struct ReminderPlan: Equatable, Sendable {
    public let schedule: [ReminderRequest]
    public let keep: [ReminderKey]
    public let cancel: [ReminderKey]
    public let skipped: [ReminderKey: ReminderSkipReason]
}





public enum NotificationQuota {
    public static func plan(requests: [ReminderRequest],
                            pending: [PendingReminder],
                            delivered: [DeliveredReminder],
                            now: Date,
                            policy: NotificationPolicy,
                            device: NotificationDeviceID,
                            role: NotificationRole) throws -> ReminderPlan {
        guard now.timeIntervalSinceReferenceDate.isFinite else { throw NotificationPolicyError.invalidNow }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = policy.timeZone

        func localDay(_ date: Date) -> LocalDay? {
            try? LocalDay(containing: date, in: policy.timeZone)
        }

        var skipped: [ReminderKey: ReminderSkipReason] = [:]



        var unique: [ReminderKey: ReminderRequest] = [:]
        var conflicting = Set<ReminderKey>()
        for request in requests {
            if let existing = unique[request.key], existing != request { conflicting.insert(request.key) }
            unique[request.key] = unique[request.key] ?? request
        }
        for key in conflicting {
            unique[key] = nil
            skipped[key] = .conflictingRequest
        }

        let deliveredKeys = Set(delivered.map(\.key))
        var usedPerDay: [LocalDay: Set<String>] = [:]
        for item in delivered where item.category.countsTowardLimit {
            guard let day = localDay(item.deliveredAt) else { continue }
            usedPerDay[day, default: []].insert("d:" + item.deliveryID)
        }

        var accepted: [ReminderRequest] = []

        for request in unique.values.sorted(by: Self.ranksBefore) {
            guard request.fireAt.timeIntervalSinceReferenceDate.isFinite, let day = localDay(request.fireAt) else {
                skipped[request.key] = .invalidTime
                continue
            }
            if deliveredKeys.contains(request.key) {
                skipped[request.key] = .alreadyDelivered
                continue
            }
            if request.fireAt < now {
                skipped[request.key] = .inPast
                continue
            }
            switch request.category {
            case .userInitiated(let origin):
                if origin != device {
                    skipped[request.key] = .otherOriginDevice
                    continue
                }
            default:
                if role == .follower {
                    skipped[request.key] = .notAuthorityDevice
                    continue
                }
            }
            if request.category == .measurement && !policy.measurementRemindersEnabled {
                skipped[request.key] = .measurementRemindersOff
                continue
            }
            if policy.protectedDays.contains(day) {
                skipped[request.key] = .protectedDay
                continue
            }
            if let quiet = policy.quietHours {
                let parts = calendar.dateComponents([.hour, .minute], from: request.fireAt)
                if quiet.contains(minuteOfDay: (parts.hour ?? 0) * 60 + (parts.minute ?? 0)) {
                    skipped[request.key] = .quietHours
                    continue
                }
            }
            if request.category.countsTowardLimit {
                if usedPerDay[day, default: []].count >= policy.dailyLimit {
                    skipped[request.key] = .dailyLimitReached
                    continue
                }
                usedPerDay[day, default: []].insert("k:" + request.key.rawValue)
            }
            accepted.append(request)
        }

        let pendingByKey = Dictionary(pending.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let acceptedKeys = Set(accepted.map(\.key))
        var schedule: [ReminderRequest] = []
        var keep: [ReminderKey] = []
        var cancel = Set(pendingByKey.keys.filter { !acceptedKeys.contains($0) })
        for request in accepted {
            if let existing = pendingByKey[request.key] {
                if existing.fireAt == request.fireAt && existing.category == request.category
                    && existing.contentDigest == request.contentDigest {
                    keep.append(request.key)
                    continue
                }
                cancel.insert(request.key)
            }
            schedule.append(request)
        }

        return ReminderPlan(schedule: schedule.sorted { ($0.fireAt, $0.key) < ($1.fireAt, $1.key) },
                            keep: keep.sorted(),
                            cancel: cancel.sorted(),
                            skipped: skipped)
    }



    static func ranksBefore(_ lhs: ReminderRequest, _ rhs: ReminderRequest) -> Bool {
        if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
        if lhs.fireAt != rhs.fireAt { return lhs.fireAt < rhs.fireAt }
        return lhs.key < rhs.key
    }
}





public enum NotificationLimitSetting {

    public static let unlimited = -1

    public static let oldDefault = 4

    public static let safetyCap = 40




    public static func migrated(stored: Int?) -> Int {
        guard let stored, stored != oldDefault else { return unlimited }
        return stored
    }




    public static func effectiveLimit(stored: Int) -> Int {
        stored < 0 ? safetyCap : min(stored, safetyCap)
    }
}
