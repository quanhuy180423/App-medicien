import CryptoKit
import Foundation

public let snoozeInterval: TimeInterval = 600
public let followUpCount = 3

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
    public static func resolve(alarmID: UUID, fireDate: Date, times: SlotTimes, calendar: Calendar) -> DoseKey? {
        let today = DayStamp(fireDate, calendar: calendar)
        let kinds: [AlarmOccurrence.Kind] = [.main, .snooze] + (1...followUpCount).map { .followUp($0) }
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
    // ponytail: 3 ngày × 3 cữ × 4 lần reo là tối đa 36 báo thức; nếu AlarmKit giới hạn thấp hơn thì giảm `horizonDays`.
    public func alarmOccurrences(now: Date, horizonDays: Int = 3) -> [AlarmOccurrence] {
        let today = DayStamp(now, calendar: calendar)
        var result: [AlarmOccurrence] = []
        for offset in 0..<max(horizonDays, 0) {
            for key in keys(on: today.adding(days: offset, calendar: calendar), now: now) {
                let base: Date, kind: AlarmOccurrence.Kind
                switch (status(of: key, now: now), snoozes[key]) {
                // Hoãn đã hết hạn mà chưa trả lời vẫn giữ chuỗi nhắc của nó, không quay về giờ cữ (đã qua).
                case (.snoozed, let until?), (.due, let until?): (base, kind) = (until, .snooze)
                case (.notYet, _), (.due, nil): (base, kind) = (key.start(times: times, calendar: calendar), .main)
                default: continue
                }
                let cutoff = key.cutoff(times: times, calendar: calendar)
                for i in 0...followUpCount {
                    let fire = base.addingTimeInterval(Double(i) * snoozeInterval)
                    guard fire > now, fire < cutoff else { continue }
                    let k: AlarmOccurrence.Kind = i == 0 ? kind : .followUp(i)
                    result.append(AlarmOccurrence(id: key.alarmID(k, fireDate: fire), key: key, fireDate: fire, kind: k))
                }
            }
        }
        return result.sorted { $0.fireDate < $1.fireDate }
    }

    public func lowStockNotifyDate(_ med: MedPlan, now: Date, thresholdDays: Int,
                                   at time: TimeOfDay = .init(hour: 9, minute: 0)) -> Date? {
        guard let last = lastCoveredDay(med, now: now) else { return nil }
        let date = last.adding(days: -(thresholdDays - 1), calendar: calendar).date(at: time, calendar: calendar)
        return date > now ? date : nil
    }
}
