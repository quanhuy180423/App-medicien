import Foundation

public enum Spacing: Hashable, Codable, Sendable {
    case warn(minHours: Double), off

    public static let standard = Spacing.warn(minHours: 4)
}

/// Quy tắc nhắc lại: số lần reo tính cả lần đầu.
public struct ReminderRule: Hashable, Codable, Sendable {
    public var interval: TimeInterval
    public var maxRings: Int

    public init(interval: TimeInterval, maxRings: Int) {
        self.interval = interval
        self.maxRings = maxRings
    }

    public static let standard = ReminderRule(interval: 600, maxRings: 3)
}

public struct MedPlan: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var startDay: DayStamp
    /// Số viên mỗi cữ; cữ có giá trị < 1 coi như không uống.
    public var doses: [Slot: Int]
    /// Số viên ban đầu cộng mọi lần mua thêm.
    public var totalPills: Int
    public var spacing: Spacing

    public init(id: UUID, startDay: DayStamp, doses: [Slot: Int], totalPills: Int, spacing: Spacing) {
        self.id = id
        self.startDay = startDay
        self.doses = doses
        self.totalPills = totalPills
        self.spacing = spacing
    }

    public var slots: Set<Slot> { Set(doses.filter { $0.value >= 1 }.keys) }

    public func pills(at slot: Slot) -> Int { max(doses[slot] ?? 0, 0) }

    /// Shim cho app tới khi Task 10 chuyển sang `doses`.
    public init(id: UUID, startDay: DayStamp, slots: Set<Slot>, pillsPerDose: Int, totalPills: Int, spacing: Spacing) {
        self.init(id: id, startDay: startDay, doses: Dictionary(uniqueKeysWithValues: slots.map { ($0, pillsPerDose) }),
                  totalPills: totalPills, spacing: spacing)
    }

    @available(*, deprecated, message: "Dùng pills(at:)")
    public var pillsPerDose: Int { doses.values.max() ?? 1 }
}

public struct Intake: Hashable, Sendable {
    public var medID: UUID
    public var key: DoseKey
    public var takenAt: Date
    public var pills: Int

    public init(medID: UUID, key: DoseKey, takenAt: Date, pills: Int) {
        self.medID = medID
        self.key = key
        self.takenAt = takenAt
        self.pills = pills
    }
}

public struct Snapshot: Sendable {
    public var meds: [MedPlan]
    public var intakes: [Intake]
    public var snoozes: [DoseKey: Date]
    public var skips: Set<DoseKey>
    public var times: SlotTimes
    public var calendar: Calendar
    public var reminder: ReminderRule

    public init(meds: [MedPlan], intakes: [Intake], snoozes: [DoseKey: Date], skips: Set<DoseKey> = [],
                times: SlotTimes, calendar: Calendar, reminder: ReminderRule = .standard) {
        self.meds = meds
        self.intakes = intakes
        self.snoozes = snoozes
        self.skips = skips
        self.times = times
        self.calendar = calendar
        self.reminder = reminder
    }

    static let maxScanDays = 3650

    public func remaining(_ med: MedPlan) -> Int {
        med.totalPills - intakes.lazy.filter { $0.medID == med.id }.reduce(0) { $0 + $1.pills }
    }

    /// Cữ cuối cùng mà số viên còn lại đủ uống, tính từ `now`; nil khi không còn liều nào.
    public func lastCoveredKey(_ med: MedPlan, now: Date) -> DoseKey? {
        var pills = remaining(med)
        let taken = Set(intakes.lazy.filter { $0.medID == med.id }.map(\.key))
        let today = DayStamp(now, calendar: calendar)
        var last: DoseKey?
        for offset in 0..<Self.maxScanDays {
            let day = today.adding(days: offset, calendar: calendar)
            guard day >= med.startDay else { continue }
            for slot in Slot.allCases where med.slots.contains(slot) {
                let k = DoseKey(day: day, slot: slot)
                guard k.cutoff(times: times, calendar: calendar) > now, !taken.contains(k) else { continue }
                guard pills >= med.pills(at: slot) else { return last }
                pills -= med.pills(at: slot)
                last = k
            }
        }
        return last
    }

    public func lastCoveredDay(_ med: MedPlan, now: Date) -> DayStamp? {
        lastCoveredKey(med, now: now)?.day
    }

    /// Số ngày từ hôm nay tới `lastCoveredDay`, tính cả hai đầu; 0 khi không còn liều nào.
    public func daysCovered(_ med: MedPlan, now: Date) -> Int {
        guard let end = lastCoveredDay(med, now: now) else { return 0 }
        return DayStamp(now, calendar: calendar).days(until: end, calendar: calendar) + 1
    }

    public func isScheduled(_ med: MedPlan, at key: DoseKey, now: Date) -> Bool {
        guard med.slots.contains(key.slot), key.day >= med.startDay else { return false }
        let mine = intakes.filter { $0.medID == med.id }
        if mine.contains(where: { $0.key == key }) { return true }
        if key.cutoff(times: times, calendar: calendar) <= now {
            if remaining(med) >= med.pills(at: key.slot) { return true }
            guard let lastTaken = mine.map(\.key).max() else { return false }
            return key <= lastTaken
        }
        guard let last = lastCoveredKey(med, now: now) else { return false }
        return key <= last
    }
}
