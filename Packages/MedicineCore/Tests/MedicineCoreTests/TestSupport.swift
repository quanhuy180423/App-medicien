import Foundation
@testable import MedicineCore

let vnCal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
    return c
}()

/// Thời điểm trong tháng 10/2026 theo `vnCal`.
func oct(_ day: Int, _ h: Int, _ m: Int) -> Date {
    vnCal.date(from: DateComponents(year: 2026, month: 10, day: day, hour: h, minute: m))!
}

func key(_ day: Int, _ slot: Slot) -> DoseKey {
    DoseKey(day: DayStamp(oct(day, 12, 0), calendar: vnCal), slot: slot)
}

/// Thuốc thử: `start` là ngày trong tháng 10/2026.
func med(start: Int, doses: [Slot: Int], total: Int, spacing: Spacing = .standard) -> MedPlan {
    MedPlan(id: UUID(), startDay: DayStamp(oct(start, 12, 0), calendar: vnCal), doses: doses,
            totalPills: total, spacing: spacing)
}

func med(start: Int, slots: Set<Slot>, ppd: Int = 1, total: Int, spacing: Spacing = .standard) -> MedPlan {
    med(start: start, doses: Dictionary(uniqueKeysWithValues: slots.map { ($0, ppd) }), total: total, spacing: spacing)
}
