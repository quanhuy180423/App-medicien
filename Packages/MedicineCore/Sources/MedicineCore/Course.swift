import Foundation

extension DoseKey {
    private static func neighbours(of date: Date, calendar: Calendar) -> [DayStamp] {
        let d = DayStamp(date, calendar: calendar)
        return [-1, 0, 1].map { d.adding(days: $0, calendar: calendar) }
    }

    /// Cữ đầu tiên có giờ bắt đầu ≥ `date`; hết cữ trong ngày thì lấy Sáng hôm sau.
    public static func firstStarting(atOrAfter date: Date, times: SlotTimes, calendar: Calendar) -> DoseKey {
        neighbours(of: date, calendar: calendar).flatMap { day in Slot.allCases.map { DoseKey(day: day, slot: $0) } }
            .first { $0.start(times: times, calendar: calendar) >= date }!
    }

    /// Cữ đầu tiên chưa quá hạn lúc `date`.
    public static func firstExpiring(after date: Date, times: SlotTimes, calendar: Calendar) -> DoseKey {
        neighbours(of: date, calendar: calendar).flatMap { day in Slot.allCases.map { DoseKey(day: day, slot: $0) } }
            .first { $0.cutoff(times: times, calendar: calendar) > date }!
    }

    /// Cữ cuối cùng có giờ bắt đầu ≤ `date`; chưa tới Sáng thì lấy Tối hôm trước.
    public static func lastStarting(atOrBefore date: Date, times: SlotTimes, calendar: Calendar) -> DoseKey {
        neighbours(of: date, calendar: calendar).flatMap { day in Slot.allCases.map { DoseKey(day: day, slot: $0) } }
            .last { $0.start(times: times, calendar: calendar) <= date }!
    }
}

/// Phép tính "Dùng lại": đổi qua lại giữa số ngày và số liều cho lịch 2 hoặc 3 cữ mỗi ngày.
public enum ReuseMath {
    public static func slots(perDay: Int) -> [Slot] {
        precondition(perDay == 2 || perDay == 3, "perDay must be 2 or 3")
        return perDay == 2 ? [.sang, .toi] : [.sang, .trua, .toi]
    }

    /// Số viên để uống đủ mọi cữ của thuốc từ `start` đến hết `last`.
    public static func pills(_ doses: [Slot: Int], from start: DoseKey, through last: DoseKey) -> Int {
        guard start <= last else { return 0 }
        return (start.day.ordinal...last.day.ordinal).reduce(0) { sum, day in
            sum + doses.filter { (start...last).contains(DoseKey(day: DayStamp(ordinal: day), slot: $0.key)) }.reduce(0) { $0 + max($1.value, 0) }
        }
    }

    public static func doses(days: Int, perDay: Int) -> Int { days * perDay }

    public static func days(doses: Int, perDay: Int) -> Int { (doses + perDay - 1) / perDay }

    /// Cữ thứ `doses` tính từ `start` (cữ đầu tiên ≥ `start` thuộc `slots`); `doses` ≥ 1, `slots` không rỗng.
    public static func lastKey(from start: DoseKey, slots: [Slot], doses: Int, calendar: Calendar) -> DoseKey {
        precondition(doses >= 1 && !slots.isEmpty)
        var day = start.day
        var left = doses
        while true {
            for slot in Slot.allCases where slots.contains(slot) {
                let k = DoseKey(day: day, slot: slot)
                guard k >= start else { continue }
                left -= 1
                if left == 0 { return k }
            }
            day = day.adding(days: 1, calendar: calendar)
        }
    }
}
