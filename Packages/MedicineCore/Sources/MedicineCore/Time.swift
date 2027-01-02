import Foundation

public enum Slot: String, CaseIterable, Codable, Sendable, Comparable {
    case sang, trua, toi

    public var title: String {
        switch self {
        case .sang: tr("Sáng")
        case .trua: tr("Trưa")
        case .toi: tr("Tối")
        }
    }

    public static func < (a: Slot, b: Slot) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}

public struct TimeOfDay: Hashable, Codable, Sendable {
    public var hour: Int
    public var minute: Int

    public init(hour: Int, minute: Int) {
        self.hour = hour
        self.minute = minute
    }

    /// Dạng "8:05", "18:30".
    public var text: String { clockText(hour, minute, padded: false) }
}

public struct SlotTimes: Hashable, Codable, Sendable {
    public var sang: TimeOfDay
    public var trua: TimeOfDay
    public var toi: TimeOfDay

    public init(sang: TimeOfDay, trua: TimeOfDay, toi: TimeOfDay) {
        self.sang = sang
        self.trua = trua
        self.toi = toi
    }

    public static let standard = SlotTimes(
        sang: TimeOfDay(hour: 8, minute: 0),
        trua: TimeOfDay(hour: 12, minute: 0),
        toi: TimeOfDay(hour: 18, minute: 30))

    /// Sáng < Trưa < Tối. Sai thứ tự thì giờ Tối (hạn của Sáng, Trưa) đến trước và làm im các cữ kia.
    public var isOrdered: Bool {
        guard Slot.allCases.allSatisfy({ (0...23).contains(self[$0].hour) && (0...59).contains(self[$0].minute) }) else { return false }
        let m = Slot.allCases.map { self[$0].hour * 60 + self[$0].minute }
        return m[0] < m[1] && m[1] < m[2]
    }

    public subscript(_ slot: Slot) -> TimeOfDay {
        switch slot {
        case .sang: sang
        case .trua: trua
        case .toi: toi
        }
    }
}

extension Calendar {
    /// `DayStamp` luôn là năm dương lịch: máy đặt lịch Phật giáo (năm 2569) thì thứ trong tuần và mã ngày đồng bộ mới không sai.
    var gregorian: Calendar {
        guard identifier != .gregorian else { return self }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        return c
    }
}

public struct DayStamp: Hashable, Comparable, Codable, Sendable {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(_ date: Date, calendar: Calendar) {
        let c = calendar.gregorian.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year!, month: c.month!, day: c.day!)
    }

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Nhận đúng dạng "yyyy-MM-dd" và một ngày có thật; còn lại trả nil.
    public init?(id: String) {
        let parts = id.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        // Lịch Gregorian cố định, độc lập múi giờ người dùng, chỉ để kiểm tra ngày hợp lệ.
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let c = DateComponents(year: y, month: m, day: d)
        guard let date = cal.date(from: c), cal.dateComponents([.year, .month, .day], from: date) == c else { return nil }
        self.init(year: y, month: m, day: d)
    }

    public var id: String {
        func pad(_ n: Int, _ w: Int) -> String { String(repeating: "0", count: max(0, w - String(n).count)) + String(n) }
        return "\(pad(year, 4))-\(pad(month, 2))-\(pad(day, 2))"
    }

    public func date(at time: TimeOfDay, calendar: Calendar) -> Date {
        calendar.gregorian.date(from: DateComponents(year: year, month: month, day: day, hour: time.hour, minute: time.minute))!
    }

    public func adding(days: Int, calendar: Calendar) -> DayStamp {
        DayStamp(calendar.date(byAdding: .day, value: days, to: date(at: TimeOfDay(hour: 12, minute: 0), calendar: calendar))!, calendar: calendar)
    }

    public func days(until other: DayStamp, calendar: Calendar) -> Int {
        let noon = TimeOfDay(hour: 12, minute: 0)
        return calendar.dateComponents([.day], from: date(at: noon, calendar: calendar), to: other.date(at: noon, calendar: calendar)).day!
    }

    public static func < (a: DayStamp, b: DayStamp) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }
}

public struct DoseKey: Hashable, Comparable, Codable, Sendable {
    public var day: DayStamp
    public var slot: Slot

    public init(day: DayStamp, slot: Slot) {
        self.day = day
        self.slot = slot
    }

    public static func < (a: DoseKey, b: DoseKey) -> Bool {
        (a.day, a.slot) < (b.day, b.slot)
    }

    public func start(times: SlotTimes, calendar: Calendar) -> Date {
        day.date(at: times[slot], calendar: calendar)
    }

    /// Sáng/Trưa hết hạn lúc giờ cữ Tối cùng ngày; Tối hết hạn lúc 0:00 hôm sau.
    public func cutoff(times: SlotTimes, calendar: Calendar) -> Date {
        slot == .toi
            ? day.adding(days: 1, calendar: calendar).date(at: TimeOfDay(hour: 0, minute: 0), calendar: calendar)
            : day.date(at: times.toi, calendar: calendar)
    }
}
