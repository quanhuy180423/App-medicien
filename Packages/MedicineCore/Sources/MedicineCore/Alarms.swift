import CryptoKit
import Foundation

/// Báo thức đang có trên máy, rút gọn cho `alarmChanges`.
public struct ExistingAlarm: Sendable {
    public var id: UUID
    public var isAlerting: Bool
    /// nil khi lịch reo không phải giờ cố định.
    public var fireDate: Date?

    public init(id: UUID, isAlerting: Bool, fireDate: Date?) {
        self.id = id
        self.isAlerting = isAlerting
        self.fireDate = fireDate
    }
}

/// Việc cần làm với AlarmKit để báo thức trên máy khớp kế hoạch.
public struct AlarmChanges: Sendable {
    public var schedule: [AlarmOccurrence] = []
    public var cancel: [UUID] = []
    public var stop: [UUID] = []
}

public struct AlarmOccurrence: Hashable, Sendable {
    public enum Kind: Hashable, Sendable { case main, followUp(Int), snooze }

    public var id: UUID
    public var key: DoseKey
    public var fireDate: Date
    public var kind: Kind
}

extension AlarmOccurrence.Kind {
    /// Chuỗi cố định cho ID báo thức, không phụ thuộc mô tả mặc định của enum.
    fileprivate var idTag: String {
        switch self {
        case .main: "main"
        case .followUp(let n): "followUp\(n)"
        case .snooze: "snooze"
        }
    }
}

extension DoseKey {
    /// Cùng đầu vào luôn ra cùng UUID (MD5 của khoá cữ, kind và giờ reo).
    public func alarmID(_ kind: AlarmOccurrence.Kind, fireDate: Date) -> UUID {
        let text = "\(day.id)|\(slot.rawValue)|\(kind.idTag)|\(Int(fireDate.timeIntervalSince1970))"
        let d = Array(Insecure.MD5.hash(data: Data(text.utf8)))
        return UUID(uuid: (d[0], d[1], d[2], d[3], d[4], d[5], d[6], d[7],
                           d[8], d[9], d[10], d[11], d[12], d[13], d[14], d[15]))
    }

    /// Tìm cữ của một báo thức đang reo: thử ngày chứa `fireDate` và ngày trước đó.
    /// `maxRings` mặc định 5 là mức lớn nhất người dùng chọn được; chỉ cần ≥ giá trị đang dùng.
    public static func resolve(alarmID: UUID, fireDate: Date, times: SlotTimes, calendar: Calendar,
                               maxRings: Int = 5) -> DoseKey? {
        let today = DayStamp(fireDate, calendar: calendar)
        let kinds: [AlarmOccurrence.Kind] = [.main, .snooze] + (1...max(maxRings, 1)).map { .followUp($0) }
        for day in [today, today.adding(days: -1, calendar: calendar)] {
            for slot in Slot.allCases {
                let key = DoseKey(day: day, slot: slot)
                if kinds.contains(where: { key.alarmID($0, fireDate: fireDate) == alarmID }) { return key }
            }
        }
        return nil
    }
}

extension Snapshot {
    /// Chuỗi reo của cữ theo `reminder` và bản ghi hoãn mới nhất: các lần reo gốc tới lúc hoãn, rồi từ `until`.
    fileprivate func ringChain(of key: DoseKey) -> [(date: Date, kind: AlarmOccurrence.Kind)] {
        let cutoff = key.cutoff(times: times, calendar: calendar)
        let step = reminder.interval
        let start = key.start(times: times, calendar: calendar)
        // Mốc hoãn không sau giờ cữ (đã đổi giờ cữ sau khi hoãn) thì không còn nghĩa: bỏ qua.
        let until = snoozes[key].flatMap { $0 > start ? $0 : nil }
        // Đang hoãn thì chừa một lượt cho lúc hết hoãn: màn báo đã hứa nhắc lại.
        // ponytail: chỉ lưu lần hoãn mới nhất nên hoãn muộn nhiều lần với maxRings 4..5 có thể reo ít hơn mức tối đa;
        // cần đúng hẳn thì lưu lịch sử hoãn.
        let cap = until == nil ? reminder.maxRings : max(reminder.maxRings - 1, 1)
        var chain: [(date: Date, kind: AlarmOccurrence.Kind)] = []
        var t = start
        var i = 0
        // Lần reo đúng giờ cữ luôn có, kể cả khi mốc hoãn cách chưa tới một lần nhắc.
        while chain.count < cap, t < cutoff, i == 0 || until.map({ t <= $0.addingTimeInterval(-step) }) ?? true {
            chain.append((t, i == 0 ? .main : .followUp(i)))
            i += 1
            t = t.addingTimeInterval(step)
        }
        guard var t = until else { return chain }
        i = 0
        while chain.count < reminder.maxRings, t < cutoff {
            chain.append((t, i == 0 ? .snooze : .followUp(i)))
            i += 1
            t = t.addingTimeInterval(step)
        }
        return chain
    }

    public func ringTimes(of key: DoseKey) -> [Date] { ringChain(of: key).map(\.date) }

    /// Số lần reo đã tới (`≤ now`); 0 khi chưa tới giờ cữ.
    public func ringNumber(of key: DoseKey, now: Date) -> Int { ringTimes(of: key).filter { $0 <= now }.count }

    // ponytail: 3 ngày × 3 cữ × maxRings (tối đa 5) = 45 báo thức. Apple không công bố trần (vượt thì AlarmKit báo
    // `maximumLimitReached`); nếu gặp thì giảm hai số này.
    static let alarmHorizonDays = 3
    static let maxAlarms = 45
    /// Đủ cho thuốc thưa nhất (`DayRule.everyRange`) có chuông của lần sau ngay khi vừa ghi lần này.
    public static let maxAlarmDays = 31

    public func alarmOccurrences(now: Date, horizonDays: Int = maxAlarmDays) -> [AlarmOccurrence] {
        alarmPlan(now: now, horizonDays: horizonDays).alarms
    }

    /// Luôn đủ `alarmHorizonDays` ngày đầu; còn chỗ trong `maxAlarms` thì đặt tiếp từng ngày trọn, để thuốc uống mỗi tuần vẫn
    /// reo dù cả tuần không ai mở app. `days`: số ngày đã được phủ.
    private func alarmPlan(now: Date, horizonDays: Int) -> (alarms: [AlarmOccurrence], days: Int) {
        let today = DayStamp(now, calendar: calendar)
        var result: [AlarmOccurrence] = []
        for offset in 0..<max(horizonDays, 0) {
            let more = alarms(on: today.adding(days: offset, calendar: calendar), now: now)
            if offset >= Self.alarmHorizonDays, result.count + more.count > Self.maxAlarms { return (result, offset) }
            result += more
        }
        return (result, max(horizonDays, 0))
    }

    private func alarms(on day: DayStamp, now: Date) -> [AlarmOccurrence] {
        var result: [AlarmOccurrence] = []
        for slot in Slot.allCases {
            let key = DoseKey(day: day, slot: slot)
            // Xét tại giờ của chính cữ đó: bỏ lỡ cữ trước thì viên thuốc dồn sang cữ này mà không ai mở app để đặt lại.
            // Uống rồi thì lần đặt lại ngay sau đó huỷ phần thừa.
            switch ringStatus(of: key, now: max(now, key.start(times: times, calendar: calendar))) {
            case .notYet, .due, .snoozed: break
            default: continue
            }
            for (fire, kind) in ringChain(of: key) where fire > now {
                result.append(AlarmOccurrence(id: key.alarmID(kind, fireDate: fire), key: key, fireDate: fire, kind: kind))
            }
        }
        return result.sorted { $0.fireDate < $1.fireDate }
    }

    /// Giờ cữ đầu tiên của `days` ngày có thuốc sau tầm đặt báo thức: báo thức chỉ được đặt tiếp khi app chạy, nên máy để yên
    /// quá lâu thì cần lời nhắc mở app thay vì im hẳn.
    // ponytail: hết chừng đó ngày (dò tối đa 60 ngày) thì im hẳn; cần nhắc mãi thì dùng BGAppRefreshTask để đặt tiếp báo thức.
    public func openAppReminders(now: Date, days: Int = 7) -> [Date] {
        let today = DayStamp(now, calendar: calendar)
        let covered = alarmPlan(now: now, horizonDays: Self.maxAlarmDays).days
        return Array((0..<60).lazy.compactMap { offset -> Date? in
            let day = today.adding(days: covered + offset, calendar: calendar)
            return Slot.allCases.map { DoseKey(day: day, slot: $0) }.first { key in
                let start = key.start(times: times, calendar: calendar)
                return !scheduledMeds(at: key, now: start).isEmpty
            }?.start(times: times, calendar: calendar)
        }.prefix(max(days, 0)))
    }

    /// Ruling F/J: không bao giờ huỷ báo thức đang reo (giờ reo đã qua nên không còn trong kế hoạch);
    /// chỉ tắt nó khi cữ của nó không còn chờ. Báo thức khác ngoài kế hoạch thì huỷ, thiếu thì đặt.
    public func alarmChanges(existing: [ExistingAlarm], now: Date) -> AlarmChanges {
        let plan = alarmOccurrences(now: now)
        let planned = Set(plan.map(\.id))
        var changes = AlarmChanges()
        for alarm in existing where !planned.contains(alarm.id) {
            if !alarm.isAlerting {
                changes.cancel.append(alarm.id)
            } else if let fire = alarm.fireDate,
                      let key = DoseKey.resolve(alarmID: alarm.id, fireDate: fire, times: times, calendar: calendar),
                      ringStatus(of: key, now: now) != .due {
                // Cữ đã được trả lời (uống, hoãn, uống thiếu) hoặc đã hết hạn: tắt; còn chờ thì để reo tiếp.
                changes.stop.append(alarm.id)
            }
        }
        let present = Set(existing.map(\.id))
        changes.schedule = plan.filter { !present.contains($0.id) }
        return changes
    }

    /// Báo thức đang reo cần tự mở màn uống: chưa mở cho lần reo này và cữ còn chờ.
    public func alarmToOpen(existing: [ExistingAlarm], opened: Set<UUID>, now: Date) -> (id: UUID, key: DoseKey)? {
        for alarm in existing where alarm.isAlerting && !opened.contains(alarm.id) {
            if let fire = alarm.fireDate,
               let key = DoseKey.resolve(alarmID: alarm.id, fireDate: fire, times: times, calendar: calendar),
               ringStatus(of: key, now: now) == .due {
                return (alarm.id, key)
            }
        }
        return nil
    }

    public func lowStockNotifyDate(_ med: MedPlan, now: Date, thresholdDays: Int,
                                   at time: TimeOfDay = .init(hour: 9, minute: 0)) -> Date? {
        guard let last = lastCoveredDay(med, now: now) else { return nil }
        let date = last.adding(days: -(thresholdDays - 1), calendar: calendar).date(at: time, calendar: calendar)
        return date > now ? date : nil
    }
}
